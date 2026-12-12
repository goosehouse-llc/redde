import Foundation
import os

/// Events emitted while a turn streams back from the model.
nonisolated enum TurnEvent: Sendable, Equatable {
    /// A fragment of assistant text, in order.
    case textDelta(String)
    /// The backend's authoritative text for the reply, replacing whatever streamed. The API
    /// server rewrites `MEDIA:<path>` tags into inline images only in this final form, so a
    /// reply that sends a picture is wrong until it arrives.
    case textFinal(String)
    /// The text so far is the agent's working, written beside a tool call, not its answer
    /// (`message.interim`): it moves to the steps. `alreadyStreamed`: it came as text deltas;
    /// otherwise `text` is it.
    case interim(text: String, alreadyStreamed: Bool)
    /// Backend is doing something other than emitting text (tool call, thinking). Informational.
    case status(String)
    /// Prompt-processing progress before the first token (llama.cpp `return_progress`,
    /// fast lane only). `cached` tokens were already in the KV cache.
    case prefill(processed: Int, total: Int, cached: Int)
    /// Token accounting for the turn, sent at the end of the stream.
    case usage(TokenUsage)
    /// A fragment of the model's reasoning ("thinking"), streamed live where the backend allows.
    case reasoningDelta(String)
    /// The agent started a tool call. `args` is what it was called with, as text, where the
    /// backend sends it.
    case toolStarted(name: String, preview: String?, args: String? = nil)
    /// A tool call ended. `name` may be empty when the backend doesn't repeat it. `output` is
    /// what it returned, as text: the Dashboard sends it, the Hermes API's stream does not.
    case toolFinished(name: String, failed: Bool, output: String? = nil)
    /// The agent's task list, whole, as the host has it now (the Dashboard says so after every
    /// change the to-do tool makes).
    case todos([TodoItem])
    /// A delegated child agent started, called a tool, or finished.
    case subagent(SubagentUpdate)
    /// Server-side session id (Hermes ledger) this turn belongs to.
    case sessionID(String)
    /// API-server run id for this turn; needed to steer or stop it.
    case runID(String)
    /// The agent named the chat while it works (ACP `session_info_update`: OpenClaw, Claude Code).
    case title(String)
    /// A picture the agent handed over in its reply, bytes and all: an ACP `image` block, in a
    /// message or in what a tool returned (Claude Code reading a screenshot). Shown with the reply.
    case picture(Attachment)
    /// The agent is waiting on you (hermes serve): approval, clarifying question, sudo, secret.
    case interrupt(Interrupt, runtimeSession: String)
    /// A pending interrupt timed out on the gateway.
    case interruptExpired(id: String)
    /// Stream finished normally.
    case done
}

