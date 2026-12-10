import Foundation
import Testing
import UserNotifications
@testable import Echo

/// Workstreams (2026-11-10, plugin 1.22's `work.py`): the plugin's list read, a report to the chat
/// that started one shown as a notice, its steps named, its notes said and tapped through.
@MainActor
struct WorkstreamsTests {
    static let answer = """
    redde-push work {"profile": "coder", "engine": "serve", "work": [
      {"id": "W2", "title": "Write the notes", "status": "needs_you", "session": "s2", "chat": "c1", "last": "", "engine": "api",
       "asked": "git push origin main", "created": 2000, "updated": 2010, "ended": null},
      {"id": "W1", "title": "Fix the build", "status": "done", "session": "s1", "chat": "c1",
       "last": "Fixed: a missing import.", "asked": "", "created": 1000, "updated": 1500, "ended": 1500}]}
    """

    @Test func readsThePluginsList() throws {
        let parsed = try #require(Workstream.parse(Self.answer))
        #expect(parsed.profile == "coder")
        #expect(parsed.work.map(\.id) == ["W2", "W1"])
        #expect(parsed.work[0].status == .needsYou && parsed.work[0].isOpen && parsed.work[0].asked == "git push origin main")
        #expect(parsed.work[0].viaAPI && !parsed.work[1].viaAPI, "run by the Hermes API's gateway (1.23), or the Dashboard (no engine: 1.22)")
        #expect(parsed.work[1].status == .done && !parsed.work[1].isOpen && parsed.work[1].ended == Date(timeIntervalSince1970: 1500))
        #expect(Workstream.parse("redde-push: this command is for the Redde app.") == nil, "a plugin older than 1.22")
    }

    @Test func listsAnAgentsFromOneChatOpenFirst() async {
        let store = Workstreams()
        store.connection = { "lab" }
        store.reachable = { true }
        var asked: [String] = []
        let fresh = Self.answer.replacingOccurrences(of: "\"created\": 2000, \"updated\": 2010", with: "\"created\": \(Int(Date.now.timeIntervalSince1970)), \"updated\": \(Int(Date.now.timeIntervalSince1970))")
            .replacingOccurrences(of: "\"updated\": 1500, \"ended\": 1500", with: "\"updated\": \(Int(Date.now.timeIntervalSince1970)), \"ended\": \(Int(Date.now.timeIntervalSince1970))")
        store.plugin = { asked.append($0); return fresh }
        await store.refresh("coder")
        #expect(asked == ["work list coder"])
        #expect(store.of("coder", chat: "c1").map(\.id) == ["W2", "W1"])
        #expect(store.of("coder", chat: "elsewhere").isEmpty)
        #expect(store.of("scout", chat: "c1").isEmpty)
    }

