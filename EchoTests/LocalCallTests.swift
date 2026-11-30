import Foundation
import Testing
@testable import Echo

/// Local calls (`LiveEngine.local`, `LocalCall`): no voice service, the phone listens and the
/// reading voice speaks. What `LiveVoice` makes of the call's events and what it hands back to be
/// said, the voice it speaks in, and the speech server's sound. Hearing and the turn's end need a
/// microphone, and are tried on a phone.
@MainActor
struct LocalCallTests {
    typealias Harness = LiveVoiceTests.Harness

    final class Listener: LiveCallListening {
        func liveCallReceived(_ event: String) {}
        func liveCallChanged(_ state: LiveCallState) {}
    }

    @Test func aLocalCallNeedsNoKeyAndSpeaksInTheReadingVoice() {
        let engine = LiveEngine.local
        #expect(engine.keyItem == nil && engine.speaksInReadingVoice && engine.voices.isEmpty)
        #expect(!engine.answersReadAloud, "its answer comes a sentence at a time, as said")
        #expect(engine.dialect.streamsAnswers && engine.dialect.engine == .local)
        #expect(Settings.VoiceEngine.local.live == .local && BotConversation.local.live == .local)
        #expect(LiveEngine.gptLive.keyItem != nil && !LiveEngine.gptLive.speaksInReadingVoice)
        #expect(LiveVoice.makeCall(Listener(), LocalDialect()) is LocalCall)
    }

    @Test func theWireReadsAsTheCloudEnginesDo() {
        let dialect = LocalDialect()
        #expect(dialect.read(LocalDialect.started) == [.started])
        #expect(dialect.read(LocalDialect.heard("Turn the lights off")) == [.transcript(.person, "Turn the lights off", startMs: nil, endMs: nil)])
        #expect(dialect.read(LocalDialect.delegated("turn_1")) == [.delegated(id: "turn_1", request: nil)])
        #expect(dialect.read(LocalDialect.interrupted) == [.interrupted])
        #expect(dialect.read("not json").isEmpty)
    }