/// What a reply has streamed since its last working note, so a note whose words go on from it
/// counts as streamed. Hermes says so only when the two match exactly: a plan its stall guard took
/// up (Redde's plugin 1.49.0) carries "Let me now do that.", never streamed, and a note cut short in
/// the stream is sent again whole. Taken for unstreamed, the plan stayed as the reply's text and
/// came again as a note.
nonisolated struct StreamedText: Sendable {
    private(set) var text = ""

    /// The event, a working note marked streamed when it goes on from what streamed.
    mutating func pass(_ event: TurnEvent) -> TurnEvent {
        switch event {
        case let .textDelta(delta):
            text += delta
        case let .textFinal(final):
            text = final
        case let .interim(note, already):
            let streamed = already || Self.continues(text, in: note)
            if streamed { text = "" }
            if streamed, !already { return .interim(text: note, alreadyStreamed: true) }
        default:
            break
        }
        return event
    }

    /// What streamed before a reply's final text that the final text leaves out: Hermes 0.23.2's
    /// Hermes API sends no working note for a plan its stall guard took up, so the plan and the
    /// answer stream as one and the finished reply is the answer alone. Nil when nothing is left out.
    static func head(of shown: String, before final: String) -> String? {
        let shown = shown.trimmingCharacters(in: .whitespacesAndNewlines), final = final.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty, shown.count > final.count, shown.hasSuffix(final) else { return nil }
        let head = String(shown.dropLast(final.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return head.isEmpty ? nil : head
    }

    /// Whether `note` is what streamed (`shown`), going on or cut short past its first words.
    static func continues(_ shown: String, in note: String) -> Bool {
        let shown = shown.trimmingCharacters(in: .whitespacesAndNewlines), note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shown.isEmpty, !note.isEmpty else { return false }
        let common = zip(shown, note).prefix { $0 == $1 }.count
        return common >= min(shown.count, 100)
    }
}

/// One tool call as shown in the transcript.
nonisolated struct ToolActivity: Identifiable, Equatable, Sendable, Codable {
    enum Status: String, Codable, Sendable { case running, completed, failed }
    var id: UUID = UUID()
    var name: String
    var preview: String?
    var status: Status
    /// When the call started and ended, for the card's total. Absent on older saved replies.
    var startedAt: Date?
    var endedAt: Date?
    /// What the tool was called with and what it returned, as text for the step's detail, each
    /// cut to `detailCap` characters: a file read or a web page would bloat the transcript.
    /// Absent where the backend didn't send them (`Conversation.loadToolDetails` can fetch them).
    var args: String?
    var output: String?

    static let detailCap = 12_000

    /// Text for a step's detail: trimmed, nil when empty, cut at the cap with a note of how
    /// much is missing.
    static func detail(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        guard text.count > detailCap else { return text }
        return text.prefix(detailCap) + "\n… (" + String(localized: "\(text.count - detailCap) more characters") + ")"
    }

    /// A JSON value as that text. A string stays itself; an object becomes a line per field with
    /// text fields in full, so a terminal's `{"output": "…", "exit_code": 0}` reads as its
    /// output and not as one escaped line; anything else is compact JSON.
    static func detail(_ value: JSONValue?) -> String? {
        guard let value, !value.isNull else { return nil }
        switch value {
        case let .string(text):
            return detail(text)
        case let .object(fields):
            guard !fields.isEmpty else { return nil }
            return detail(fields.sorted { $0.key < $1.key }.map { key, field in
                guard let text = field.string else { return "\(key): \(field.displayText)" }
                return text.contains("\n") ? "\(key):\n\(text)" : "\(key): \(text)"
            }.joined(separator: "\n"))
        default:
            return detail(value.displayText)
        }
    }

    /// The call as the person should see it. From Hermes 0.21.3 a model reaches most tools
    /// through `tool_call`, which names the tool and carries its arguments; the Dashboard's live
    /// events name the tool itself, and so does this, for a transcript read back and for the
    /// Hermes API's stream. A `tool_call` that makes several calls at once stays as it is.
    static func unwrapped(name: String, args: JSONValue?) -> (name: String, args: JSONValue?) {
        guard name == "tool_call", let calls = args?["calls"]?.array, calls.count == 1,
              let inner = calls[0]["name"]?.string, !inner.isEmpty else { return (name, args) }
        return (inner, calls[0]["arguments"])
    }

    /// A call's arguments as its step keeps them: for reading (`detail`), except a card call's,
    /// kept as the JSON it came as, for the cards to be read from (`ReplyCards`).
    static func args(_ name: String, _ value: JSONValue?) -> String? {
        guard name == ReplyCards.tool, let value, !value.isNull,
              let data = try? JSONEncoder().encode(value), data.count < 256_000 else { return detail(value) }
        return String(decoding: data, as: UTF8.self)
    }

    /// A call's result as its step keeps it: for reading (`detail`), except a card call's (the
    /// plugin's answer, with the cards filled in), kept whole as JSON for `ReplyCards` to read
    /// (2026-11-22: the Dashboard sends a result parsed, which `detail` writes as "key: value"
    /// lines, and its verbose `result_text` is redacted and cut to its tail, so a show card's
    /// looked-up poster never reached the card).
    static func output(_ name: String, _ value: JSONValue?) -> String? {
        guard ReplyCards.carriesCards(name), let value, !value.isNull else { return detail(value) }
        if let text = value.string {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed.count < 256_000 ? trimmed : detail(trimmed)
        }
        guard let data = try? JSONEncoder().encode(value), data.count < 256_000 else { return detail(value) }
        return String(decoding: data, as: UTF8.self)
    }

    /// The same for JSON that arrives as text (a stored call's `arguments`): parsed when it
    /// parses, else shown as it came.
    static func detail(json text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        guard let value = try? JSONValue.parse(Data(text.utf8)) else { return detail(text) }
        return detail(value)
    }
}

/// One item of the agent's own task list: Hermes's to-do tool, `todo_list` (`todo` before 0.21.3).
nonisolated struct TodoItem: Identifiable, Equatable, Sendable, Codable {
    enum Status: String, Codable, Sendable {
        case pending, inProgress = "in_progress", completed, cancelled
    }
    var id: String
    var content: String
    var status: Status
    /// The item this one is a subtask of.
    var parent: String?
}

/// One delegated child agent, as seen from the parent turn. hermes serve streams these live;
/// the ledger SSE stream only reveals the goals, so rows there stay at "dispatched".
nonisolated struct SubagentActivity: Identifiable, Equatable, Sendable, Codable {
    enum Status: String, Codable, Sendable { case running, dispatched, completed, failed }
    var id: String               // subagent_id, or a synthesized delegate-tool id
    var goal: String
    var taskIndex: Int = 0
    var taskCount: Int = 1
    var depth: Int = 0
    var status: Status = .running
    var toolCount: Int = 0
    var lastTool: String?
    var summary: String?
    var durationSeconds: Double?
    var childSessionID: String?
    var model: String?
}

/// A live change to one subagent, carried by `TurnEvent.subagent`.
nonisolated struct SubagentUpdate: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case started, tool(String), progress(String), completed(succeeded: Bool, summary: String?, duration: Double?), dispatched }
    var id: String
    var goal: String
    var taskIndex: Int = 0
    var taskCount: Int = 1
    var depth: Int = 0
    var toolCount: Int?
    var childSessionID: String?
    var model: String?
    var phase: Phase
}

