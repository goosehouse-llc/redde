import Foundation
import Testing
@testable import Echo

/// MCP Apps (2026-12-11): the plugin's answers read, a screen's content policy, which reply a
/// call goes with, the note that tells the agent what a screen shows, the host's side of the
/// protocol with a page, and the service asking the plugin.
@MainActor
struct McpAppTests {
    static func json(_ text: String) -> JSONValue { try! JSONValue.parse(Data(text.utf8)) }

    static func reply(_ tools: [(String, String?)], text: String = "Done.") -> Message {
        var message = Message(role: .assistant, text: text)
        message.tools = tools.map { ToolActivity(name: $0.0, preview: nil, status: .completed, args: $0.1, output: nil) }
        return message
    }

    static func call(_ id: String, _ name: String = "mcp__labapps__lab_counter", start: Double, at: Double) -> McpApp.Call {
        .init(id: id, name: name, server: "labapps", tool: "lab_counter", uri: "ui://lab/counter.html",
              args: .object(["start": .number(start)]), result: .object([:]), at: Date(timeIntervalSince1970: at))
    }

    // MARK: The plugin's answers

    @Test func toolsWithScreensAreReadAndAnythingElseIsLeftOut() {
        let tools = McpApp.tools(Self.json("""
        {"apps": [
          {"name": "mcp__labapps__lab_counter", "server": "labapps", "tool": "lab_counter", "uri": "ui://lab/counter.html", "title": "Counter"},
          {"name": "mcp__labapps__lab_counter_add", "server": "labapps", "tool": "lab_counter_add", "uri": "ui://lab/counter.html", "visibility": ["app"]},
          {"name": "mcp__labapps__web", "server": "labapps", "tool": "web", "uri": "https://example.com/page.html"},
          {"name": "terminal", "server": "x", "tool": "terminal", "uri": "ui://x/y"}
        ]}
        """))
        #expect(tools.map(\.tool) == ["lab_counter", "lab_counter_add"])
        #expect(tools[0].visibility == ["model", "app"])
        #expect(tools[0].title == "Counter")
        #expect(tools[1].visibility == ["app"])
    }

    @Test func callsKeepTheirIdsAndOnesWithoutAreGivenOne() {
        let calls = McpApp.calls(Self.json("""
        {"calls": [
          {"id": "call_1", "name": "mcp__a__t", "server": "a", "tool": "t", "uri": "ui://a/t", "args": {"n": 1}, "result": {"content": []}, "at": 1800000000},
          {"name": "mcp__a__t", "server": "a", "tool": "t", "uri": "ui://a/t", "at": 1800000001},
          {"name": "mcp__a__t", "server": "a", "tool": "t", "uri": "ui://a/t", "at": 1800000001},
          {"name": "mcp__a__t", "server": "a", "tool": "t", "uri": "https://a/t"}
        ]}
        """))
        #expect(calls.count == 3)
        #expect(calls[0].id == "call_1")
        #expect(calls[0].args == .object(["n": .number(1)]))
        #expect(Set(calls.map(\.id)).count == 3)
        #expect(calls[1].args == .object([:]))
    }