    /// What `LiveVoice` hands a voice model that isn't for the person is never said.
    @Test func onlyWordsForThePersonAreSaid() {
        let dialect = LocalDialect()
        #expect(dialect.answer("It's 4 pm.", to: "turn_1", final: false, eventID: "say_1")
                == [.object(["type": .string("say"), "text": .string("It's 4 pm."), "id": .string("turn_1")])])
        #expect(dialect.answer("[Not to be read out: Sol used its tools for this answer: calendar.]", to: "turn_1", final: true, eventID: "x").isEmpty)
        #expect(dialect.answer("  ", to: "turn_1", final: true, eventID: "x").isEmpty)
        #expect(dialect.note("Sol is working: terminal. Not done yet.", to: "turn_1", eventID: "x").isEmpty)
        #expect(dialect.update("Sol is still working on it: 15 seconds so far, not done yet.", to: "turn_1", eventID: "x").first?["text"]?.string
                == String(localized: "Still working on it."), "a few words for the person, not the line meant for a model")
        #expect(dialect.mute(true, eventID: "x").isEmpty && dialect.close().isEmpty && dialect.opening(LivePlan(voice: "", instructions: "")).isEmpty)
    }

    /// The person's words go to the agent as they said them, and its answer comes back to be said,
    /// a sentence at a time as it is written, for that request.
    @Test func whatThePersonSaidGoesToTheAgentAndItsAnswerIsSaid() async throws {
        let harness = Harness(engine: .local)
        await harness.connect()
        #expect(harness.live.connected)
        harness.call.receive(LocalDialect.heard("When is my meeting?"))
        harness.call.receive(LocalDialect.delegated("turn_1"))
        try await LiveVoiceTests.until { harness.call.sent("say").count == 2 }
        #expect(harness.transport.requests.last?.userText == "When is my meeting?", "their own words are the message")
        let said = harness.call.sent("say")
        #expect(said.compactMap { $0["text"]?.string } == ["Your meeting is at 4 pm.", "It's with Ana."])
        #expect(said.allSatisfy { $0["id"]?.string == "turn_1" })
    }

    /// Hands-free off: the call ends once the answer has played. It plays as it is written, so
    /// the voice is already speaking when the agent finishes, and no start of speaking comes after
    /// to say it was heard (the call stayed open, 2026-11-10); quiet comes once it has all played.
    @Test func aLocalCallEndsOnceItsAnswerHasPlayed() async throws {
        let harness = Harness(reply: [.textDelta("Your meeting is at 4 pm. "), .textDelta("It's with Ana. "), .textDelta("Bring the notes.")],
                              answerPace: .milliseconds(300), posting: LiveVoiceTests.quickly, engine: .local)
        harness.live.endsAfterAnswer = { true }
        await harness.connect()
        harness.call.receive(LocalDialect.heard("When is my meeting?"))
        harness.call.receive(LocalDialect.delegated("turn_1"))
        try await LiveVoiceTests.until { harness.call.sent("say").count >= 1 }
        harness.call.state(.speaking)   // the first sentence plays while the rest is written
        try await LiveVoiceTests.until { harness.call.sent("say").count == 3 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(harness.live.state != .ended, "not while the answer plays")
        harness.call.state(.quiet)
        try await LiveVoiceTests.until { harness.live.state == .ended }
    }

    /// All of it played before the agent was done (a short answer, a quick voice): it ends then.
    @Test func aLocalCallEndsWhenTheAnswerPlayedBeforeTheAgentFinished() async throws {
        let harness = Harness(answerAfter: .milliseconds(150), posting: LiveVoiceTests.quickly, engine: .local)
        harness.live.endsAfterAnswer = { true }
        await harness.connect()
        harness.call.receive(LocalDialect.heard("When is my meeting?"))
        harness.call.receive(LocalDialect.delegated("turn_1"))
        try await LiveVoiceTests.until { harness.call.sent("say").count == 2 }
        harness.call.state(.speaking)
        harness.call.state(.quiet)
        try await LiveVoiceTests.until { harness.live.state == .ended }
    }

    /// The reading voice of the bot the call is with, at its speed: the speech server's, or the
    /// device's where it has none (Hermes's voice is the Dashboard's to play).
    @Test func theCallSpeaksInTheBotsReadingVoice() {
        let settings = Settings(defaults: UserDefaults(suiteName: "local-\(UUID().uuidString)")!)
        settings.replyVoice = .kokoro
        settings.kokoroURL = "http://kokoro.invalid:8880"
        settings.kokoroVoice = "af_heart"
        settings.voiceSpeed = 1.2
        let server = URL(string: "http://kokoro.invalid:8880")
        #expect(settings.kokoroBaseURL == server)
        #expect(LocalSpeech.reading(for: nil, settings: settings) == .server(server!, model: "kokoro", voice: "af_heart", speed: 1.2))
        settings.botVoicesHere = ["home": BotVoice(kokoro: "am_adam", speed: 0.9)]
        #expect(LocalSpeech.reading(for: "home", settings: settings) == .server(server!, model: "kokoro", voice: "am_adam", speed: 0.9))
        settings.replyVoice = .hermes
        #expect(LocalSpeech.reading(for: nil, settings: settings).isDevice)
        settings.replyVoice = .kokoro
        settings.kokoroURL = ""
        #expect(LocalSpeech.reading(for: nil, settings: settings).isDevice, "no server: the device's voice")
    }

    /// A speech server's sound, whole, at the call's rate.
    @Test func aSpeechServersSoundComesWhole() async throws {
        let server = try await DroppingSpeechServer.start(drops: 0, seconds: 0.3)
        defer { server.stop() }
        var sound = Data()
        for try await piece in LocalSpeech.server(server.baseURL, model: "kokoro", voice: "af_heart", speed: 1).pcm("Hello there.") { sound.append(piece) }
        #expect(sound.count == Int(LocalSpeech.rate * 0.3) * 2)
        #expect(server.connections == 1)
    }

    /// A server that never answers: the sentence fails, for the device's voice to say instead.
    @Test func aSpeechServerThatFailsSaysSo() async throws {
        let server = try await DroppingSpeechServer.start(drops: 100)
        defer { server.stop() }
        await #expect(throws: (any Error).self) {
            for try await _ in LocalSpeech.server(server.baseURL, model: "kokoro", voice: "af_heart", speed: 1).pcm("Hello.") {}
        }
        #expect(LocalSpeech.server(server.baseURL, model: "kokoro", voice: "af_heart", speed: 1.1).fallback.isDevice)
    }

    // MARK: The voice going quiet (GitHub issue 92)

    /// What the voice says it is doing, as `LocalCall` hears it.
    nonisolated final class Said: @unchecked Sendable {
        private let lock = NSLock()
        private var said: [Bool] = []
        var all: [Bool] { lock.withLock { said } }
        func add(_ speaking: Bool) { lock.withLock { said.append(speaking) } }
    }

    private func localAudio() -> (LiveCallAudio, Said) {
        let audio = LiveCallAudio(inputRate: LocalDialect.inputRate, outputRate: LocalSpeech.rate, patient: false, quietWhenPlayed: true, message: { _ in "" })
        let said = Said()
        audio.onSpeaking = { said.add($0) }
        return (audio, said)
    }

    /// `seconds` of the reading voice, loud enough to be heard.
    private func speech(_ seconds: Double) -> Data {
        let sample = Int16(0.3 * 32_767).littleEndian
        return Data((0 ..< Int(LocalSpeech.rate * seconds)).flatMap { _ in withUnsafeBytes(of: sample) { Array($0) } })
    }

    private func until(_ done: () -> Bool) async {
        for _ in 0 ..< 60 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func aLastPieceShorterThanTheLeadIsPlayedAndTheVoiceGoesQuiet() async {
        let (audio, said) = localAudio()
        let tail = Int(LocalSpeech.rate * 0.08)   // 80 ms, under the 120 ms held against jitter
        audio.play(speech(0.08))
        await until { said.all == [true] }
        #expect(said.all == [true])
        #expect(audio.renderForTests(480) == 0, "held back for the lead, as a stream's voice is")
        audio.endOfVoice()   // the sentence is all read
        try? await Task.sleep(for: .milliseconds(100))
        #expect(audio.renderForTests(tail * 2) == tail, "what is left plays")
        await until { said.all.count == 2 }
        #expect(said.all == [true, false], "and the call isn't left on Speaking")
    }

    @Test func talkingOverTheVoiceLeavesItQuiet() async {
        let (audio, said) = localAudio()
        audio.play(speech(0.5))
        await until { said.all == [true] }
        #expect(audio.renderForTests(2_400) == 2_400)
        audio.flush()   // the person talked over it
        await until { said.all.count == 2 }
        #expect(said.all == [true, false])
        #expect(audio.renderForTests(2_400) == 0 && audio.queuedSeconds == 0)
        audio.flush()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(said.all == [true, false], "said once")
    }

    @Test func aQueueLetsGoOfLessThanItsLeadOnlyWhenTold() {
        let voice = VoiceQueue(capacity: 4_800, lead: 100, rate: 24_000)
        let short = [Float](repeating: 0.2, count: 60)
        var out = [Float](repeating: 0, count: 200)
        func render() -> (played: Int, ranDry: Bool) { out.withUnsafeMutableBufferPointer { voice.render(into: $0.baseAddress!, frames: 200) } }
        _ = short.withUnsafeBufferPointer { voice.append($0) }
        #expect(render().played == 0 && voice.queued == 60)
        #expect(voice.drain())
        let played = render()
        #expect(played.played == 60 && played.ranDry)
        #expect(!voice.drain(), "nothing left to let go of")
        // After it, the lead is held again.
        _ = short.withUnsafeBufferPointer { voice.append($0) }
        #expect(render().played == 0)
    }
}