nonisolated extension SubagentUpdate {
    /// A child agent's event as Hermes words it, on the Dashboard's socket and in a Hermes API
    /// run's events alike (`subagent.start`, `.tool`, `.progress`, `.complete`).
    init?(event type: String, _ p: JSONValue) {
        guard let id = p["subagent_id"]?.string ?? p["child_session_id"]?.string else { return nil }
        let phase: Phase
        switch type {
        case "subagent.start": phase = .started
        case "subagent.tool": phase = .tool(p["tool_name"]?.string ?? "tool")
        case "subagent.progress": phase = .progress(p["text"]?.string ?? "")
        case "subagent.complete":
            let status = p["status"]?.string ?? "success"
            phase = .completed(succeeded: !(status == "error" || status == "failed" || status == "timeout"),
                               summary: p["summary"]?.string ?? p["text"]?.string, duration: p["duration_seconds"]?.number)
        default: return nil
        }
        self.init(id: id, goal: p["goal"]?.string ?? "", taskIndex: p["task_index"]?.int ?? 0,
                  taskCount: p["task_count"]?.int ?? 1, depth: p["depth"]?.int ?? 0,
                  toolCount: p["tool_count"]?.int, childSessionID: p["child_session_id"]?.string,
                  model: p["model"]?.string, phase: phase)
    }
}

nonisolated struct TokenUsage: Equatable, Sendable, Codable {
    /// Prompt tokens. On the fast lane this is the context the model saw for the one call. On the
    /// Hermes backends it is the session's running total across every API call, so it must not
    /// be read as context size; `contextUsed` carries that when the gateway reports it.
    var input: Int
    var output: Int
    /// Prompt tokens served from the prefix cache (llama.cpp reports this; the gateway doesn't).
    var cached: Int?
    /// Current context occupancy and window, when the backend states them.
    var contextUsed: Int? = nil
    var contextMax: Int? = nil

    var total: Int { input + output }
}

/// How a turn was let go of. A cancelled turn is a stopped one, and the host is told to stop it;
/// one the app only lets go of, because another conversation was opened, is left to the host to
/// finish, and its reply is there when the conversation is opened again (GitHub issue 12).
nonisolated final class TurnDeparture: Sendable {
    private let left = OSAllocatedUnfairLock(initialState: false)
    /// The app let go of the turn without stopping it.
    var hasLeft: Bool { left.withLock { $0 } }
    func leave() { left.withLock { $0 = true } }
}

