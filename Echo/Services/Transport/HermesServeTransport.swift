import Foundation

/// One turn over the desktop gateway. Opens/resumes the session, submits the prompt, and maps
/// the event stream to `TurnEvent`s until the turn ends. Slash commands go to `slash.exec`.
/// If the socket drops mid-turn, waits for the client to reconnect, re-attaches to the session,
/// and either keeps streaming (turn still running) or backfills the reply from history.
nonisolated struct HermesServeTransport: HermesTransport {
    /// The phone's one shared client, or the watch's own.
    let client: HermesServeClient

    init(client: HermesServeClient) { self.client = client }
    #if !os(watchOS)
    @MainActor init() { client = .shared }
    #endif

    /// Mutable per-turn state shared between the event listener and the driver.
    @MainActor
    final class TurnState {
        var runtime: String
        var stored: String
        var streamed = ""
        var recovering = false
        /// The host has shown this turn running. Until then a word that the session is not
        /// running is about the turn before.
        var underWay = false
        /// The reconnect wait after a drop; cancelled with the turn so a stopped turn doesn't
        /// poll for 90 s and then pull the whole transcript into a finished continuation.
        var recoverTask: Task<Void, Never>?
        /// Non-nil while a turn is being joined and its session's id isn't known yet: the events
        /// that arrive meanwhile.
        var early: [HermesServeClient.Event]?
        /// The socket dropped during the turn: what came meanwhile wasn't heard (`settleGap`).
        var gapped = false
        init(runtime: String, stored: String) { self.runtime = runtime; self.stored = stored }
    }

    func stream(_ request: TurnRequest) -> AsyncThrowingStream<TurnEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                let client = self.client
                var listener: UUID?
                var state: TurnState?
                defer {
                    if let listener { client.removeListener(listener) }
                    state?.recoverTask?.cancel()
                }
                do {
                    try await client.ensureConnected()
                    let (runtime, stored) = try await client.openSession(
                        stored: request.sessionID, model: request.model, provider: request.provider,
                        reasoningEffort: request.reasoningEffort, folder: request.folder, hidden: request.incognito,
                        profile: request.profile)
                    let turn = TurnState(runtime: runtime, stored: stored)
                    state = turn
                    continuation.yield(.sessionID(stored))
                    #if !os(watchOS)
                    // A paired Hermes notifies this phone about the conversations it takes part in.
                    // (Not an incognito chat's: what it says isn't put on the Lock Screen.)
                    if client === HermesServeClient.shared, !request.incognito {
                        PushService.shared.follow(stored: stored, runtime: runtime, client: client,
                                                  server: Settings.shared.activeServerID.uuidString)
                    }
                    #endif

                    // A slash command: answered by Hermes at once, or (a skill, /plan, /queue…) a
                    // prompt it gives back to be sent as this turn, whose reply streams as any other.
                    var userText = request.userText
                    if userText.hasPrefix("/"), !request.fromPage {
                        switch try await Self.runSlash(userText, runtime: runtime, client: client) {
                        case let .shown(events):
                            for event in events { continuation.yield(event) }
                            continuation.yield(.done)
                            continuation.finish()
                            return
                        case let .submit(message, notice):
                            if let notice { continuation.yield(.status(notice)) }
                            userText = message
                        }
                    }

                    let finished = AsyncStream<Result<Void, Error>>.makeStream()
                    listener = client.addListener {
                        Self.hear($0, turn: turn, client: client, continuation: continuation, finished: finished.continuation)
                    }

                    var references: [String] = []
                    for att in request.attachments {
                        if let reference = try await Self.attach(att, runtime: runtime, client: client) { references.append(reference) }
                    }
                    // prompt.submit takes no instructions. What goes with the message for the agent
                    // (a reply language, where the person is, the car's request for a short answer)
                    // is handed to Redde's plugin, which gives it to the model with this message and
                    // leaves the message as it was typed; where the plugin can't, it rides on the
                    // message, and Redde hides it (`TurnNotes`, issue 72).
                    // A bot's chat: who the message's @tags are, part of the message either way.
                    let said = Self.prompt(userText, naming: references) + (request.mentionNote ?? "")
                    let notes = TurnNotes.riding(request)
                    let text = await Self.hand(notes, with: said, stored: stored, runtime: runtime, client: client) ? said : said + notes
                    var params: [String: JSONValue] = ["session_id": .string(runtime), "text": .string(text)]
                    // A page's message is the agent's to read, not a bubble (Hermes 0.21.0 and later).
                    if request.fromPage { params["display_kind"] = .string("hidden") }
                    // Handed over by GPT-Live, on a Hermes that knows such turns (0.21.3 and later): it
                    // tells its model itself, and keeps the spoken exchange out of the message.
                    if let live = request.live, live.surface {
                        params["surface"] = .string("voice-live")
                        params["voice_context"] = .string(LiveVoiceNote.voiceContext(live.context))
                    }
                    // The canonical session owner names the message once and for all (issue 81).
                    params = CanonicalRequests.submit(params, key: request.turnKey, canonical: client.sessionAuthority)
                    let submit = try await client.call("prompt.submit", params: .object(params))
                    // Resumed and sent again (issue 94): the reply comes under the id the resume gave.
                    if let resumed = client.runtimeIDs[stored] { turn.runtime = resumed }
                    if CanonicalRequests.waitsBehindATurn(submit, canonical: client.sessionAuthority) { continuation.yield(.status(String(localized: "queued behind a running turn…", comment: "Status under a reply"))) }

                    for await outcome in finished.stream {
                        if case let .failure(error) = outcome { throw error }
                        break
                    }
                    // Stop ends this loop by cancellation, which `for await` reports as a plain
                    // end of stream; without this the turn reads as done and the agent runs on.
                    try Task.checkCancellation()
                    await Self.settleGap(turn, client: client, continuation: continuation)
                    continuation.yield(.done)
                    continuation.finish()
                } catch is CancellationError {
                    // Stopped, the agent is told to stop. Left for another conversation, it goes on
                    // with the turn; the reply is there, or the turn is joined, when it is opened again.
                    if let state, request.departure?.hasLeft != true { client.interrupt(runtimeSession: state.runtime) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Hands a turn's notes to Redde's plugin on this Hermes, before the message they go with
    /// (`TurnNotes`): true when the plugin has them, and the message can go as it was typed.
    /// False with no plugin there, or one from before 1.21.0 (it isn't asked again for a while),
    /// and when the call fails or takes too long: the notes then ride on the message. The command
    /// names the session, so it is answered by the plugin of the session's own profile, the one
    /// whose hook the turn runs: a bot with an older copy, or none, says so itself.
    @MainActor
    static func hand(_ notes: String, with said: String, stored: String, runtime: String, client: HermesServeClient,
                     now: Date = .now) async -> Bool {
        guard client.takesTurnNotes(in: stored, at: now), let command = TurnNotes.command(stored: stored, said: said, notes: notes) else { return false }
        do {
            let reply = try await client.call("command.dispatch", params: .object([
                "session_id": .string(runtime), "name": .string("redde-push"), "arg": .string(command)]), timeout: 4)
            let output = reply["output"]?.string ?? ""
            if output == TurnNotes.kept { return true }
            // "redde-push turn refused…" is about this note; anything else is a plugin that doesn't know the command.
            if !output.hasPrefix("redde-push turn ") { client.turnNotesRefused(in: stored, at: now) }
        } catch is HermesServeClient.RPCError {
            client.turnNotesRefused(in: stored, at: now)   // no such command: the plugin isn't on this Hermes
        } catch {
            // The socket dropped or was slow: this turn's ride on the message.
        }
        return false
    }

    /// A turn the host starts in the session, heard as it begins (`HermesTransport.watchHost`):
    /// anything only a turn under way sends, about this session.
    func watchHost(stored: String, started: @escaping @MainActor @Sendable () -> Void) async -> (@MainActor @Sendable () -> Void)? {
        let client = self.client
        return await MainActor.run {
            let id = client.addListener { event in
                guard Self.turnEvents.contains(event.type), client.isSession(event.sessionID, stored: stored) else { return }
                started()
            }
            return { client.removeListener(id) }
        }
    }

    /// What only a turn under way sends.
    private static let turnEvents: Set<String> = [
        "message.start", "message.delta", "message.interim", "reasoning.delta", "reasoning.available", "tool.start", "tool.complete",
        "approval.request", "clarify.request", "sudo.request", "secret.request",
    ]

    /// One event from the host, for the turn being followed: what it means for the reply goes to
    /// `continuation`, and the turn's end to `finished`.
    @MainActor
    static func hear(_ event: HermesServeClient.Event, turn: TurnState, client: HermesServeClient,
                             continuation: AsyncThrowingStream<TurnEvent, Error>.Continuation,
                             finished: AsyncStream<Result<Void, Error>>.Continuation) {
        // A turn being joined doesn't know its session's id until the host has answered; what
        // arrives meanwhile is kept and heard then.
        if turn.early != nil {
            turn.early?.append(event)
            return
        }
        let p = event.payload
        switch event.type {
        case "connection.lost":
            turn.gapped = true
            guard !turn.recovering else { return }
            turn.recovering = true
            continuation.yield(.status(String(localized: "connection lost, reconnecting…", comment: "Status under a reply")))
            turn.recoverTask = Task { @MainActor in
                await Self.recover(turn, client: client, continuation: continuation, finished: finished)
            }
            return
        case "connection.restored":
            return
        default:
            break
        }
        guard event.sessionID == turn.runtime else { return }
        if turnEvents.contains(event.type) { turn.underWay = true }
        switch event.type {
        case "message.delta":
            if let t = p["text"]?.string, !t.isEmpty { turn.streamed += t; continuation.yield(.textDelta(t)) }
        case "reasoning.delta", "reasoning.available":
            if let t = p["text"]?.string { continuation.yield(.reasoningDelta(t)) }
        case "message.interim":
            // What streamed so far was working text beside a tool call: the answer starts again.
            // (Also when the note's words go on from what streamed: `StreamedText`.)
            let note = p["text"]?.string ?? ""
            let streamed = (p["already_streamed"]?.bool ?? true) || StreamedText.continues(turn.streamed, in: note)
            if streamed { turn.streamed = "" }
            continuation.yield(.interim(text: note, alreadyStreamed: streamed))
        case "tool.start":
            let name = p["name"]?.string ?? "tool"
            continuation.yield(.toolStarted(name: name, preview: p["context"]?.string, args: ToolActivity.args(name, p["args"])))
        case "tool.complete":
            let failed = p["error"] != nil && !(p["error"]?.isNull ?? true)
            // The whole result rides on the event (`result_text` is the host's own
            // rendering of it, sent in verbose mode).
            let name = p["name"]?.string ?? ""
            let card = ReplyCards.carriesCards(name) ? ToolActivity.output(name, p["result"]) : nil
            let output = card ?? ToolActivity.detail(p["result_text"]?.string) ?? ToolActivity.detail(p["result"])
                ?? ToolActivity.detail(p["error"])
            continuation.yield(.toolFinished(name: name, failed: failed, output: output))
        case "todo.updated":
            // The agent's task list, whole, after the to-do tool changed it.
            if let list = TodoList.list(p) { continuation.yield(.todos(list)) }
        case "subagent.start", "subagent.tool", "subagent.progress", "subagent.complete":
            if let update = Self.parseSubagent(event.type, p) { continuation.yield(.subagent(update)) }
        case "approval.request":
            continuation.yield(.interrupt(.approval(Self.parseApproval(p)), runtimeSession: turn.runtime))
        case "clarify.request":
            continuation.yield(.interrupt(.clarify(Self.parseClarify(p)), runtimeSession: turn.runtime))
        case "sudo.request":
            continuation.yield(.interrupt(.sudo(id: p["request_id"]?.string ?? ""), runtimeSession: turn.runtime))
        case "secret.request":
            let req = SecretRequest(id: p["request_id"]?.string ?? "", prompt: p["prompt"]?.string ?? "",
                                    envVar: p["env_var"]?.string ?? "")
            continuation.yield(.interrupt(.secret(req), runtimeSession: turn.runtime))
        case "approval.expire", "clarify.expire", "sudo.expire", "secret.expire":
            continuation.yield(.interruptExpired(id: p["request_id"]?.string ?? ""))
        case "status.update":
            if let t = p["text"]?.string {
                continuation.yield(.status(t))
                // Hermes's turn watchdog has stopped a stuck turn (0.23: "Turn aborted by the
                // liveness watchdog …; lease renewal stopped"). A turn stuck that hard sends no
                // message.complete after: 11-19 Code's chat said "working" 12 minutes on, under
                // Hermes's own word that it was over. It ends here, with Retry.
                if Self.watchdogAborted(t) {
                    finished.yield(.failure(TransportError.malformed(t.replacingOccurrences(of: "⚠️", with: "").trimmingCharacters(in: .whitespaces))))
                }
            }
        case "message.complete":
            // The turn's terminal event: final text (if nothing streamed), the
            // authoritative usage, and the status.
            if turn.streamed.isEmpty, let t = p["text"]?.string, !t.isEmpty { turn.streamed = t; continuation.yield(.textDelta(t)) }
            if let u = p["usage"], let input = (u["input"] ?? u["prompt"])?.int {
                continuation.yield(.usage(TokenUsage(input: input, output: (u["output"] ?? u["completion"])?.int ?? 0, cached: nil,
                                                     contextUsed: u["context_used"]?.int, contextMax: u["context_max"]?.int)))
            }
            if p["status"]?.string == "error" {
                finished.yield(.failure(TransportError.malformed(p["error"]?.string ?? p["text"]?.string ?? String(localized: "run failed", comment: "Why a reply failed, when the server gave no reason"))))
            } else {
                finished.yield(.success(()))
            }
        case "session.usage":
            // A periodic tick from the gateway while the turn runs (context occupancy
            // for the footer). It says nothing about whether the turn is over.
            if let u = p["usage"], let used = u["context_used"]?.int, let max = u["context_max"]?.int, max > 0 {
                continuation.yield(.usage(TokenUsage(input: (u["input"] ?? u["prompt"])?.int ?? 0,
                                                     output: (u["output"] ?? u["completion"])?.int ?? 0, cached: nil,
                                                     contextUsed: used, contextMax: max)))
            }
        case "session.info":
            // Hermes says where a session stands whenever something about it changes, and from
            // 0.21.3 once more a moment after a reply's last message. A message that goes out
            // the instant a reply ends (the outbox's next one) hears that late word about the
            // turn before, and must not take it for its own end.
            if p["running"]?.bool == true {
                turn.underWay = true
            } else if p["running"]?.bool == false, turn.underWay {
                finished.yield(.success(()))
            }
        case "error":
            finished.yield(.failure(TransportError.malformed(p["message"]?.string ?? String(localized: "gateway error", comment: "Why a reply failed, when the server gave no reason"))))
        default:
            break
        }
    }

    /// Hermes's word that its watchdog stopped the turn for good (not its earlier "attempting
    /// recovery", after which the turn may yet go on).
    nonisolated static func watchdogAborted(_ text: String) -> Bool {
        text.localizedCaseInsensitiveContains("turn aborted by the liveness watchdog")
    }

    /// Joins the turn under way in a stored session: one this run of the app didn't start, or
    /// lost track of when it was closed. Resuming the session attaches this client to it, and the
    /// host says where the turn stands: whether it is running, what the reply says so far, and
    /// what it is waiting on a person for, which is put to the listener like a new question.
    @MainActor
    func rejoin(stored: String) async throws -> RejoinedTurn? {
        let client = self.client
        try await client.ensureConnected()
        let turn = TurnState(runtime: "", stored: stored)
        turn.early = []
        let (events, continuation) = AsyncThrowingStream<TurnEvent, Error>.makeStream()
        let finished = AsyncStream<Result<Void, Error>>.makeStream()
        let listener = client.addListener {
            Self.hear($0, turn: turn, client: client, continuation: continuation, finished: finished.continuation)
        }
        let info: JSONValue
        do {
            info = try await client.resume(stored: stored, withMessages: false)
            guard let runtime = info["session_id"]?.string else { throw TransportError.malformed("resume gave no session id") }
            turn.runtime = runtime
        } catch {
            client.removeListener(listener)
            continuation.finish()
            throw error
        }
        // From here on events are heard as they come; first the ones that came during the call.
        let early = turn.early ?? []
        turn.early = nil
        // Asked before this listener was here (the turn began while no one followed it): put again.
        let waiting = client.replayOpenRequests(in: info, includingKnown: true)
        guard info["running"]?.bool == true || waiting > 0 else {
            client.removeListener(listener)
            continuation.finish()
            return nil
        }
        turn.underWay = true
        if let soFar = info["inflight"]?["assistant"]?.string, !soFar.isEmpty {
            turn.streamed = soFar
            continuation.yield(.textDelta(soFar))
        }
        for event in early { Self.hear(event, turn: turn, client: client, continuation: continuation, finished: finished.continuation) }
        #if !os(watchOS)
        if client === HermesServeClient.shared {
            PushService.shared.follow(stored: stored, runtime: turn.runtime, client: client, server: Settings.shared.activeServerID.uuidString)
        }
        #endif

        let task = Task { @MainActor in
            defer {
                client.removeListener(listener)
                turn.recoverTask?.cancel()
            }
            do {
                for await outcome in finished.stream {
                    if case let .failure(error) = outcome { throw error }
                    break
                }
                try Task.checkCancellation()
                await Self.settleGap(turn, client: client, continuation: continuation)
                continuation.yield(.done)
                continuation.finish()
            } catch is CancellationError {
                continuation.finish()   // no longer listened to; the turn goes on
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return RejoinedTurn(question: info["inflight"]?["user"]?.string ?? CanonicalRequests.answering(info) ?? "", events: events,
                            stop: { Task { @MainActor in client.interrupt(runtimeSession: turn.runtime) } },
                            transcript: { Conversation.messages(fromServeRows: try await client.history(stored: stored)) })
    }

    /// Single form `{question, choices, multi_select?}` or batch `{questions: [{qid, …}]}`.
    /// `subagent.*` frames arrive on the parent session; the child is identified by `subagent_id`.
    nonisolated static func parseSubagent(_ type: String, _ p: JSONValue) -> SubagentUpdate? {
        SubagentUpdate(event: type, p)
    }

    nonisolated static func parseApproval(_ p: JSONValue) -> ApprovalRequest {
        ApprovalRequest(payload: p)
    }

    nonisolated static func parseClarify(_ p: JSONValue) -> ClarifyRequest {
        let id = p["request_id"]?.string ?? p["prompt_id"]?.string ?? ""
        if let batch = p["questions"]?.array, !batch.isEmpty {
            return ClarifyRequest(id: id, questions: batch.map {
                ClarifyQuestion(id: $0["qid"]?.string ?? "", question: $0["question"]?.string ?? "",
                                choices: $0["choices"]?.array?.compactMap(\.string) ?? [],
                                multiSelect: $0["multi_select"]?.bool ?? false)
            }, isBatch: true)
        }
        return ClarifyRequest(id: id, questions: [
            ClarifyQuestion(id: "", question: p["question"]?.string ?? "",
                            choices: p["choices"]?.array?.compactMap(\.string) ?? [],
                            multiSelect: p["multi_select"]?.bool ?? false)], isBatch: false)
    }

    /// A turn whose socket dropped on the way: the reply as the host recorded it, when that has
    /// more than was heard. 2026-11-05 on Marta a reply stopped mid-word ("…the ElevenLabs on") for
    /// good: the host closes a client that falls behind, and the turn ended before the phone was
    /// back. What was heard then was the line before a tool step and part of the answer after it,
    /// and the host keeps those as two messages, so the old fill-in (the last one, if it began with
    /// all that was heard) never matched. The turn's messages since its question make the reply.
    @MainActor
    static func settleGap(_ turn: TurnState, client: HermesServeClient,
                          continuation: AsyncThrowingStream<TurnEvent, Error>.Continuation) async {
        guard turn.gapped, let rows = try? await client.history(stored: turn.stored) else { return }
        guard let text = recordedReply(Conversation.messages(fromServeRows: rows)), text.count > turn.streamed.count else { return }
        turn.streamed = text
        continuation.yield(.textFinal(text))
    }

    /// The last turn's reply in a transcript: its answers since the last question, in one.
    nonisolated static func recordedReply(_ messages: [Message]) -> String? {
        guard messages.last?.role == .assistant else { return nil }
        let start = (messages.lastIndex { $0.role == .user && !$0.isAside }).map { $0 + 1 } ?? 0
        let said = messages[start...].filter { $0.role == .assistant && !$0.isAside }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return said.isEmpty ? nil : said.joined(separator: "\n\n")
    }

    /// After a drop: wait for the socket, re-attach, then continue or backfill.
    @MainActor
    private static func recover(_ turn: TurnState, client: HermesServeClient,
                                continuation: AsyncThrowingStream<TurnEvent, Error>.Continuation,
                                finished: AsyncStream<Result<Void, Error>>.Continuation) async {
        guard await client.waitForConnection(timeout: 90) else {
            finished.yield(.failure(TransportError.malformed(String(localized: "lost the connection to Hermes Dashboard and couldn't get it back"))))
            return
        }
        do {
            let info = try await client.resume(stored: turn.stored, withMessages: true)
            guard let runtime = info["session_id"]?.string else { throw TransportError.malformed("resume gave no session id") }
            turn.runtime = runtime
            turn.recovering = false
            continuation.yield(.status(String(localized: "reconnected", comment: "Status under a reply: the connection is back")))
            // A question the host asked while the socket was down, or still waits on.
            client.replayOpenRequests(in: info)
            if info["running"]?.bool == true {
                turn.underWay = true
                return // still generating; events now arrive under the new runtime id
            }
            // The turn finished while we were away: what was missed is filled in as it ends (`settleGap`).
            finished.yield(.success(()))
        } catch {
            finished.yield(.failure(error))
        }
    }

    /// Hands an attachment to the host. A picture or a PDF is kept with the session and goes
    /// out with the next message by itself. Any other file is only put in the session's
    /// workspace: the host answers with a reference to it (`@file:attachments/notes.txt`), and
    /// the agent learns of the file only if the message names it. That reference is returned.
    /// The disk read and base64 of up to 8 MB happen off the main actor.
    ///
    /// A PDF the host can't turn into pages (no `pdftoppm` there, too big, not really a PDF,
    /// or a Hermes without `pdf.attach`) goes as a file instead, so the message still goes out.
    /// Hermes tells the agent where it is and to open it with its tools.
    @MainActor
    private static func attach(_ att: Attachment, runtime: String, client: HermesServeClient) async throws -> String? {
        let (method, params) = await Task.detached { Self.attachFrame(att, runtime: runtime) }.value
        do {
            let result = try await client.call(method, params: params)
            return method == "file.attach" ? result["ref_text"]?.string?.nilIfEmpty : nil
        } catch let error as HermesServeClient.RPCError where method == "pdf.attach" && pdfGoesAsFile(error) {
            let (_, fileParams) = await Task.detached { Self.fileFrame(att, runtime: runtime) }.value
            let result = try await client.call("file.attach", params: fileParams)
            return result["ref_text"]?.string?.nilIfEmpty
        }
    }

    /// `pdf.attach` refusals that sending the PDF as a file gets around: 5028 the host couldn't
    /// make its pages (`pdftoppm` missing, failed or too slow), 4018 too big for pages, 4017 not
    /// really a PDF, -32601 a Hermes that has no `pdf.attach`. Anything else (a busy or gone
    /// session) stays an error.
    nonisolated static func pdfGoesAsFile(_ error: HermesServeClient.RPCError) -> Bool {
        [5028, 4018, 4017, -32601].contains(error.code)
    }

    /// The message as it is submitted: what was typed, then the files it comes with, by the
    /// references the host gave for them.
    nonisolated static func prompt(_ text: String, naming references: [String]) -> String {
        guard !references.isEmpty else { return text }
        let named = references.joined(separator: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? named : text + "\n\n" + named
    }

    nonisolated private static func attachFrame(_ att: Attachment, runtime: String) -> (method: String, params: JSONValue) {
        switch att.kind {
        case .image:
            ("image.attach_bytes", .object(["session_id": .string(runtime), "content_base64": .string(att.data.base64EncodedString()),
                                            "filename": .string(att.filename)]))
        case .pdf:
            ("pdf.attach", .object(["session_id": .string(runtime), "content_base64": .string(att.data.base64EncodedString()),
                                    "filename": .string(att.filename)]))
        case .text, .other:
            fileFrame(att, runtime: runtime)
        }
    }

    /// Any attachment put in the session's workspace; the host answers with an `@file:` reference.
    nonisolated static func fileFrame(_ att: Attachment, runtime: String) -> (method: String, params: JSONValue) {
        ("file.attach", .object(["session_id": .string(runtime), "data_url": .string(att.dataURL), "name": .string(att.filename)]))
    }

    /// The level a typed `/reasoning <level>` asks for, or nil when the command is something
    /// else: no argument, a display word (`show`, `hide`, `full`, `clamp`), `--global`, or a level
    /// the host wouldn't accept. Case-insensitive; extra words after the level are ignored.
    nonisolated static func reasoningLevel(inSlash body: String) -> String? {
        let words = body.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard words.first == "reasoning", words.count > 1, !words.contains("--global") else { return nil }
        let levels: Set<String> = ["none", "minimal", "low", "medium", "high", "xhigh", "max", "ultra"]
        return levels.contains(words[1]) ? words[1] : nil
    }

    /// What a slash command comes to: words to show, or a prompt to send as the turn.
    enum SlashOutcome {
        case shown([TurnEvent])
        /// A skill's text, or the prompt behind /plan, /queue… (`notice`: a line Hermes adds).
        case submit(String, notice: String?)
    }

    /// `/help`, `/model`, custom user commands… `slash.exec` first; 4018 means "use dispatch".
    @MainActor
    static func runSlash(_ text: String, runtime: String, client: HermesServeClient) async throws -> SlashOutcome {
        let body = String(text.dropFirst())
        // `/reasoning <level>` goes to `config.set`: `slash.exec` mirrors /model, /fast and a few
        // others into the live agent but not /reasoning, so through it the level only changes
        // the host's slash worker and the conversation keeps thinking as before. show/hide/full/
        // clamp and --global stay on `slash.exec`. The picker follows, so the next new session
        // starts at the same level instead of snapping back.
        if let level = reasoningLevel(inSlash: body) {
            try await client.setSessionReasoning(runtimeSession: runtime, effort: level)
            #if os(watchOS)
            return .shown([.textDelta(String(localized: "Reasoning effort for this conversation: \(level)"))])
            #else
            if Settings.reasoningEfforts.contains(where: { $0.value == level }) { Settings.shared.reasoningEffort = level }
            return .shown([.textDelta(String(localized: "Reasoning effort for this conversation: \(Settings.effortLabel(level))"))])
            #endif
        }
        let parts = body.split(separator: " ", maxSplits: 1).map(String.init)
        // Hermes's canonical session owner (the Dashboard's by default from 1.0) runs no /compress
        // as a command (`unsupported_command`): it condenses a chat as an edit of the session,
        // with what was typed after it as the focus, as Hermes's own clients send it.
        if client.sessionAuthority, parts.first?.lowercased() == "compress" {
            let stored = client.runtimeIDs.first { $0.value == runtime }?.key ?? runtime
            let result = try await client.mutate(stored: stored, "compress", parts.count > 1 ? ["focus": .string(parts[1])] : [:])
            return .shown([.textDelta(compressed(result))])
        }
        let result: JSONValue
        do {
            result = try await client.call("slash.exec", params: .object(["session_id": .string(runtime), "command": .string(body)]))
        } catch let error as HermesServeClient.RPCError where error.code == 4018 {
            result = try await client.call("command.dispatch", params: .object([
                "session_id": .string(runtime), "name": .string(parts.first ?? body), "arg": .string(parts.count > 1 ? parts[1] : "")]))
        }
        return outcome(of: result)
    }

    /// What a `session.mutate compress` came to, in Hermes's words ("Compressed: 12 → 4 messages",
    /// and its note), as its own clients print it.
    nonisolated static func compressed(_ result: JSONValue) -> String {
        let summary = result["summary"] ?? result
        let said = [summary["headline"]?.string, summary["note"]?.string].compactMap { $0?.nilIfEmpty }.joined(separator: "\n")
        return said.isEmpty ? String(localized: "(done)", comment: "Shown when a slash command finished and said nothing") : said
    }

    /// A `slash.exec` or `command.dispatch` answer (GitHub #64). Hermes's own client sends a
    /// "skill" or "send" answer's `message` as the turn and shows `display` (the line as typed) as
    /// the person's bubble, never as the reply: Redde showed it as the reply, and the skill never ran.
    static func outcome(of result: JSONValue) -> SlashOutcome {
        let type = result["type"]?.string
        if type == "skill" || type == "send", let message = result["message"]?.string, !message.isEmpty {
            return .submit(message, notice: result["notice"]?.string?.nilIfEmpty)
        }
        let output = result["output"]?.displayText ?? ""
        if !output.isEmpty { return .shown([.textDelta(output)]) }
        // `prefill` (/undo): the text given back, to send again if wanted.
        if type == "prefill", let message = result["message"]?.string, !message.isEmpty { return .shown([.textDelta(message)]) }
        if type == nil { return .shown([.textDelta(String(localized: "(no output)", comment: "Shown when a slash command printed nothing"))]) }
        return .shown([.textDelta(result["message"]?.string ?? String(localized: "(done)", comment: "Shown when a slash command finished and said nothing"))])
    }
}