    @Test func aScreenIsItsPageAndOnlyTheDomainsThatAreOrigins() throws {
        let screen = try #require(McpApp.screen(Self.json("""
        {"screen": {"html": "<p>hi</p>", "mimeType": "text/html;profile=mcp-app", "prefersBorder": false,
          "csp": {"connectDomains": ["https://api.example.com", "https://x.com; script-src *", "http://plain.example.com"],
                  "resourceDomains": ["https://*.cdn.example.com", "wss://live.example.com:8443", "https://a.com/path"]}}}
        """)))
        #expect(screen.html == "<p>hi</p>")
        #expect(screen.prefersBorder == false)
        #expect(screen.csp.connect == ["https://api.example.com"])
        #expect(screen.csp.resource == ["https://*.cdn.example.com", "wss://live.example.com:8443"])
        #expect(McpApp.screen(Self.json(#"{"screen": {"html": ""}}"#)) == nil)
        #expect(McpApp.screen(Self.json(#"{"error": "no"}"#)) == nil)
    }

    @Test func theDefaultPolicyLetsThePageReachNothing() {
        let header = McpApp.Policy().header
        #expect(header.contains("default-src 'none'"))
        #expect(header.contains("connect-src 'none'"))
        #expect(header.contains("frame-src 'none'"))
        #expect(header.contains("script-src 'self' 'unsafe-inline'"))
        #expect(!header.contains("https:"))
        let opened = McpApp.Policy(connect: ["https://api.example.com"], resource: ["https://cdn.example.com"]).header
        #expect(opened.contains("connect-src https://api.example.com"))
        #expect(opened.contains("script-src 'self' 'unsafe-inline' https://cdn.example.com"))
        #expect(opened.contains("img-src 'self' data: blob: https://cdn.example.com"))
    }

    // MARK: Which reply a call goes with

    @Test func eachReplyGetsItsOwnCallsNewestLast() {
        let first = Self.reply([("mcp__labapps__lab_counter", "start: 3")])
        let other = Self.reply([("terminal", nil)])
        let second = Self.reply([("mcp__labapps__lab_counter", "start: 9"), ("mcp__labapps__lab_counter", "start: 1")])
        let calls = [Self.call("a", start: 3, at: 1), Self.call("b", start: 9, at: 2), Self.call("c", start: 1, at: 3)]
        let placed = McpApp.attach([Message(role: .user, text: "go"), first, other, second], calls)
        #expect(placed[first.id]?.map(\.id) == ["a"])
        #expect(placed[second.id]?.map(\.id) == ["b", "c"])
        #expect(placed[other.id] == nil)
    }

    @Test func argumentsPickTheCallAndANameAloneStillPlacesOne() {
        // Two calls of the same tool, the newer with other arguments: the reply's step is the older.
        let reply = Self.reply([("mcp__labapps__lab_counter", "start: 3")])
        let placed = McpApp.attach([reply], [Self.call("a", start: 3, at: 1), Self.call("b", start: 5, at: 2)])
        #expect(placed[reply.id]?.map(\.id) == ["a"])
        // Arguments the step doesn't show the same way (the API's raw JSON text): by name.
        let raw = Self.reply([("mcp__labapps__lab_counter", #"{"start":3}"#)])
        #expect(McpApp.attach([raw], [Self.call("a", start: 3, at: 1)])[raw.id]?.map(\.id) == ["a"])
    }

    @Test func aCallLeftOverAfterAReplyIsNotGivenToAnOlderOne() {
        let older = Self.reply([("mcp__labapps__lab_counter", nil)])
        let newer = Self.reply([("mcp__labapps__lab_counter", nil)])
        // Three calls for two steps: the newest is the newer reply's; the middle one (a cut turn) goes nowhere.
        let placed = McpApp.attach([older, newer], [Self.call("a", start: 1, at: 1), Self.call("b", start: 2, at: 2), Self.call("c", start: 3, at: 3)])
        #expect(placed[newer.id]?.map(\.id) == ["c"])
        #expect(placed[older.id]?.map(\.id) == ["b"])
    }

    @Test func onlyRepliesWithMcpStepsMayHaveScreens() {
        #expect(McpApp.mayHaveScreens(Self.reply([("mcp__a__b", nil)])))
        #expect(!McpApp.mayHaveScreens(Self.reply([("terminal", nil)])))
        var mine = Message(role: .user, text: "hi")
        mine.tools = [ToolActivity(name: "mcp__a__b", preview: nil, status: .completed, args: nil, output: nil)]
        #expect(!McpApp.mayHaveScreens(mine))
    }

    // MARK: Telling the agent

    @Test func theNoteRidesOnTheMessageAndComesOffAgain() {
        let said = "Counter: at 5\nlast added: 2 [twice]"
        let sent = "What's it at now?" + McpAppNote.note(said)
        #expect(sent.hasPrefix("What's it at now?\n\n[Screens now: "))
        #expect(!sent.dropFirst("What's it at now?".count + 2).contains("\n"))
        #expect(McpAppNote.strip(sent) == "What's it at now?")
        #expect(ReplyLanguage.stripNote(sent) == "What's it at now?")
        #expect(McpAppNote.strip("A list [of things]") == "A list [of things]")
        #expect(McpAppNote.note(String(repeating: "x", count: 10_000)).count < McpAppNote.limit + 40)
        #expect(McpAppNote.instruction(said).contains("Counter: at 5"))
    }

    // MARK: The host's side

    final class Host {
        var posted: [JSONValue] = []
        var opened: [URL] = []
        var said: [String] = []
        var heights: [CGFloat] = []
        var kept: [String] = []
        var modes: [String] = []
        var toolCalls: [(String, JSONValue)] = []
        var sayWorks = true
        var failCall = false

        @MainActor func host(say: Bool = true) -> McpAppBridge.Host {
            let post: @MainActor (JSONValue) -> Void = { self.posted.append($0) }
            let callTool: @MainActor (String, JSONValue) async throws -> JSONValue = { name, args in
                self.toolCalls.append((name, args))
                if self.failCall { throw McpApps.Failure.refused("lab_reset can't be called from a screen.") }
                let text: JSONValue = .object(["type": .string("text"), "text": .string("4")])
                return .object(["content": .array([text])])
            }
            let read: @MainActor (String) async throws -> JSONValue = { uri in
                .object(["contents": .array([.object(["uri": .string(uri)])])])
            }
            let open: @MainActor (URL) -> Void = { self.opened.append($0) }
            var sayer: (@MainActor (String) -> Bool)? = nil
            if say {
                sayer = { (text: String) -> Bool in
                    self.said.append(text)
                    return self.sayWorks
                }
            }
            let resize: @MainActor (CGFloat) -> Void = { self.heights.append($0) }
            let mode: @MainActor (String) -> String = { wanted in
                self.modes.append(wanted)
                return wanted
            }
            let keep: @MainActor (String) -> Void = { self.kept.append($0) }
            return McpAppBridge.Host(post: post, callTool: callTool, readResource: read, openLink: open, say: sayer,
                                     resize: resize, displayMode: mode, keepContext: keep)
        }

        func answer(_ id: Int) -> JSONValue? { posted.last { $0["id"]?.number == Double(id) } }
        func notifications(_ method: String) -> [JSONValue] { posted.filter { $0["method"]?.string == method } }
    }

    static func request(_ id: Int, _ method: String, _ params: String = "{}") -> JSONValue {
        json(#"{"jsonrpc": "2.0", "id": \#(id), "method": "\#(method)", "params": \#(params)}"#)
    }

    static func note(_ method: String, _ params: String = "{}") -> JSONValue {
        json(#"{"jsonrpc": "2.0", "method": "\#(method)", "params": \#(params)}"#)
    }

    func bridge(_ host: Host, say: Bool = true) -> McpAppBridge {
        let call = Self.call("call_1", start: 3, at: 1)
        let context = McpAppBridge.context(call: call, tool: nil, dark: true, variables: ["--color-accent": "#FF0000"], width: 390,
                                           maxHeight: 560, mobile: true)
        var made = call
        made.result = .object(["content": .array([.object(["type": .string("text"), "text": .string("The counter is at 3.")])])])
        return McpAppBridge(call: made, tool: nil, context: context, host: host.host(say: say))
    }

    @Test func initializeTellsThePageWhereItIsAndInitializedHandsItTheCall() throws {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.request(1, "ui/initialize", #"{"protocolVersion": "2026-01-26", "appCapabilities": {"availableDisplayModes": ["inline", "fullscreen"]}}"#))
        let result = try #require(host.answer(1)?["result"])
        #expect(result["protocolVersion"]?.string == McpApp.protocolVersion)
        #expect(result["hostInfo"]?["name"]?.string == "Redde")
        #expect(result["hostContext"]?["theme"]?.string == "dark")
        #expect(result["hostContext"]?["toolInfo"]?["id"]?.string == "call_1")
        #expect(result["hostContext"]?["styles"]?["variables"]?["--color-accent"]?.string == "#FF0000")
        #expect(result["hostContext"]?["platform"]?.string == "mobile")
        #expect(host.notifications("ui/notifications/tool-input").isEmpty)

        bridge.receive(Self.note("ui/notifications/initialized"))
        bridge.receive(Self.note("ui/notifications/initialized"))
        #expect(host.notifications("ui/notifications/tool-input").map { $0["params"]?["arguments"]?["start"]?.number } == [3])
        #expect(host.notifications("ui/notifications/tool-result").first?["params"]?["content"]?.array?.first?["text"]?.string == "The counter is at 3.")
        #expect(bridge.ready)
    }

    @Test func aPageCallsItsServerAndHearsWhyNot() async throws {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.request(2, "tools/call", #"{"name": "lab_counter_add", "arguments": {"by": 1}}"#))
        try await Task.sleep(for: .milliseconds(50))
        #expect(host.toolCalls.first?.0 == "lab_counter_add")
        #expect(host.answer(2)?["result"]?["content"]?.array?.first?["text"]?.string == "4")

        host.failCall = true
        bridge.receive(Self.request(3, "tools/call", #"{"name": "lab_reset"}"#))
        try await Task.sleep(for: .milliseconds(50))
        #expect(host.answer(3)?["error"]?["code"]?.number == -32000)
        #expect(host.answer(3)?["error"]?["message"]?.string?.contains("can't be called") == true)

        bridge.receive(Self.request(4, "tools/call", #"{"arguments": {}}"#))
        #expect(host.answer(4)?["error"]?["code"]?.number == -32602)

        bridge.receive(Self.request(5, "resources/read", #"{"uri": "ui://lab/other"}"#))
        try await Task.sleep(for: .milliseconds(50))
        #expect(host.answer(5)?["result"]?["contents"]?.array?.first?["uri"]?.string == "ui://lab/other")
    }

    @Test func onlyWebLinksOpen() {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.request(1, "ui/open-link", #"{"url": "https://example.com/a"}"#))
        bridge.receive(Self.request(2, "ui/open-link", #"{"url": "tel:5551234"}"#))
        bridge.receive(Self.request(3, "ui/open-link", #"{"url": "javascript:alert(1)"}"#))
        #expect(host.opened.map(\.absoluteString) == ["https://example.com/a"])
        #expect(host.answer(1)?["result"] != nil)
        #expect(host.answer(2)?["error"] != nil)
        #expect(host.answer(3)?["error"] != nil)
    }

    @Test func aPageSendsAMessageButNotAStreamOfThem() {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.request(1, "ui/message", #"{"role": "user", "content": {"type": "text", "text": "Reset the counter"}}"#))
        bridge.receive(Self.request(2, "ui/message", #"{"role": "user", "content": {"type": "text", "text": "Again"}}"#))
        bridge.receive(Self.request(3, "ui/message", #"{"role": "user", "content": [{"type": "text", "text": "   "}]}"#))
        #expect(host.said == ["Reset the counter"])
        #expect(host.answer(1)?["result"] != nil)
        #expect(host.answer(2)?["error"]?["message"]?.string?.contains("Too soon") == true)
        #expect(host.answer(3)?["error"]?["code"]?.number == -32602)

        let quiet = Host()
        self.bridge(quiet, say: false).receive(Self.request(1, "ui/message", #"{"role": "user", "content": {"type": "text", "text": "Hi"}}"#))
        #expect(quiet.said.isEmpty)
        #expect(quiet.answer(1)?["error"] != nil)
    }

    @Test func fullScreenOnlyWhenThePageSaidItCould() {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.request(1, "ui/request-display-mode", #"{"mode": "fullscreen"}"#))
        #expect(host.answer(1)?["result"]?["mode"]?.string == "inline")
        #expect(host.modes.isEmpty)
        bridge.receive(Self.request(2, "ui/initialize", #"{"appCapabilities": {"availableDisplayModes": ["inline", "fullscreen", "pip"]}}"#))
        bridge.receive(Self.request(3, "ui/request-display-mode", #"{"mode": "fullscreen"}"#))
        #expect(host.answer(3)?["result"]?["mode"]?.string == "fullscreen")
        bridge.receive(Self.request(4, "ui/request-display-mode", #"{"mode": "pip"}"#))
        #expect(host.modes == ["fullscreen"])
    }

    @Test func sizeContextAndTheRest() {
        let host = Host()
        let bridge = bridge(host)
        bridge.receive(Self.note("ui/notifications/size-changed", #"{"width": 300, "height": 412}"#))
        bridge.receive(Self.note("ui/notifications/size-changed", #"{"height": -4}"#))
        #expect(host.heights == [412])

        bridge.receive(Self.request(1, "ui/update-model-context", #"{"content": [{"type": "text", "text": "At 5"}], "structuredContent": {"count": 5}}"#))
        #expect(host.kept == [#"At 5"# + "\n" + #"{"count":5}"#])
        bridge.receive(Self.request(2, "ping"))
        #expect(host.answer(2)?["result"] != nil)
        bridge.receive(Self.request(3, "sampling/createMessage"))
        #expect(host.answer(3)?["error"]?["code"]?.number == -32601)
        bridge.receive(Self.json(#"{"jsonrpc": "1.0", "id": 9, "method": "ping"}"#))
        #expect(host.answer(9) == nil)
    }

    @Test func thePageHearsOfChangesOnlyOnceReadyAndOnlyWhatChanged() {
        let host = Host()
        let bridge = bridge(host)
        bridge.update(["theme": .string("light")])
        #expect(host.notifications("ui/notifications/host-context-changed").isEmpty)
        bridge.receive(Self.note("ui/notifications/initialized"))
        bridge.update(["theme": .string("light"), "displayMode": .string("fullscreen")])
        let changed = host.notifications("ui/notifications/host-context-changed")
        #expect(changed.count == 1)
        #expect(changed.first?["params"]?.object?.keys.sorted() == ["displayMode"])
        bridge.teardown()
        #expect(host.posted.last?["method"]?.string == "ui/resource-teardown")
    }

    // MARK: The service

    final class Plugin {
        var asked: [String] = []
        /// A plugin before 1.66.0: no apps command at all.
        var old = false
        var index = #"redde-push apps {"apps": [{"name": "mcp__labapps__lab_counter", "server": "labapps", "tool": "lab_counter", "uri": "ui://lab/counter.html"}]}"#
        var calls = #"redde-push apps {"calls": [{"id": "c1", "name": "mcp__labapps__lab_counter", "server": "labapps", "tool": "lab_counter", "uri": "ui://lab/counter.html", "args": {"start": 3}, "at": 1}]}"#
    }

    func service(_ plugin: Plugin) -> McpApps {
        let apps = McpApps()
        apps.serverKey = { "server-1|" }
        apps.plugin = { words in
            plugin.asked.append(words)
            if plugin.old { return "redde-push: unknown command apps" }
            if words.hasPrefix("apps index") { return plugin.index }
            if words.hasPrefix("apps calls") { return plugin.calls }
            if words.hasPrefix("apps ui") { return #"redde-push apps {"screen": {"html": "<p>Counter</p>"}}"# }
            if words.hasPrefix("apps call ") { return #"redde-push apps {"error": "lab_reset can't be called from a screen."}"# }
            return "redde-push: unknown command"
        }
        return apps
    }

    @Test func aChatsCallsArePlacedOnceAndAskedForAgainOnlyWithNewSteps() async throws {
        let plugin = Plugin()
        let apps = service(plugin)
        let chat = McpApps.Chat(session: "s1", profile: "default")
        let reply = Self.reply([("mcp__labapps__lab_counter", "start: 3")])
        await apps.refresh(chat, messages: [reply])
        #expect(apps.calls(in: chat, under: reply.id).map(\.id) == ["c1"])
        #expect(apps.tool(named: "mcp__labapps__lab_counter", in: chat)?.server == "labapps")
        #expect(plugin.asked == ["apps index default", "apps calls default s1"])
        await apps.refresh(chat, messages: [reply])
        #expect(plugin.asked.count == 2)

        let screen = try await apps.screen(for: Self.call("c1", start: 3, at: 1), in: chat)
        _ = try await apps.screen(for: Self.call("c1", start: 3, at: 1), in: chat)
        #expect(screen.html == "<p>Counter</p>")
        #expect(plugin.asked.filter { $0.hasPrefix("apps ui") }.count == 1)

        await #expect(throws: McpApps.Failure.refused("lab_reset can't be called from a screen.")) {
            try await apps.callTool("lab_reset", arguments: .object([:]), server: "labapps", in: chat)
        }
    }

    @Test func mcpToolsWithoutScreensAskForNoCalls() async {
        let plugin = Plugin()
        let apps = service(plugin)
        let chat = McpApps.Chat(session: "s1", profile: "sol")
        await apps.refresh(chat, messages: [Self.reply([("mcp__files__read", nil)])])
        #expect(plugin.asked == ["apps index sol"])
        #expect(apps.placed.isEmpty)
    }

    @Test func anOlderPluginIsAskedOnce() async {
        let plugin = Plugin()
        plugin.old = true
        let apps = service(plugin)
        let chat = McpApps.Chat(session: "s1", profile: "default")
        let reply = Self.reply([("mcp__labapps__lab_counter", nil)])
        await apps.refresh(chat, messages: [reply])
        await apps.refresh(chat, messages: [reply])
        #expect(plugin.asked == ["apps index default"])
        await #expect(throws: McpApps.Failure.noPlugin) { try await apps.screen(for: Self.call("c1", start: 3, at: 1), in: chat) }
    }

    @Test func whatAScreenSaidGoesWithTheNextMessageOnce() {
        let apps = service(Plugin())
        let chat = McpApps.Chat(session: "s1", profile: "default")
        let call = Self.call("c1", start: 3, at: 1)
        apps.keepContext("At 5", from: call, in: chat)
        apps.keepContext("At 6", from: call, in: chat)
        #expect(apps.takeContext(session: "s2") == nil)
        #expect(apps.takeContext(session: "s1") == "lab_counter: At 6")
        #expect(apps.takeContext(session: "s1") == nil)
        apps.keepContext("  ", from: call, in: chat)
        #expect(apps.takeContext(session: "s1") == nil)
    }

    @Test func requestsAreBase64URL() throws {
        let words = McpApps.encoded(["uri": .string("ui://lab/counter.html?x=1&y=>>>"), "server": .string("labapps")])
        #expect(!words.contains("+") && !words.contains("/") && !words.contains("="))
        var padded = words.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        padded += String(repeating: "=", count: (4 - padded.count % 4) % 4)
        let decoded = try JSONValue.parse(try #require(Data(base64Encoded: padded)))
        #expect(decoded["uri"]?.string == "ui://lab/counter.html?x=1&y=>>>")
    }

    @Test func theHostPageCarriesTheScreenUnderItsPolicy() {
        let page = McpAppScreen.hostPage(.init(html: "<!doctype html><html><body><script>parent.postMessage({}, '*')</script></body></html>",
                                               csp: McpApp.Policy(connect: ["https://api.example.com"]), prefersBorder: nil),
                                         title: #"lab"<counter>"#, dark: true,
                                         variables: ["--color-text-primary": "#EEEEEE", "--bad;x": "y", "--font-sans": "a; } body { b"])
        #expect(page.contains(#"sandbox="allow-scripts allow-same-origin allow-forms""#))
        #expect(page.contains("connect-src https://api.example.com"))
        #expect(page.contains(#"title="labcounter>""#))
        // The screen's page goes in as one JSON string: its own script can't end the host's.
        #expect(!page.contains("<script>parent.postMessage"))
        #expect(page.contains(#"\u003cscript>parent.postMessage"#))
        #expect(page.components(separatedBy: "</script>").count == 2)
        #expect(page.contains("color-scheme: dark; --color-text-primary: #EEEEEE }"))
    }
}