/// What the client sends for one turn.
nonisolated struct TurnRequest: Sendable {
    var userText: String
    /// The message's own id: the Hermes API takes it as the run's idempotency key, so sending
    /// the same message again (after a connection that dropped while it went) finds the run it
    /// started rather than starting another.
    var turnKey: String? = nil
    /// Prior turns, oldest first, for stateless backends. Ignored when threading by id.
    var history: [Message]
    /// Hermes ledger session id (sessions transport). Created on first turn when nil.
    var sessionID: String?
    var model: String?
    var provider: String?
    /// "" or nil = gateway default; low … max.
    var reasoningEffort: String?
    var instructions: String?
    var attachments: [Attachment] = []
    /// Settings → Voice → Reply language (an ISO code); nil lets the model choose. Each
    /// transport asks for it in its own way (`ReplyLanguage`).
    var replyLanguage: String? = nil
    /// The units the agent is to give measurements in (`MeasureUnits`), as the setting is when the
    /// turn is made; nil leaves it to the agent.
    var units: MeasureUnits? = MeasureUnits.forAgent()
    /// On a question about the calendar, the calendars chosen in Settings → Agent → Calendars, for
    /// the agent to look at only (`CalendarChoice`); nil for every other message, and with all chosen.
    var calendars: [String]? { CalendarChoice.forAgent(asked: userText) }
    /// On a question about places, directions, maps or the weather, with Settings → Agent → Current
    /// Location on, roughly where the person is (`CurrentLocation`), as last kept; nil otherwise.
    var location: CurrentLocation.Here? { CurrentLocation.forAgent(asked: userText) }
    /// A message that asks for a chart or something to tap, typed (not a page's, nor one heard in
    /// the car or handed over by a live call): the agent is told what Redde draws (`VisualsNote`).
    var visuals: Bool { !brief && live == nil && !fromPage && VisualsNote.asks(userText) }
    /// On the Dashboard, the profile a new session is made on when it isn't the selected one
    /// (`Conversation.startElsewhere`); nil for the selected one.
    var profile: String? = nil
    /// Asked by voice in a car, with Settings → Voice → Short answers in the car on: the agent
    /// is asked to keep it short (`CarBrevity`), each transport in its own way.
    var brief = false
    /// Marked when the app lets go of the turn without stopping it; nil, every cancellation stops.
    var departure: TurnDeparture? = nil
    /// The folder a new conversation starts in on the Dashboard (a project's). Only the turn that
    /// opens the session uses it; the other connections have no folders.
    var folder: String? = nil
    /// The provider's fast tier for this turn: the conversation's switch, on the Hermes API, which
    /// keeps no such switch for a session itself (`RunChatControls`).
    var fast = false
    /// In a bot's chat, a message that @mentions other bots: the note saying which bot each tag
    /// means (`BotMentions.note`), sent after the message (the Dashboard only).
    var mentionNote: String? = nil
    /// An incognito chat (`Incognito`): the agent is told so; on the Dashboard its session is hidden.
    var incognito = false
    /// Sent by a page in a reply (`AgentPage`), not typed: no message of the person's shows for it,
    /// here or in the conversation opened again (`PageTurn`).
    var fromPage = false
    /// Handed over by GPT-Live (`LiveVoice`): the agent is told so, each transport in its own way.
    var live: LiveTurn? = nil
    /// The first words after the person answered an agent's call (`AgentCalls`): what the agent
    /// opened with, for it to be told so (`CallNote`), each transport in its own way.
    var answeringCall: String? = nil
    /// What the screens of MCP tools in this chat asked the agent be told (`McpAppNote`).
    var appContext: String? = nil
}

/// A turn GPT-Live handed to the agent: the recent spoken exchange it refers to (the person's
/// last words alone are often "yes" or "Thursday, not Friday"), for the agent's eyes only, and
/// whether the Dashboard takes it as a live voice turn itself (Hermes 0.21.3 and later), which
/// says the rest. Otherwise the note says it (`LiveVoiceNote`).
nonisolated struct LiveTurn: Sendable, Equatable {
    var context: String
    var surface: Bool
}

/// The turn a page in a reply started (`AgentPage`): which reply, and the page to read again after.
nonisolated struct PageTurn: Sendable {
    let message: UUID
    let path: String

    /// On the Hermes API, which keeps no hidden messages, a page's message says where it is from,
    /// and the conversation opened again leaves it out (`BotMessages.userMessage`).
    static let marker = "[From the page in the chat] "
    static func text(of request: TurnRequest) -> String { request.fromPage ? marker + request.userText : request.userText }
    static func isMarked(_ text: String) -> Bool { text.hasPrefix(marker) }
}

/// One selectable model as the gateway lists it.
nonisolated struct ModelChoice: Identifiable, Equatable, Sendable, Codable {
    var id: String { provider + "/" + model }
    var provider: String        // slug
    var providerName: String
    var model: String
    var name: String
    var isCurrent: Bool
    /// What it costs, when the provider says (Hermes's list, or Venice's own): `ModelPrice`.
    var price: ModelPrice? = nil
    /// How many tokens it reads, when known.
    var context: Int? = nil
    /// Whether its provider's address is on this network (localhost, a private or Tailscale
    /// address, a one-word or .local name); nil when the server didn't say. A custom endpoint that
    /// isn't (Venice) keeps a section of its own rather than folding into Local.
    var onThisNetwork: Bool? = nil

    nonisolated static func isOnThisNetwork(_ address: String) -> Bool? {
        guard let host = URL(string: address)?.host()?.lowercased() ?? URL(string: "http://" + address)?.host()?.lowercased(), !host.isEmpty else { return nil }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".ts.net") || host.hasSuffix(".lan") || !host.contains(".") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (127, _), (10, _), (192, 168): return true
        case (172, 16 ... 31), (100, 64 ... 127), (169, 254): return true
        default: return false
        }
    }
}

