import Foundation
import Observation

/// One of an agent's workstreams (Redde's plugin 1.22, `work.py`): a job the main agent or a bot
/// handed to a hidden chat of its own (W1, W2…) that works on it by itself, while the chat that
/// started it goes on (asked 2026-11-10: "bot work streams for all bots"). The plugin keeps them;
/// Redde lists them with `/redde-push work list <profile> [chat]`, over the Dashboard or (1.23)
/// the Hermes API, whichever the app is on.
nonisolated struct Workstream: Equatable, Identifiable, Sendable {
    enum Status: String, Sendable {
        case starting, working, needsYou = "needs_you", done, failed, stopped
    }

    /// "W3".
    var id: String
    var title: String
    var status: Status
    /// Its own chat: the hidden session it runs in.
    var session: String
    /// The chat that started it.
    var chat: String
    /// What it said last, once it ended.
    var last: String
    /// What it waits on while it needs the person: the command to approve.
    var asked: String
    var created: Date
    var updated: Date
    var ended: Date?
    /// Run by the Hermes API's gateway (1.23), for a chat over the API: its chat is the API's, and
    /// its approval is answered from the Work sheet (only the plugin may, having started its run).
    /// Else by the Dashboard, where its chat is opened to answer.
    var viaAPI = false

    var isOpen: Bool { status == .starting || status == .working || status == .needsYou }

    /// The plugin's `work list` answer ("redde-push work {…}"); nil for anything else (a plugin
    /// older than 1.22 answers with its usage).
    static func parse(_ output: String) -> (profile: String, work: [Workstream], setup: Set<Setup>, wanted: [String])? {
        guard let json = PluginReply.json(output, "work"), let rows = json["work"]?.array else { return nil }
        let work = rows.compactMap { row -> Workstream? in
            guard let id = row["id"]?.string, !id.isEmpty, let session = row["session"]?.string, !session.isEmpty else { return nil }
            func date(_ key: String) -> Date? { row[key]?.number.map(Date.init(timeIntervalSince1970:)) }
            return Workstream(id: id, title: row["title"]?.string ?? "", status: Status(rawValue: row["status"]?.string ?? "") ?? .working,
                              session: session, chat: row["chat"]?.string ?? "", last: row["last"]?.string ?? "",
                              asked: row["asked"]?.string ?? "", created: date("created") ?? .now, updated: date("updated") ?? .now,
                              ended: date("ended"), viaAPI: row["engine"]?.string == "api")
        }
        let setup = Set((json["setup"]?.array ?? []).compactMap { $0.string.flatMap(Setup.init(rawValue:)) })
        return (json["profile"]?.string ?? "", work, setup, (json["wanted"]?.array ?? []).compactMap(\.string))
    }

    /// What a Hermes that keeps the Dashboard's chats in its gateway (1.0) lacks before an agent's
    /// workstreams can run there, through its Hermes API (plugin 1.65.0, `work_runs.setup`).
    enum Setup: String, Sendable {
        /// The API is off: turned on, on the main profile, whose listener serves every profile.
        case api
        /// The main profile has no key for the API.
        case mainKey = "main_key"
        /// This bot has no key of its own.
        case key
    }

    /// The plugin's report of one that ended, as the chat that started it got it (a hidden turn,
    /// `work.report_text`): `[Workstream W1 "title" finished. …]`, then its last words. As a
    /// notice: what came of it, without the plugin's instructions to the agent (which hold a
    /// bracket of their own, "[SILENT]": the head ends at the one before the blank line).
    static func notice(_ text: String) -> (Delivered, String)? {
        guard text.hasPrefix("[Workstream "),
              let head = text.firstMatch(of: /^\[Workstream (W\d+) "(.*?)" (finished|ended with an error|was stopped)\.[\s\S]*?\](?:\n\n|\s*$)/) else { return nil }
        let (ref, title) = (String(head.output.1), String(head.output.2))
        let line = switch head.output.3 {
        case "finished": String(localized: "\(ref) finished: \(title)", comment: "In a chat: a workstream (W1, a job the agent handed to a chat of its own) is done, and its title")
        case "was stopped": String(localized: "\(ref) was stopped: \(title)", comment: "In a chat: a workstream (W1) the agent started was stopped, and its title")
        default: String(localized: "\(ref) didn't finish: \(title)", comment: "In a chat: a workstream (W1) the agent started ended with an error, and its title")
        }
        return (Delivered(kind: .task, title: line), String(text[head.range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A `redde_work` call as a step's name: "Started a workstream: Fix the build".
    static func stepName(_ tool: ToolActivity) -> String? {
        guard tool.name == "redde_work", let args = tool.args else { return nil }
        let action = args.firstMatch(of: /(?m)^action: ([a-z]+)/)?.output.1
        let title = args.firstMatch(of: /(?m)^title: (.+)$/)?.output.1.trimmingCharacters(in: .whitespaces)
        let ref = args.firstMatch(of: /(?m)^id: (\S+)/)?.output.1.uppercased()
        switch action {
        case "start": return title.map { String(localized: "Started a workstream: \($0)", comment: "A step in a reply: the agent handed a job to a chat of its own, by its title") }
        case "stop": return ref.map { String(localized: "Stopped \($0)", comment: "A step in a reply: the agent stopped one of its workstreams (W1)") }
        case "send": return ref.map { String(localized: "Gave \($0) more to do", comment: "A step in a reply: the agent sent one of its workstreams (W1) more to do") }
        case "list", "read": return String(localized: "Checked on its workstreams", comment: "A step in a reply: the agent looked at how its workstreams stand")
        default: return nil
        }
    }
}

/// The workstreams of the agents whose chats are open, as last read: asked of the plugin when a
/// chat shows, when one of its turns ends and when a note about one comes, and every few seconds
/// while one is running. Over the app's connection, the Dashboard or the Hermes API.
@MainActor
@Observable
final class Workstreams {
    static let shared = Workstreams()

    /// By server and profile ("<connection>|scout").
    private(set) var lists: [String: [Workstream]] = [:]
    /// The plugin answered for workstreams on this server (1.22 or later).
    private(set) var available: Set<String> = []
    /// What an agent's workstreams still need on its Hermes (1.0), by the same key as `lists`.
    private(set) var setup: [String: Set<Workstream.Setup>] = [:]
    /// The chats whose agent wanted to start one lately and couldn't for want of that setup.
    private(set) var wanted: [String: [String]] = [:]

    @ObservationIgnored var plugin: PushService.PluginCommand = PushService.command(over: Settings.shared)
    @ObservationIgnored var reachable: () async -> Bool = { @MainActor in
        if Settings.shared.transport == .hermesServe { return await HermesServeClient.shared.canUse() }
        return Settings.shared.gatewayEndpoint(profile: "default") != nil
    }
    @ObservationIgnored var connection: () -> String = { Settings.shared.connectionKey }
    /// Saves the Hermes API's settings for a profile over the Dashboard, as its own Messaging page
    /// does (Hermes 1.0, `PUT /api/messaging/platforms/api_server`): the running gateway starts it.
    @ObservationIgnored var saveAPISettings: (JSONValue) async throws -> JSONValue = { body in
        try await HermesServeClient.shared.restJSON("PUT", "api/messaging/platforms/api_server", body: body)
    }
    /// Whether this app can set the API up: it saves over the Dashboard.
    @ObservationIgnored var canTurnOn: () -> Bool = { Settings.shared.transport == .hermesServe }
    /// How long Turn On waits for the plugin to see the API running.
    @ObservationIgnored var settle: Duration = .seconds(1)
    /// How often an agent with a running workstream is read again.
    @ObservationIgnored var interval: Duration = .seconds(5)
    @ObservationIgnored private var followers: [String: Int] = [:]
    @ObservationIgnored private var following: [String: Task<Void, Never>] = [:]

    func key(_ profile: String) -> String { connection() + "|" + profile }

    /// Those an agent started from one of its chats: open ones first, then those ended in the last day.
    func of(_ profile: String, chat: String?) -> [Workstream] {
        let all = lists[key(profile)] ?? []
        let mine = chat.map { chat in all.filter { $0.chat == chat } } ?? all
        let day = Date.now.addingTimeInterval(-86_400)
        return mine.filter { $0.isOpen || ($0.ended ?? $0.updated) > day }
            .sorted { ($0.isOpen ? 0 : 1, $1.created) < ($1.isOpen ? 0 : 1, $0.created) }
    }

    func refresh(_ profile: String) async {
        let key = key(profile)
        guard await reachable(), let output = try? await plugin("work list \(profile)") else { return }
        guard let parsed = Workstream.parse(output) else { available.remove(key); lists[key] = nil; return }
        available.insert(key)
        if lists[key] != parsed.work { lists[key] = parsed.work }
        if setup[key] ?? [] != parsed.setup { setup[key] = parsed.setup.isEmpty ? nil : parsed.setup }
        if wanted[key] ?? [] != parsed.wanted { wanted[key] = parsed.wanted.isEmpty ? nil : parsed.wanted }
    }

    /// Whether Redde should offer Turn On over a chat: its agent wanted a workstream there and
    /// couldn't, and Redde can set the API up (over the Dashboard).
    func offersTurnOn(_ profile: String, chat: String?) -> Bool {
        guard canTurnOn(), let chat, setup[key(profile)]?.isEmpty == false else { return false }
        return wanted[key(profile)]?.contains(chat) == true
    }

    /// Turns workstreams on for an agent, as the plugin said it needs (`setup`): the Hermes API
    /// switched on, and a key made for the main profile and for the bot where either has none. A
    /// key is made here and written to the server's .env; Redde doesn't keep it (the plugin uses it
    /// there). Never replaces a key that's there. What went wrong, else nil.
    func turnOn(_ profile: String) async -> String? {
        let need = setup[key(profile)] ?? []
        guard !need.isEmpty else { return nil }
        do {
            if need.contains(.api) || need.contains(.mainKey) {
                var body: [String: JSONValue] = [:]
                if need.contains(.api) { body["enabled"] = .bool(true) }
                if need.contains(.mainKey) { body["env"] = .object(["API_SERVER_KEY": .string(Self.newKey())]) }
                try Self.check(await saveAPISettings(.object(body)))
            }
            if need.contains(.key), profile != "default" {
                try Self.check(await saveAPISettings(.object(["profile": .string(profile),
                                                              "env": .object(["API_SERVER_KEY": .string(Self.newKey())])])))
            }
        } catch {
            return String(localized: "Hermes didn't turn them on: \(error.localizedDescription)",
                          comment: "Turn On Workstreams failed: the server's reason follows")
        }
        // The gateway starts the API as it saves; the plugin sees it a moment later.
        for _ in 0 ..< 5 {
            await refresh(profile)
            if setup[key(profile)] == nil { return nil }
            try? await Task.sleep(for: settle)
        }
        return String(localized: "Hermes saved it, but its API hasn't started. Restart Hermes to finish.",
                      comment: "Turn On Workstreams: the settings were saved but the server needs a restart")
    }

    /// A Hermes API key: 32 random bytes, as hex.
    nonisolated static func newKey() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0 ..< 32).map { _ in String(format: "%02x", UInt8.random(in: 0 ... 255, using: &generator)) }.joined()
    }

    /// The Dashboard's answer to a save: an error where it says it couldn't start the API.
    nonisolated static func check(_ answer: JSONValue) throws {
        guard answer["ok"]?.bool != false else { throw Refused(reason: answer["detail"]?.string ?? "") }
        if let live = answer["live"], live["state"]?.string == "unavailable" || live["state"]?.string == "not_configured" {
            throw Refused(reason: live["detail"]?.string ?? live["state"]?.string ?? "")
        }
    }

    /// Hermes's own words for why it didn't.
    nonisolated struct Refused: LocalizedError {
        var reason: String
        var errorDescription: String? { reason }
    }

    /// Stops one mid-turn. What the plugin said when it couldn't, else nil.
    func stop(_ ref: String, of profile: String) async -> String? {
        await ask("work stop \(profile) \(ref)", done: "stopped", of: profile)
    }

    /// Answers the approval one run by the Hermes API waits on ("once", "deny"): what the plugin
    /// said when it couldn't, else nil.
    func answer(_ ref: String, of profile: String, with choice: String) async -> String? {
        await ask("work answer \(profile) \(ref) \(choice)", done: "answered", of: profile)
    }

    private func ask(_ command: String, done: String, of profile: String) async -> String? {
        guard let output = try? await plugin(command), let json = PluginReply.json(output, "work") else {
            return String(localized: "Hermes didn't answer. Try again in a moment.", comment: "A workstream couldn't be stopped or answered: no answer from the server")
        }
        await refresh(profile)
        return json[done] == nil ? (json["error"]?.string ?? "") : nil
    }

    /// Read now and while anything of the agent's runs, for as long as something shows them.
    func follow(_ profile: String) {
        followers[profile, default: 0] += 1
        guard following[profile] == nil else { return }
        following[profile] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh(profile)
                let busy = (self.lists[self.key(profile)] ?? []).contains(where: \.isOpen)
                try? await Task.sleep(for: busy ? self.interval : self.interval * 6)
            }
        }
    }

    func unfollow(_ profile: String) {
        followers[profile, default: 1] -= 1
        guard followers[profile] ?? 0 <= 0 else { return }
        followers[profile] = nil
        following.removeValue(forKey: profile)?.cancel()
    }

    /// A note about one came (`PushNote.Kind.work`): its agent read again, when shown.
    func heard(_ note: PushNote) {
        guard note.kind == .work, let profile = note.p else { return }
        heard(profile: profile)
    }

    func heard(profile: String) {
        guard following[profile] != nil else { return }
        Task { await refresh(profile) }
    }
}
