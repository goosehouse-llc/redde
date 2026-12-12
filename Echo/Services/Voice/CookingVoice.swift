import Foundation
import Observation
import os

/// Cooking mode hands-free (asked 2026-12-11): each step read aloud, then the microphone open
/// for what's said back ("next", "back", "repeat", "ingredients", "timer", "how much flour",
/// "stop"). On the device, in the listening language and English, by the same recogniser as
/// voice mode. It listens only between readings, so it never hears itself.
@Observable
final class CookingVoice {
    enum Phase: Equatable { case off, starting, reading, listening }

    private(set) var phase: Phase = .off
    /// The last thing heard that was a command, to show.
    private(set) var heard = ""
    /// Why it couldn't listen, said once.
    var problem: String?
    /// A command heard. What it answers with, it says with `say`; if it says nothing, listening
    /// goes on.
    @ObservationIgnored var onCommand: ((CookingCommand) -> Void)?

    @ObservationIgnored private lazy var recognizer: any VoiceRecognizing = makeRecognizer()
    @ObservationIgnored private let makeRecognizer: () -> any VoiceRecognizing
    @ObservationIgnored private lazy var speech: any VoiceSpeaking = makeSpeech()
    @ObservationIgnored private let makeSpeech: () -> any VoiceSpeaking
    @ObservationIgnored private let audio: any VoiceAudioControlling
    @ObservationIgnored private let requestPermissions: () async -> Bool
    @ObservationIgnored private var attempt = 0
    /// What to read once the microphone and voice are ready.
    @ObservationIgnored private var pending: String?
    @ObservationIgnored private let log = Logger(subsystem: "com.goosehouse.echo", category: "cooking")

    /// A recogniser that waits a moment less than dictation's: commands are short.
    static func commandRecognizer() -> SpeechRecognizer {
        let recognizer = SpeechRecognizer()
        recognizer.silenceTimeout = 0.9
        recognizer.maxUtterance = 30
        recognizer.hints = CookingWords.english.next + CookingWords.english.back + CookingWords.english.again + ["ingredients", "timer"]
        return recognizer
    }

    init(recognizer: @escaping () -> any VoiceRecognizing = { CookingVoice.commandRecognizer() },
         speech: @escaping () -> any VoiceSpeaking = { SpeechOutput() },
         audio: any VoiceAudioControlling = AudioSessionController.shared,
         requestPermissions: @escaping () async -> Bool = { await SpeechRecognizer.requestPermissions() }) {
        makeRecognizer = recognizer
        makeSpeech = speech
        self.audio = audio
        self.requestPermissions = requestPermissions
    }

    var isOn: Bool { phase != .off }

    /// Opens the microphone (asking the first time) and reads `first`, then listens.
    func turnOn(reading first: String?) {
        guard phase == .off else { return }
        if VoiceSession.current?.mightBeBusy == true {
            problem = String(localized: "Voice mode is using the microphone. End it first.", comment: "Cooking mode: hands-free couldn't start")
            return
        }
        problem = nil
        attempt += 1
        let attempt = attempt
        pending = first
        phase = .starting
        Task { [weak self] in await self?.open(attempt) }
    }

    private func open(_ attempt: Int) async {
        guard await requestPermissions() else {
            guard attempt == self.attempt else { return }
            problem = String(localized: "Redde needs the microphone to hear you. You can allow it in Settings.", comment: "Cooking mode: hands-free without microphone access")
            turnOff()
            return
        }
        guard attempt == self.attempt, phase == .starting else { return }
        #if os(iOS)
        WakeListener.shared.hold(.cooking)
        #endif
        do {
            try audio.activateForVoice()
        } catch {
            log.error("cooking voice: no audio session: \(error.localizedDescription)")
            problem = error.localizedDescription
            turnOff()
            return
        }
        if let text = pending {
            pending = nil
            read(text)
        } else {
            listen()
        }
    }

    /// Reads `text` aloud, then listens again. While it is starting, the newest is kept for then.
    func say(_ text: String) {
        switch phase {
        case .off: return
        case .starting: pending = text
        case .reading, .listening: read(text)
        }
    }

    private func read(_ text: String) {
        attempt += 1
        let attempt = attempt
        recognizer.cancel()
        phase = .reading
        speech.onFinished = { [weak self] in
            Task { @MainActor in
                guard let self, attempt == self.attempt, self.phase == .reading else { return }
                self.listen()
            }
        }
        speech.beginReply()
        speech.append(text)
        speech.endReply()
    }

    private func listen() {
        attempt += 1
        let attempt = attempt
        phase = .listening
        Task { [weak self] in
            guard let self else { return }
            do {
                try await recognizer.start { [weak self] text in
                    Task { @MainActor in self?.ended(text, attempt: attempt) }
                }
            } catch {
                guard attempt == self.attempt, phase == .listening else { return }
                if !(error is CancellationError) {
                    log.error("cooking voice: couldn't listen: \(error.localizedDescription)")
                    problem = error.localizedDescription
                    turnOff()
                }
            }
        }
    }

    private func ended(_ text: String, attempt: Int) {
        guard attempt == self.attempt, phase == .listening else { return }
        guard let command = CookingCommand.parse(text) else { listen(); return }
        heard = text
        if command == .stop { turnOff(); return }
        onCommand?(command)
        // Nothing said back: keep listening.
        if phase == .listening, attempt == self.attempt { listen() }
    }

    /// The microphone closed and the voice stopped; nothing more is heard.
    func turnOff() {
        let wasOn = phase != .off && phase != .starting
        attempt += 1
        pending = nil
        phase = .off
        recognizer.cancel()
        speech.stop()
        if wasOn { audio.deactivate() }
        #if os(iOS)
        WakeListener.shared.release(.cooking)
        #endif
    }
}