/// A model's price in US dollars per million tokens (asked 2026-11-07: "see current pricing on
/// each model").
nonisolated struct ModelPrice: Hashable, Sendable, Codable {
    var input: Double
    var output: Double
    var cacheRead: Double?

    var isFree: Bool { input == 0 && output == 0 }

    /// "$0.14", "$0.014", "free".
    static func dollars(_ value: Double) -> String {
        if value == 0 { return String(localized: "free", comment: "Model price: costs nothing") }
        let digits = value >= 0.1 ? 2 : value >= 0.01 ? 3 : 4
        return "$" + value.formatted(.number.precision(.fractionLength(0 ... digits)).grouping(.never).locale(Locale(identifier: "en_US")))
    }

    /// Under a model's name: "$0.14 in · $0.49 out per 1M tokens".
    var summary: String {
        if isFree { return String(localized: "Free", comment: "Model picker: a model that costs nothing") }
        return String(localized: "\(Self.dollars(input)) in · \(Self.dollars(output)) out per 1M tokens",
                      comment: "Model picker: a model's price, input and output, per million tokens")
    }

    /// Hermes's picker strings, already per million tokens: "$0.30", "free".
    static func hermes(_ text: String?) -> Double? {
        guard let text = text?.trimmingCharacters(in: .whitespaces).lowercased(), !text.isEmpty, text != "?" else { return nil }
        if text == "free" { return 0 }
        return Double(text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: ""))
    }
}

/// A chat Hermes won't delete while a reply is being written in it: the 0.23 gateway's Dashboard
/// (`session_busy`, 4001) and the Hermes API from 0.22.2 (409 `session_active_turn`). Said as
/// what to do, not as Hermes words it (found by the replay tests, HermesReplayTests).
nonisolated struct ChatBusyError: LocalizedError, Equatable {
    var errorDescription: String? {
        String(localized: "This chat is still working on a reply. Stop it, then delete it.", comment: "Deleting a chat Hermes is still answering in")
    }

    /// Hermes API: a 409 whose body names the turn under way.
    static func isBusy(_ error: any Error) -> Bool {
        if case .http(409, let body)? = error as? TransportError { return body.contains("session_active_turn") || body.contains("active turn") }
        return false
    }
}

nonisolated enum TransportError: LocalizedError {
    /// No key to send: none is stored, or the Keychain couldn't be read.
    static var noAPIKey: TransportError { Keychain.isShut ? .keychainShut : .missingAPIKey }

    case badURL
    case missingAPIKey
    /// The key may be there, but the Keychain is shut: the iPhone hasn't been unlocked since it
    /// was turned on (`Keychain.isShut`).
    case keychainShut
    case http(status: Int, body: String)
    case malformed(String)
    /// The server couldn't be reached before the turn was handed over; safe to send again later.
    case unreachable(String)
    /// The connection dropped after the server had the request; sending again could repeat it.
    case streamLost(String)

    var errorDescription: String? {
        switch self {
        case .badURL: String(localized: "The endpoint URL is invalid.")
        case .missingAPIKey: Self.missingKeyText
        case .keychainShut: String(localized: "Unlock your iPhone, then ask again: Redde can't read its keys until you do.")
        case let .http(status, body) where status == 404 && body.contains("Unknown or unconfigured profile"):
            // The Hermes API's /p/<profile>/ routes: the gateway doesn't serve that profile.
            String(localized: "This Hermes gateway doesn't serve the selected profile. Turn on gateway.multiplex_profiles in its config, or pick Default under Settings → Profile.")
        case let .http(status, body) where status == 401 && body.contains("gateway_auth_failed"):
            // Also what a profile's /p/<profile>/ routes answer to the main key.
            Self.keyRejectedText
        case let .http(status, body):
            String(localized: "Server returned HTTP \(status).") + (body.isEmpty ? "" : " \(body.prefix(300))")
        case let .malformed(detail): String(localized: "Unexpected response: \(detail)")
        case let .unreachable(detail): detail
        case let .streamLost(detail): String(localized: "The connection dropped mid-reply: \(detail)")
        }
    }
}

/// Redde's own messages that the connection card (`ConnectionProblemCard`) knows by their words,
/// one definition for both: in another language its English words don't match the translation.
nonisolated extension TransportError {
    static var missingKeyText: String { String(localized: "No API key is stored. Add one in Settings.") }
    static var keyRejectedText: String {
        String(localized: "The Hermes API rejected the key. A profile other than Default has its own key (API_SERVER_KEY in that profile's .env); enter it under Settings → Profile.")
    }
    static var missingLoginText: String { String(localized: "Hermes Dashboard username/password not set in Settings") }
    static var addKeyText: String { String(localized: "Add the gateway API key in Settings.") }
}

