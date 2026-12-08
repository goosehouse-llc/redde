import Accelerate
import AVFoundation
import Foundation
import Observation
import os

/// Streams speech from a Kokoro (or another OpenAI-compatible, `SpeechServer`) TTS server, or from the
/// person's Hermes (`HermesSpeech`), and plays it as the bytes arrive. One request per sentence,
/// a couple fetched ahead, played strictly in order.
/// Kokoro's wire format: `response_format: pcm` = 24 kHz, 16-bit signed little-endian, mono.
@Observable
final class KokoroPlayer {
    nonisolated static let sampleRate: Double = 24_000

    var onFirstAudio: (() -> Void)?
    var onDrained: (() -> Void)?
    /// Called when a sentence couldn't be fetched, with the text, so a fallback voice can say it.
    /// Only once what was scheduled before it has been heard, and playback waits for it to
    /// return, so the fallback talks over neither the sentence before nor the next one.
    var onFailure: ((String) async -> Void)?

    nonisolated private static let log = Logger(subsystem: "com.goosehouse.echo", category: "kokoro")
    private var log: Logger { Self.log }
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = KokoroPlayer.makeFormat()

    private var queue: [Sentence] = []
    /// The sentence being played, once it has left `queue`; its fetch is cancelled with the rest.
    private var current: Sentence?
    private var playbackTask: Task<Void, Never>?
    /// Playback parked on an empty queue; `enqueue`, `finish` and `stop` wake it.
    private var wake: CheckedContinuation<Void, Never>?
    private var warmTask: Task<Void, Never>?
    /// The engine's warm-up, waiting for the stop cue to be heard out (`begin`).
    private var engineWarming: Task<Void, Never>?
    /// Scheduled but not yet played, oldest first. Kept so a route change, which drops whatever
    /// the engine had queued, can put it back.
    private var unplayed: [AVAudioPCMBuffer] = []
    private var pendingBuffers: Int { unplayed.count }
    /// Waiting for `unplayed` to run out (`untilPlayed`); a stop lets them go too.
    private var playedWaiters: [CheckedContinuation<Void, Never>] = []
    private var announcedFirst = false
    private var finished = false
    /// Held by the Pause button: buffers still arriving are scheduled but must not restart play.
    private var paused = false
    private var generation = 0
    /// Bumped when a route change drops the queued audio: callbacks from before it are stale.
    private var bufferEpoch = 0
    private var configurationObserver: NSObjectProtocol?
    /// When a request last completed; a fresh connection needs no warm-up probe.
    private var lastRequestAt: Date?
    /// Sentences fetched ahead of the one playing. More only compete with it for the server's
    /// GPU, which lengthens the wait for the sentence that is actually due.
    private static let lookahead = 2
    /// The first sentence of what will be read next (a group chat's next bot, while another is
    /// read), fetched before it is asked for (`prefetch`): the `enqueue` asking for the same words
    /// in the same voice takes it, already in hand. A stop leaves it; one at a time.
    private var prefetched: Sentence?

    /// Who speaks a sentence.
    private enum Source {
        case kokoro(baseURL: URL, model: String, voice: String, speed: Double)
        /// The Dashboard at `server`, with the voice its Hermes is set up with.
        case hermes(HermesServeClient, server: URL)
        /// ElevenLabs, on the person's key (`ElevenLabsSpeech`), after the sentence before.
        case elevenLabs(voice: String, speed: Double, previous: String?, key: String)
        /// Audio already in hand.
        case ready
    }

    private final class Sentence {
        let text: String
        let source: Source
        /// What a prefetched sentence is matched by: its words, voice, speed and server.
        var key: String? {
            switch source {
            case let .kokoro(baseURL, model, voice, speed): "\(baseURL.absoluteString)|\(model)|\(voice)|\(speed)|\(text)"
            case let .elevenLabs(voice, speed, _, _): "elevenlabs|\(voice)|\(speed)|\(text)"
            default: nil
            }
        }
        let chunks: AsyncThrowingStream<AVAudioPCMBuffer, Error>
        let continuation: AsyncThrowingStream<AVAudioPCMBuffer, Error>.Continuation
        var fetch: Task<Void, Never>?