    /// Hermes 1.0 runs a Dashboard chat's workstreams through its API (plugin 1.65.0): the list
    /// says what's missing and which chat wanted one; Turn On saves it over the Dashboard.
    @Test func turnsWorkstreamsOnWhereTheAPIIsOff() async throws {
        let store = Workstreams()
        store.connection = { "lab" }
        store.reachable = { true }
        store.canTurnOn = { true }
        store.settle = .zero
        var needs = #"["api", "main_key", "key"]"#
        store.plugin = { _ in #"redde-push work {"profile": "scout", "engine": "none", "setup": \#(needs), "wanted": ["c1"], "work": []}"# }
        var saved: [JSONValue] = []
        store.saveAPISettings = { body in
            saved.append(body)
            needs = "[]"
            return .object(["ok": .bool(true), "hot_served": .bool(true), "live": .object(["applied": .bool(true), "state": .string("connected")])])
        }
        await store.refresh("scout")
        #expect(store.offersTurnOn("scout", chat: "c1") && !store.offersTurnOn("scout", chat: "c2"), "over the chat that wanted one only")
        #expect(await store.turnOn("scout") == nil)
        // The main profile's API on with a key of its own, then the bot's key: never the same key.
        #expect(saved.count == 2)
        #expect(saved.first?["enabled"]?.bool == true && saved.first?["profile"] == nil)
        let main = try #require(saved.first?["env"]?["API_SERVER_KEY"]?.string)
        let bot = try #require(saved.last?["env"]?["API_SERVER_KEY"]?.string)
        #expect(saved.last?["profile"]?.string == "scout" && saved.last?["enabled"] == nil, "a bot's API is the main listener's: only its key")
        #expect(main.count == 64 && bot.count == 64 && main != bot)
        #expect(!store.offersTurnOn("scout", chat: "c1"), "on: nothing more to offer")
    }

    @Test func turningOnNeverReplacesAKeyThatsThere() async {
        let store = Workstreams()
        store.connection = { "lab" }
        store.reachable = { true }
        store.canTurnOn = { true }
        store.settle = .zero
        var needs = #"["api"]"#
        store.plugin = { _ in #"redde-push work {"profile": "default", "engine": "none", "setup": \#(needs), "wanted": [], "work": []}"# }
        var saved: [JSONValue] = []
        store.saveAPISettings = { body in saved.append(body); needs = "[]"; return .object(["ok": .bool(true)]) }
        await store.refresh("default")
        #expect(await store.turnOn("default") == nil)
        #expect(saved == [.object(["enabled": .bool(true)])], "the API on, its key left as it is")
    }

    @Test func turningOnSaysWhyNotAndWhenARestartIsLeft() async {
        let store = Workstreams()
        store.connection = { "lab" }
        store.reachable = { true }
        store.canTurnOn = { true }
        store.settle = .zero
        store.plugin = { _ in #"redde-push work {"profile": "default", "setup": ["api"], "wanted": ["c1"], "work": []}"# }
        await store.refresh("default")
        #expect(store.offersTurnOn("default", chat: "c1"))
        // Hermes refused (a 409 with its reason, or an adapter it couldn't build).
        store.saveAPISettings = { _ in .object(["ok": .bool(true), "live": .object(["applied": .bool(false), "state": .string("unavailable"), "detail": .string("port 8642 is taken")])]) }
        #expect(await store.turnOn("default")?.contains("port 8642 is taken") == true)
        // Saved, but the plugin still sees no API: a restart is left to the person.
        store.saveAPISettings = { _ in .object(["ok": .bool(true), "hot_served": .bool(false)]) }
        #expect(await store.turnOn("default")?.contains("Restart Hermes") == true)
        // Not over the Dashboard: nothing offered.
        store.canTurnOn = { false }
        #expect(!store.offersTurnOn("default", chat: "c1"))
    }

    @Test func stopsOneAndSaysWhyNot() async {
        let store = Workstreams()
        store.reachable = { true }
        var asked: [String] = []
        store.plugin = { command in
            asked.append(command)
            if command.hasPrefix("work stop") {
                return command.hasSuffix("W2") ? #"redde-push work {"stopped": "W2"}"# : #"redde-push work {"error": "W1 isn't running."}"#
            }
            return Self.answer
        }
        #expect(await store.stop("W2", of: "coder") == nil)
        #expect(await store.stop("W1", of: "coder") == "W1 isn't running.")
        #expect(asked.contains("work stop coder W2"))
    }

    /// One run by the Hermes API is answered from the Work sheet: only the plugin may answer it.
    @Test func answersOneRunByTheAPI() async {
        let store = Workstreams()
        store.reachable = { true }
        var asked: [String] = []
        store.plugin = { command in
            asked.append(command)
            if command.hasPrefix("work answer") {
                return command.hasSuffix("W2 once") ? #"redde-push work {"answered": "W2", "choice": "once"}"# : #"redde-push work {"error": "W1 isn't waiting on an answer"}"#
            }
            return Self.answer
        }
        #expect(await store.answer("W2", of: "coder", with: "once") == nil)
        #expect(await store.answer("W1", of: "coder", with: "deny") == "W1 isn't waiting on an answer")
        #expect(asked.contains("work answer coder W2 once"))
    }

    /// Over the Hermes API a workstream's chat is a session like any other: kept out of the list.
    @Test func itsChatIsNoRowOverTheAPI() {
        #expect(HermesSessionsAPI.isWorkstreamChat("Work: W3 · Compare the quotes"))
        #expect(!HermesSessionsAPI.isWorkstreamChat("Work: the plan for Monday"))
        #expect(!HermesSessionsAPI.isWorkstreamChat(nil))
    }

    @Test func aReportIsANotice() throws {
        let text = "[Workstream W1 \"Fix the build\" finished. This is a report from your own workstream, not the user's words. Tell the user briefly what came of it, or answer exactly [SILENT] if there is nothing they need to hear.]\n\nFixed: a missing import."
        let (delivered, body) = try #require(Workstream.notice(text))
        #expect(delivered.kind == .task)
        #expect(delivered.title == "W1 finished: Fix the build")
        #expect(body == "Fixed: a missing import.")
        let stopped = try #require(Workstream.notice("[Workstream W3 \"Lab slow job\" was stopped. This is a report…]"))
        #expect(stopped.0.title == "W3 was stopped: Lab slow job" && stopped.1.isEmpty)
        #expect(Workstream.notice("[Workstream nonsense") == nil)
    }

    /// Hermes's apps leave a hidden turn out; Redde shows a workstream's report as its notice,
    /// folded once the agent answered, and an answer of [SILENT] not at all.
    @Test func theHiddenReportShowsInTheChat() async throws {
        let report = "[Workstream W1 \"Fix the build\" finished. This is a report from your own workstream, not the user's words.]\n\nFixed."
        let raw: [[String: Any]] = [
            ["role": "user", "text": "Fix the build in the background", "timestamp": 1000],
            ["role": "assistant", "text": "Started W1.", "timestamp": 1001],
            ["role": "user", "text": report, "display_kind": "hidden", "timestamp": 1500],
            ["role": "assistant", "text": "W1 is done: it was a missing import.", "timestamp": 1501],
            ["role": "user", "text": "[Workstream W2 \"Quiet\" finished. …]\n\nNothing.", "display_kind": "hidden", "timestamp": 1600],
            ["role": "assistant", "text": "[SILENT]", "timestamp": 1601],
            ["role": "user", "text": "Some other hidden turn", "display_kind": "hidden", "timestamp": 1700],
        ]
        let rows = try #require(JSONValue.parse(JSONSerialization.data(withJSONObject: raw)).array)
        let messages = await Conversation.readied(serveRows: rows)
        #expect(messages.map(\.text) == ["Fix the build in the background", "Started W1.", "Fixed.", "W1 is done: it was a missing import.", "Nothing."])
        #expect(messages[2].delivered?.title == "W1 finished: Fix the build" && messages[2].delivered?.noted == true)
        #expect(messages[4].delivered?.noted == false)
    }

    @Test func itsStepsAreNamed() {
        func step(_ args: [String: Any]) -> String? {
            let value = try? JSONValue.parse(JSONSerialization.data(withJSONObject: args))
            return BotMessages.stepName(ToolActivity(name: "redde_work", preview: nil, status: .completed, args: ToolActivity.args("redde_work", value)))
        }
        #expect(step(["action": "start", "title": "Fix the build", "brief": "Long\nbrief"]) == "Started a workstream: Fix the build")
        #expect(step(["action": "stop", "id": "w2"]) == "Stopped W2")
        #expect(step(["action": "send", "id": "W2", "text": "more"]) == "Gave W2 more to do")
        #expect(step(["action": "list"]) == "Checked on its workstreams")
    }

    @Test func itsNoteSaysWhatCameOfIt() {
        let done = UNMutableNotificationContent()
        #expect(PushNote(k: "work", s: "s1", t: "Fix the build", b: "Fixed: a missing import.", d: "Coder", w: "done", x: "W1", p: "coder").fill(done))
        #expect(done.title == "Fix the build" && done.subtitle == "Coder" && done.body == "Fixed: a missing import.")
        #expect(done.userInfo[PushNote.sessionKey] as? String == "s1")
        #expect(done.userInfo[PushNote.profileKey] as? String == "coder")
        #expect(done.userInfo[PushNote.titleKey] as? String == "W1 · Fix the build")
        #expect(done.userInfo[PushNote.botKey] == nil, "a tap opens the workstream, not the bot's chat")
        #expect(done.userInfo[PushNote.taskKey] == nil)
        #expect(done.userInfo[PushNote.viaAPIKey] == nil)
        let api = UNMutableNotificationContent()
        #expect(PushNote(k: "work", s: "api_1", t: "Fix the build", r: "api", x: "W1", p: "coder").fill(api))
        #expect(api.userInfo[PushNote.viaAPIKey] as? Bool == true, "a tap opens its chat over the Hermes API")

        let needs = UNMutableNotificationContent()
        #expect(PushNote(k: "work", s: "s2", t: "Write the notes", b: "git push origin main", d: "Coder", w: "needs", x: "W2", p: "coder").fill(needs))
        #expect(needs.title == "Coder needs your approval" && needs.subtitle == "W2 · Write the notes" && needs.body == "git push origin main")

        let mine = UNMutableNotificationContent()
        #expect(PushNote(k: "work", s: "s3", t: "Tidy", d: "default", w: "needs", x: "W3", p: "default").fill(mine))
        #expect(mine.title == "Redde needs your approval")
    }

    @Test func aTapOpensTheWorkstreamInItsProfile() {
        let router = LaunchRouter.shared
        router.requestSession("s2", profile: "coder", title: "W2 · Write the notes")
        #expect(router.consumeSession() == "s2")
        let place = router.consumeSessionPlace()
        #expect(place.profile == "coder" && place.title == "W2 · Write the notes" && place.viaAPI == nil)
        router.requestSession("api_9", profile: "coder", viaAPI: true)
        _ = router.consumeSession()
        #expect(router.consumeSessionPlace().viaAPI == true)
        router.requestSession("s3", profile: "default")
        _ = router.consumeSession()
        #expect(router.consumeSessionPlace().profile == nil, "the main agent's is no other profile")
    }
}