/// Tells a connection that never reached the server apart from every other failure, so the
/// conversation can hold the message and send it later instead of reporting an error.
nonisolated enum NetworkFailure {
    private static let urlCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
        .timedOut, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .callIsActive,
    ]
    /// ENETDOWN, ENETUNREACH, ECONNRESET, ENOTCONN, ETIMEDOUT, ECONNREFUSED, EHOSTDOWN, EHOSTUNREACH.
    private static let posixCodes: Set<Int> = [50, 51, 54, 57, 60, 61, 64, 65]

    static func isConnectivity(_ error: Error) -> Bool {
        if let transport = error as? TransportError {
            if case .unreachable = transport { return true }
            return false
        }
        if let url = error as? URLError { return urlCodes.contains(url.code) }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return urlCodes.contains(URLError.Code(rawValue: ns.code)) }
        if ns.domain == NSPOSIXErrorDomain { return posixCodes.contains(ns.code) }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error { return isConnectivity(underlying) }
        return false
    }
}

nonisolated protocol HermesTransport: Sendable {
    func stream(_ request: TurnRequest) -> AsyncThrowingStream<TurnEvent, Error>
    /// The turn under way in a stored session on the host, when the app isn't following it: it
    /// was closed while the agent worked, or the turn was started somewhere else. Nil when
    /// nothing is running or waiting there. Only the Dashboard keeps a turn that can be joined.
    func rejoin(stored: String) async throws -> RejoinedTurn?
    /// Calls `started` when the host starts a turn of its own in a stored session the app has
    /// open and isn't following: a kanban card the agent made, finished, waking it, say. The app
    /// then joins it as `rejoin` does, so a question it asks is put at once. Returns what ends the
    /// watch; nil where the host starts no turns the app could join (only the Dashboard does).
    func watchHost(stored: String, started: @escaping @MainActor @Sendable () -> Void) async -> (@MainActor @Sendable () -> Void)?
}

extension HermesTransport {
    func rejoin(stored: String) async throws -> RejoinedTurn? { nil }
    func watchHost(stored: String, started: @escaping @MainActor @Sendable () -> Void) async -> (@MainActor @Sendable () -> Void)? { nil }
}

/// A turn the app joins part-way (`HermesTransport.rejoin`).
nonisolated struct RejoinedTurn: Sendable {
    /// What was asked, when the host says.
    var question: String
    /// The turn from here on. It opens with what the reply says so far and with whatever the
    /// agent is waiting on a person for. Ending it stops listening, not the turn.
    var events: AsyncThrowingStream<TurnEvent, Error>
    /// Stops the turn on the host.
    var stop: @Sendable () -> Void
    /// The conversation as the host has it, for once the turn has ended: what happened before
    /// the app joined is there and not in `events`.
    var transcript: @Sendable () async throws -> [Message]
}

/// Shared plumbing: build a request, open the byte stream, surface non-2xx bodies as errors,
/// and hand SSE events to a per-transport decoder.
/// Splits a byte stream into lines, keeping the trailing newline so SSE's blank-line event
/// delimiters survive. Pure and testable.
nonisolated struct LineBuffer: Sendable {
    private var pending: [UInt8] = []

    /// Feed a chunk; returns every complete line it closes (each ending in "\n").
    mutating func append(_ data: Data) -> [String] {
        pending.append(contentsOf: data)
        var lines: [String] = []
        var start = 0
        while let nl = pending[start...].firstIndex(of: 0x0A) {
            lines.append(String(decoding: pending[start...nl], as: UTF8.self))
            start = nl + 1
        }
        if start > 0 { pending.removeFirst(start) }
        return lines
    }

    /// Whatever is left without a newline (a final line the server didn't terminate).
    mutating func flush() -> String? {
        guard !pending.isEmpty else { return nil }
        defer { pending.removeAll() }
        return String(decoding: pending, as: UTF8.self)
    }
}