        init(text: String, source: Source) {
            self.text = text; self.source = source
            (chunks, continuation) = AsyncThrowingStream.makeStream()
        }
    }

    /// How loud the reply is right now, 0…1, for voice mode's waveform.
    private let meter = OutputMeter()
    var meterLevel: Float { meter.level }

    /// The player and the meter are on the engine. Not until the first start: reaching for the
    /// engine's mixer makes its output unit, and this player is made as the app launches (voice
    /// mode's `SpeechOutput`), in the category the session has then. Another app's music stopped
    /// as Redde opened (GitHub issue 43).
    private var wired = false

    init() {
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.engineReconfigured() }
        }
    }

    /// A route change (the phone raised to the ear or lowered, headphones) stops the engine and
    /// drops what was queued on it, completion callbacks and all. Without this the reply went
    /// silent and never finished ("speaking", no sound). Put back what hadn't played (the chunk
    /// that was cut off starts over, ~100 ms) and carry on with what's still coming.
    private func engineReconfigured() {
        guard pendingBuffers > 0 || playbackTask != nil else { return }
        let remaining = unplayed
        log.info("engine reconfigured mid-reply; restarting with \(remaining.count) buffers")
        bufferEpoch += 1
        unplayed = []
        player.stop()
        startEngine(reason: "after route change")
        remaining.forEach(schedule)
        if unplayed.isEmpty { letPlayedWaitersGo() }   // nothing to put back, or the engine won't start
        if remaining.isEmpty, playbackTask == nil, finished { onDrained?() }
    }

    // Standard float mono at 24 kHz always exists; the fallback is only to keep the initializer total.
    nonisolated static func makeFormat() -> AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
            ?? AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    }

    // MARK: - Control

    func begin(baseURL: URL? = nil) {
        stop()
        finished = false
        announcedFirst = false
        generation += 1
        // Open the TCP connection now, while the model is still producing its first tokens, so
        // the first sentence doesn't pay DNS + handshake (~0.5 s on the tailnet). A connection
        // used in the last half minute is still pooled; no need to touch it.
        if let baseURL, Date().timeIntervalSince(lastRequestAt ?? .distantPast) > 30 {
            warmTask?.cancel()
            warmTask = Task.detached(priority: .userInitiated) {
                var probe = URLRequest(url: baseURL.appending(path: "v1/audio/voices"))
                probe.timeoutInterval = 5
                _ = try? await StreamingHTTP.session.data(for: probe)
            }
        }
        // Warm the engine now so the first chunk doesn't pay for a cold start. It stays running
        // between replies; `release()` is what stops it. Not under the stop cue, though, asked for
        // in the same beat as the reply begins: an engine starting sets the route again, and in
        // the car the stop cue still crackled after the 12-05 fix (heard 2026-12-07), this being
        // what was left changing the audio under it. A reply's first sound before then starts the
        // engine itself (`cold start`).
        let wait = EarconPlayer.untilHeardOut
        guard wait > .zero else { startEngine(reason: "warmup"); return }
        let warming = generation
        engineWarming = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, !Task.isCancelled, generation == warming else { return }
            startEngine(reason: "warmup")
        }
    }

    func enqueue(_ text: String, baseURL: URL, model: String, voice: String, speed: Double = 1.0) {
        let sentence = Sentence(text: text, source: .kokoro(baseURL: baseURL, model: model, voice: voice, speed: speed))
        if let early = prefetched, early.key == sentence.key {
            prefetched = nil
            enqueue(early)
            return
        }
        enqueue(sentence)
    }

    /// Fetches a sentence now that will be enqueued later, so it plays the moment it is (see
    /// `prefetched`). The same one again is left as it is; another lets the last one go.
    func prefetch(_ text: String, baseURL: URL, model: String, voice: String, speed: Double = 1.0) {
        let sentence = Sentence(text: text, source: .kokoro(baseURL: baseURL, model: model, voice: voice, speed: speed))
        guard prefetched?.key != sentence.key else { return }
        prefetched?.fetch?.cancel()
        prefetched = sentence
        startFetch(sentence)
    }

    /// Lets a prefetched sentence go unplayed.
    func dropPrefetch() {
        prefetched?.fetch?.cancel()
        prefetched = nil
    }

    /// A sentence for ElevenLabs to say in `voice`; `previous`, the one said before it.
    func enqueueElevenLabs(_ text: String, voice: String, speed: Double, previous: String?, key: String) {
        let sentence = Sentence(text: text, source: .elevenLabs(voice: voice, speed: speed, previous: previous, key: key))
        if let early = prefetched, early.key == sentence.key {
            prefetched = nil
            enqueue(early)
            return
        }
        enqueue(sentence)
    }

    /// `prefetch`, for ElevenLabs (a group chat's next bot).
    func prefetchElevenLabs(_ text: String, voice: String, speed: Double, key: String) {
        let sentence = Sentence(text: text, source: .elevenLabs(voice: voice, speed: speed, previous: nil, key: key))
        guard prefetched?.key != sentence.key else { return }
        prefetched?.fetch?.cancel()
        prefetched = sentence
        startFetch(sentence)
    }

    /// A sentence for the person's Hermes to say, through the Dashboard at `server`.
    func enqueueHermes(_ text: String, client: HermesServeClient, server: URL) {
        enqueue(Sentence(text: text, source: .hermes(client, server: server)))
    }

    /// Audio already fetched (Settings' test of the Hermes voice), played like a sentence.
    func enqueue(samples: [[Float]], text: String) {
        let sentence = Sentence(text: text, source: .ready)
        for piece in samples {
            if let buffer = HermesSpeech.buffer(piece, format: format) { sentence.continuation.yield(buffer) }
        }
        sentence.continuation.finish()
        enqueue(sentence)
    }

    private func enqueue(_ sentence: Sentence) {
        queue.append(sentence)
        fetchAhead()
        if playbackTask == nil { startPlayback(generation: generation) } else { wakePlayback() }
    }

    /// No more sentences are coming; `onDrained` fires after the last one plays.
    func finish() {
        finished = true
        if queue.isEmpty, playbackTask == nil, pendingBuffers == 0 { onDrained?() }
        wakePlayback()
    }

    /// Holds playback; queued and still-arriving sentences wait behind it.
    func pause() { paused = true; if wired { player.pause() } }
    /// (A reply held before its first sound may have nothing scheduled yet, on an engine that
    /// has been stopped since: `schedule` starts the player then.)
    func resume() { paused = false; if engine.isRunning { player.play() } }

    func stop() {
        meter.reset()
        warmTask?.cancel(); warmTask = nil
        engineWarming?.cancel(); engineWarming = nil
        generation += 1
        for sentence in queue { sentence.fetch?.cancel() }
        current?.fetch?.cancel()
        current = nil
        queue = []
        playbackTask?.cancel()
        playbackTask = nil
        wakePlayback()
        unplayed = []
        letPlayedWaitersGo()
        paused = false
        if wired { player.stop() }
    }

    /// `stop()` plus the engine, so the audio session can deactivate.
    func release() {
        stop()
        if engine.isRunning { engine.stop() }
    }

    private func wakePlayback() {
        wake?.resume()
        wake = nil
    }

    /// Returns once everything scheduled so far has been heard, or playback has been stopped.
    private func untilPlayed() async {
        guard pendingBuffers > 0 else { return }
        await withCheckedContinuation { playedWaiters.append($0) }
    }

    private func letPlayedWaitersGo() {
        let waiters = playedWaiters
        playedWaiters = []
        waiters.forEach { $0.resume() }
    }

    private func wire() {
        guard !wired else { return }
        wired = true
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        meter.install(on: engine.mainMixerNode)
    }

    private func startEngine(reason: String) {
        guard !engine.isRunning else { return }
        wire()
        let t = Date()
        do { try engine.start() } catch { log.error("engine \(reason) failed: \(error.localizedDescription)"); return }
        log.info("engine \(reason) \(Date().timeIntervalSince(t), format: .fixed(precision: 3))s")
        // An engine starting puts voice mode's output back on the earpiece. Voice mode's switch out
        // of voice-chat mode, a moment after listening ends, stops the engine warmed for the reply,
        // so it starts again as the reply's first words come, after the speaker was chosen: a
        // reply read at the ear with the phone on the table (2026-10-21). So the speaker, or the
        // ear if it is at one, again. (Nothing outside voice mode's play-and-record session.)
        AudioSessionController.shared.refreshRoute()
    }

    /// The server's voice ids ("af_heart", "ef_dora", …), sorted. A server with no list of its
    /// voices (`isUnlisted`) is told by its answer: not found, or nothing that reads as a list.
    nonisolated static func voiceIDs(baseURL: URL) async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "v1/audio/voices"))
        request.timeoutInterval = 6
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw TransportError.http(status: http.statusCode, body: "")
        }
        guard let ids = SpeechServer.voiceIDs(in: data) else { throw URLError(.cannotParseResponse) }
        knownVoiceIDs.withLock { $0 = (baseURL, ids) }
        return ids
    }

    /// The server's voices as last listed, for what can't wait on a list of its own (the bots'
    /// voices handed to the watch, `WatchLink.watchBots`).
    /// The server answered, but names no voices: they are typed instead.
    nonisolated static func isUnlisted(_ error: Error) -> Bool {
        if case let TransportError.http(status, _) = error { return [404, 405, 501].contains(status) }
        return (error as? URLError)?.code == .cannotParseResponse
    }

    nonisolated static let knownVoiceIDs = OSAllocatedUnfairLock<(server: URL?, ids: [String])>(initialState: (nil, []))

    // MARK: - Fetch

    /// Starts fetches for the next sentences due, up to the lookahead.
    private func fetchAhead() {
        for sentence in queue.prefix(Self.lookahead) { startFetch(sentence) }
    }

    private func startFetch(_ sentence: Sentence) {
        guard sentence.fetch == nil else { return }
        let text = sentence.text, continuation = sentence.continuation
        switch sentence.source {
        case let .kokoro(baseURL, model, voice, speed):
            sentence.fetch = Task { [weak self] in
                // The bytes are decoded off the main actor (`@concurrent`: with approachable
                // concurrency a plain nonisolated async function runs on its caller's actor, here
                // the main one); only the bookkeeping hops back.
                if await Self.fetch(text, baseURL: baseURL, model: model, voice: voice, speed: speed, into: continuation) {
                    self?.lastRequestAt = .now
                }
            }
        case let .hermes(client, server):
            let format = format
            sentence.fetch = Task {
                _ = await HermesSpeech.fetch(text, client: client, server: server, format: format, into: continuation)
            }
        case let .elevenLabs(voice, speed, previous, key):
            sentence.fetch = Task {
                _ = await ElevenLabsSpeech.fetch(text, voice: voice, speed: speed, previous: previous, key: key, into: continuation)
            }
        case .ready:
            sentence.fetch = Task {}
        }
    }

    /// Streams one sentence's PCM into `chunks`, ~100 ms per buffer. Returns whether it completed.
    @concurrent nonisolated private static func fetch(_ text: String, baseURL: URL, model: String, voice: String, speed: Double,
                                          into chunks: AsyncThrowingStream<AVAudioPCMBuffer, Error>.Continuation) async -> Bool {
        let format = makeFormat()
        do {
            let request = try StreamingHTTP.makeRequest(
                url: baseURL.appending(path: "v1/audio/speech"), apiKey: nil,
                body: SpeechServer.body(text, model: model, voice: voice, speed: speed))
            let sentAt = Date()
            let (http, data) = try await ChunkedResponse.start(request, session: StreamingHTTP.session)
            log.info("kokoro headers after \(Date().timeIntervalSince(sentAt), format: .fixed(precision: 3))s")
            var firstChunkLogged = false
            guard (200 ..< 300).contains(http.statusCode) else {
                throw TransportError.http(status: http.statusCode, body: "")
            }
            var pending: [UInt8] = []
            pending.reserveCapacity(9600)
            // Some servers answer "pcm" with a WAV file, at their own rate: its header read as
            // sound was a click at the start of every sentence, and another rate the wrong pitch.
            var sound = SpeechPCM(rate: sampleRate)
            for try await chunk in data {
                pending.append(contentsOf: sound.feed(chunk))
                // ~100 ms of audio per buffer keeps startup snappy without a callback storm.
                if let buffer = drainFrames(&pending, minimum: 4800, format: format) {
                    if !firstChunkLogged {
                        firstChunkLogged = true
                        log.info("kokoro first chunk after \(Date().timeIntervalSince(sentAt), format: .fixed(precision: 3))s")
                    }
                    chunks.yield(buffer)
                }
                if Task.isCancelled { chunks.finish(); return false }
            }
            pending.append(contentsOf: sound.finish())
            if let buffer = drainFrames(&pending, minimum: 2, format: format) { chunks.yield(buffer) }
            chunks.finish()
            return true
        } catch is CancellationError {
            chunks.finish()
        } catch {
            log.error("kokoro fetch failed: \(error.localizedDescription)")
            chunks.finish(throwing: error)
        }
        return false
    }

    /// If `bytes` starts with a RIFF/WAVE header, removes it (through the `data` chunk header)
    /// and returns the declared sample rate. Returns nil for a bare PCM stream.
    nonisolated static func stripWavHeader(_ bytes: inout [UInt8]) -> Double? {
        guard bytes.count >= 44, bytes[0..<4] == [0x52, 0x49, 0x46, 0x46], bytes[8..<12] == [0x57, 0x41, 0x56, 0x45] else { return nil }
        func u32(_ i: Int) -> UInt32 { UInt32(bytes[i]) | UInt32(bytes[i+1]) << 8 | UInt32(bytes[i+2]) << 16 | UInt32(bytes[i+3]) << 24 }
        var rate: Double?
        var i = 12
        while i + 8 <= bytes.count {
            let id = Array(bytes[i..<i+4]), size = Int(u32(i + 4))
            if id == [0x66, 0x6D, 0x74, 0x20], i + 16 <= bytes.count { rate = Double(u32(i + 12)) }   // "fmt "
            if id == [0x64, 0x61, 0x74, 0x61] { bytes.removeFirst(i + 8); return rate ?? 0 }         // "data"
            i += 8 + size + (size & 1)
        }
        return nil
    }

    /// Once `pending` holds at least `minimum` bytes, converts its whole 16-bit frames and leaves
    /// a split sample's first byte for the next chunk. Chunks arrive at arbitrary byte counts;
    /// flushing an odd count would shift every later sample by a byte and turn speech into static.
    nonisolated static func drainFrames(_ pending: inout [UInt8], minimum: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard pending.count >= max(minimum, 2) else { return nil }
        let whole = pending.count & ~1
        guard let buffer = floatBuffer(from: pending, format: format) else { return nil }   // reads count / 2 frames
        pending.removeFirst(whole)
        return buffer
    }

    nonisolated private static func floatBuffer(from bytes: [UInt8], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = bytes.count / 2
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        let out = channels[0]
        // Little-endian Int16 → Float, then scaled; the array's storage is aligned for Int16.
        bytes.withUnsafeBufferPointer { raw in
            raw.baseAddress!.withMemoryRebound(to: Int16.self, capacity: frames) { samples in
                vDSP_vflt16(samples, 1, out, 1, vDSP_Length(frames))
            }
        }
        var scale: Float = 1 / 32768
        vDSP_vsmul(out, 1, &scale, out, 1, vDSP_Length(frames))
        return buffer
    }

    // MARK: - Playback

    private func startPlayback(generation gen: Int) {
        playbackTask = Task { [weak self] in
            guard let self else { return }
            while gen == generation, !Task.isCancelled {
                guard !queue.isEmpty else {
                    if finished { break }
                    await withCheckedContinuation { wake = $0 }
                    continue
                }
                let sentence = queue.removeFirst()
                current = sentence
                startFetch(sentence)
                fetchAhead()
                var attempt = sentence, tries = 0
                while true {
                    do {
                        for try await buffer in attempt.chunks {
                            guard gen == generation else { return }
                            schedule(buffer)
                        }
                    } catch {
                        guard gen == generation else { return }
                        tries += 1
                        // Busy (ElevenLabs' limit on requests at once, which a live call with it
                        // holds one of): asked again a few times, each after a longer wait.
                        let busy = Self.isBusy(error)
                        if busy ? tries <= 3 : tries == 1 && Self.worthAskingAgain(error) {
                            // Asked for once more before another voice says it: a connection
                            // that dropped (Redde was away in another app, the network changed)
                            // usually answers the second time. One cut off part-way starts over.
                            log.info("asking again for a sentence: \(error.localizedDescription)")
                            try? await Task.sleep(for: .milliseconds(busy ? 1_000 * tries : 300))
                            guard gen == generation else { return }
                            attempt = Sentence(text: sentence.text, source: sentence.source)
                            current = attempt
                            startFetch(attempt)
                            continue
                        }
                        // The loop runs ahead of the sound, so the sentences before this one can
                        // still be playing: the fallback voice talked over them.
                        await untilPlayed()
                        guard gen == generation else { return }
                        await onFailure?(sentence.text)
                    }
                    break
                }
                guard gen == generation else { return }
                current = nil
            }
            guard gen == generation else { return }
            playbackTask = nil
            if pendingBuffers == 0 { onDrained?() }
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) {
        startEngine(reason: "cold start")
        guard engine.isRunning else { return }
        unplayed.append(buffer)
        let gen = generation, epoch = bufferEpoch
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.bufferPlayed(generation: gen, epoch: epoch) }
        }
        if !paused, !player.isPlaying { player.play() }
        if !announcedFirst {
            announcedFirst = true
            onFirstAudio?()
        }
    }

    private func bufferPlayed(generation gen: Int, epoch: Int) {
        guard gen == generation, epoch == bufferEpoch else { return }
        // A route change stops the engine and reports everything queued as played before its
        // configuration-change notice arrives. Those buffers never played: keep them, so
        // `engineReconfigured` can put them back instead of the reply ending here.
        guard engine.isRunning else { return }
        if !unplayed.isEmpty { unplayed.removeFirst() }
        if pendingBuffers == 0 { letPlayedWaitersGo() }
        if pendingBuffers == 0, playbackTask == nil, finished { onDrained?() }
    }

    /// Whether a sentence that failed is worth asking for again. Not after a wait that ran out:
    /// a server that said nothing for that long would only be waited on twice.
    /// The voice's server is busy for now (HTTP 429), not refusing the request.
    nonisolated static func isBusy(_ error: Error) -> Bool {
        if case TransportError.http(status: 429, _) = error { return true }
        return false
    }

    nonisolated static func worthAskingAgain(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if let error = error as? URLError { return ![.timedOut, .cancelled].contains(error.code) }
        if case TransportError.unreachable = error { return false }   // Hermes said nothing for 15 s
        return true
    }
}

/// Loudness of what the engine is playing, measured on the render thread: attack at once,
/// release to about half in 60 ms, the same scale as the mic meter (-50…0 dB → 0…1).
/// Installed from here, not from main-actor code: a closure formed there inherits main-actor
/// isolation, and the render thread would trip the runtime check.
nonisolated final class OutputMeter: Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Float(0))
    var level: Float { lock.withLock { $0 } }

    func install(on node: AVAudioNode) {
        node.installTap(onBus: 0, bufferSize: 512, format: nil) { [self] buffer, _ in
            measure(buffer)
        }
    }

    func reset() { lock.withLock { $0 = 0 } }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var rms: Float = 0
        vDSP_rmsqv(data, 1, &rms, vDSP_Length(buffer.frameLength))
        let normalized = min(max((20 * log10(max(rms, 1e-6)) + 50) / 50, 0), 1)
        let release = Float(pow(0.5, Double(buffer.frameLength) / (buffer.format.sampleRate * 0.06)))
        lock.withLock { $0 = max(normalized, $0 * release) }
    }
}