/// Delivers a response body as `Data` chunks through a delegate, instead of `AsyncBytes`'
/// one-suspension-per-byte iteration. A token stream or a 48 kB/s PCM stream is hundreds of
/// chunks per second at most, not tens of thousands of awaits.
nonisolated final class ChunkedResponse: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var response: CheckedContinuation<HTTPURLResponse, Error>?
        var stream: AsyncThrowingStream<Data, Error>.Continuation?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    let chunks: AsyncThrowingStream<Data, Error>

    private override init() {
        let (stream, cont) = AsyncThrowingStream<Data, Error>.makeStream()
        chunks = stream
        super.init()
        state.withLock { $0.stream = cont }
    }

    /// Starts the request and returns once headers arrive. Cancelling the calling task cancels it.
    static func start(_ request: URLRequest, session: URLSession) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let delegate = ChunkedResponse()
        let task = session.dataTask(with: request)
        task.delegate = delegate
        delegate.state.withLock { $0.stream?.onTermination = { (_: AsyncThrowingStream<Data, Error>.Continuation.Termination) in task.cancel() } }
        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<HTTPURLResponse, Error>) in
                delegate.state.withLock { $0.response = c }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        return (response, delegate.chunks)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let c = state.withLock { s -> CheckedContinuation<HTTPURLResponse, Error>? in defer { s.response = nil }; return s.response }
        if let http = response as? HTTPURLResponse { c?.resume(returning: http) }
        else { c?.resume(throwing: TransportError.malformed("not an HTTP response")) }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        _ = state.withLock { $0.stream?.yield(data) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (respond, stream) = state.withLock { s -> (CheckedContinuation<HTTPURLResponse, Error>?, AsyncThrowingStream<Data, Error>.Continuation?) in
            defer { s.response = nil }
            return (s.response, s.stream)
        }
        if let error {
            respond?.resume(throwing: error)
            stream?.finish(throwing: error)
        } else {
            respond?.resume(throwing: TransportError.malformed("connection closed before headers"))
            stream?.finish()
        }
    }
}

nonisolated enum StreamingHTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120 // time between bytes; agent tool calls can be slow
        config.timeoutIntervalForResource = 600
        // Fail fast when there's no network: the conversation holds the message and retries,
        // rather than showing "thinking" for minutes while URLSession waits.
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": "Redde/\(Bundle.main.shortVersion) iOS"]
        return URLSession(configuration: config)
    }()

    /// Direct OpenAI-compatible servers: a local model with a long thread can think for well
    /// past ten minutes, so the whole-request cap is an hour. The idle limit stays at two
    /// minutes (llama.cpp streams prefill progress, and a dead host should still fail fast).
    static let longSession: URLSession = {
        let config = session.configuration
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config)
    }()

    /// `headers` are the person's own, for a reverse proxy in front of the server; the request's
    /// own fields are set after them and win.
    static func makeRequest(url: URL, apiKey: String?, headers: [String: String] = [:], body: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        request.httpBody = try encoder.encode(body)
        return request
    }

    /// Runs the request and yields decoded events. `makeRequest` builds the body inside the
    /// stream's own task, off the main actor: base64 of a photo and the JSON of a long history
    /// are not something to do on the UI thread between the tap and the first token. `decode`
    /// turns one SSE event into zero or more `TurnEvent`s and returns `true` when the stream is
    /// logically complete.
    static func run(
        session: URLSession = session,
        decode: @escaping @Sendable (SSEEvent) throws -> (events: [TurnEvent], finished: Bool),
        makeRequest: @escaping @Sendable () throws -> URLRequest
    ) -> AsyncThrowingStream<TurnEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var headersArrived = false
                do {
                    let request = try makeRequest()
                    let (http, chunks) = try await ChunkedResponse.start(request, session: session)
                    headersArrived = true
                    guard (200 ..< 300).contains(http.statusCode) else {
                        var body = Data()
                        for try await chunk in chunks where body.count < 2000 { body.append(chunk) }
                        throw TransportError.http(status: http.statusCode, body: String(decoding: body.prefix(2000), as: UTF8.self))
                    }
                    var parser = SSEParser()
                    var finished = false
                    // Split on raw newlines: `AsyncBytes.lines` would swallow the blank lines that
                    // delimit SSE events, and per-byte iteration is far too slow for a token stream.
                    var lineBuffer = LineBuffer()
                    outer: for try await chunk in chunks {
                        for line in lineBuffer.append(chunk) {
                            guard let event = parser.feed(line: line) else { continue }
                            let (events, done) = try decode(event)
                            events.forEach { continuation.yield($0) }
                            if done { finished = true; break outer }
                        }
                    }
                    if !finished, let rest = lineBuffer.flush() {
                        for event in parser.feed(rest + "\n") {
                            let (events, _) = try decode(event)
                            events.forEach { continuation.yield($0) }
                        }
                    }
                    if !finished, let last = parser.finish() {
                        let (events, _) = try decode(last)
                        events.forEach { continuation.yield($0) }
                    }
                    continuation.yield(.done)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    // Once headers are back the server has the turn: a dropped connection now is not
                    // something to send again.
                    if headersArrived, NetworkFailure.isConnectivity(error) {
                        continuation.finish(throwing: TransportError.streamLost(error.localizedDescription))
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

nonisolated extension Bundle {
    var shortVersion: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }
}


/// A tool approval the agent is waiting on (hermes serve only).
nonisolated struct ApprovalRequest: Identifiable, Equatable, Sendable, Codable {
    var id: String            // request_id
    var command: String
    var description: String?
    var choices: [String]     // once | session | always | deny
    /// One agent asking another, as Redde shows it (`AgentAsks.dressed`): a Hermes bot's hand-off
    /// held by Redde's plugin, its words put in names. Nil for every other request.
    var agentAsk: Bool? = nil
}

nonisolated extension ApprovalRequest {
    /// The kanban card the request names (`t_…`), as the claude bot's work does when the agent
    /// wants to put it in place: its change can be looked at before answering.
    var kanbanCard: String? {
        "\(command) \(description ?? "")".firstMatch(of: /\b(t_[0-9a-f]{6,})\b/).map { String($0.output.1) }
    }

    /// An `approval.request` as Hermes sends it, on the Dashboard's socket and in a Hermes API run's
    /// events. The choices are listed when the host lists them; a request that sends none says
    /// with two flags whether "this session" and "always" are on offer.
    init(payload p: JSONValue) {
        var choices = p["choices"]?.array?.compactMap(\.string) ?? []
        if choices.isEmpty {
            choices = ["once"]
            if p["allow_session"]?.bool ?? true { choices.append("session") }
            if p["allow_permanent"]?.bool ?? true { choices.append("always") }
            choices.append("deny")
        }
        // (The canonical session owner names it `prompt_id`, issue 81.)
        self.init(id: p["request_id"]?.string ?? p["prompt_id"]?.string ?? "", command: p["command"]?.string ?? "",
                  description: p["description"]?.string, choices: choices)
    }

    /// The two answers a pair of buttons can give: run it this once, or don't. Nil when the
    /// request doesn't offer both; then only the full card in the app can answer it.
    var yesNo: (approve: String, deny: String)? {
        guard choices.contains("deny"),
              let approve = choices.contains("once") ? "once" : choices.first(where: { $0 != "deny" }) else { return nil }
        return (approve, "deny")
    }
}

/// One clarifying question from the agent's `clarify` tool.
nonisolated struct ClarifyQuestion: Identifiable, Equatable, Sendable, Codable {
    var id: String          // qid ("" for the single-question form)
    var question: String
    var choices: [String]
    var multiSelect: Bool
    /// What the question is about, in Markdown, shown above its choices: a plan to approve.
    var detail: String? = nil
}

nonisolated struct ClarifyRequest: Identifiable, Equatable, Sendable, Codable {
    var id: String          // request_id
    var questions: [ClarifyQuestion]
    /// Batched requests answer per question_id; the single form answers the request as a whole.
    var isBatch: Bool
}

nonisolated struct SecretRequest: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var prompt: String
    var envVar: String
}

/// OpenAI-style multimodal input: text alone stays a string; with attachments it becomes
/// parts. Both parts dialects (sessions `input_*`, chat-completions bare names with a nested
/// image_url object) share this: text files inline into the prose, and anything else is
/// refused up front with the transport's name in the error.
nonisolated enum MultimodalInput {
    static func make(text: String, attachments: [Attachment],
                     textType: String, imageType: String, nestedImageURL: Bool,
                     transportName: String) throws -> JSONValue {
        guard !attachments.isEmpty else { return .string(text) }
        var parts: [JSONValue] = []
        var prose = text
        for att in attachments {
            switch att.kind {
            case .image:
                let url: JSONValue = nestedImageURL ? .object(["url": .string(att.dataURL)]) : .string(att.dataURL)
                parts.append(.object(["type": .string(imageType), "image_url": url]))
            case .text:
                if let add = att.promptAddendum { prose += "\n\n" + add }
            case .pdf, .other:
                throw AttachmentError.unsupported(att.kind == .pdf ? "PDF" : att.isVideo ? String(localized: "Video", comment: "As in \"Video attachments aren't supported on …\"") : String(localized: "File", comment: "As in \"File attachments aren't supported on …\""), transport: transportName)
            }
        }
        if !prose.isEmpty { parts.insert(.object(["type": .string(textType), "text": .string(prose)]), at: 0) }
        return .array(parts)
    }
}

/// Everything the gateway can pause a turn on.
nonisolated enum Interrupt: Equatable, Sendable {
    case approval(ApprovalRequest)
    case clarify(ClarifyRequest)
    case sudo(id: String)
    case secret(SecretRequest)

    var id: String {
        switch self {
        case let .approval(r): r.id
        case let .clarify(r): r.id
        case let .sudo(id): id
        case let .secret(r): r.id
        }
    }
}
