import Foundation
import Observation

/// What Redde's plugin (1.66.0, `mcp_apps.py`) says about MCP tools with screens (`McpApp`), on
/// the server the app is on, over whichever connection it uses: which tools have one, per agent;
/// the calls of them in a chat, under the replies they're in; a screen's page; and what a page
/// asks its own server for. And what a page wants the agent told, until the next message.
@MainActor @Observable final class McpApps {
    static let shared = McpApps()

    /// A chat whose replies may have screens: its session on the server and its agent.
    struct Chat: Equatable, Sendable {
        var session: String
        /// The agent's profile: "default" for the main one.
        var profile: String
    }

    enum Failure: LocalizedError, Equatable {
        /// The plugin on the server is older than screens (before 1.66.0), or not there.
        case noPlugin
        case refused(String)

        var errorDescription: String? {
            switch self {
            case .noPlugin:
                String(localized: "Update Redde's plugin on your Hermes (Settings → Redde Plugin) to see this tool's screen.",
                       comment: "MCP app screen in a reply: the server's plugin is too old to hand it over")
            case let .refused(words): words
            }
        }
    }

    @ObservationIgnored var plugin: PushService.PluginCommand = PushService.command(over: Settings.shared)
    /// A chat to show screens in whatever chat is open (`-echo.demoMcpApp`).
    @ObservationIgnored var demo: Chat?
    /// Which server the answers are about, so another server's are never mixed in.
    @ObservationIgnored var serverKey: () -> String = { Settings.shared.connectionKey }

    /// The calls with screens under each reply, by chat.
    private(set) var placed: [String: [UUID: [McpApp.Call]]] = [:]
    /// Tools with screens, by server and agent.
    private var tools: [String: [McpApp.Tool]] = [:]
    @ObservationIgnored private var screens: [String: McpApp.Screen] = [:]
    /// What a chat's pages last asked to tell the agent (`ui/update-model-context`), by chat.
    @ObservationIgnored private var contexts: [String: [String: String]] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    /// The steps of MCP tools each chat had when its calls were last asked for.
    @ObservationIgnored private var askedFor: [String: Int] = [:]
    /// When each agent's tools with screens were last asked for.
    @ObservationIgnored private var indexed: [String: Date] = [:]

    func calls(in chat: Chat, under message: UUID) -> [McpApp.Call] {
        placed[key(chat.session)]?[message] ?? []
    }

    func tool(named name: String, in chat: Chat) -> McpApp.Tool? {
        tools[key(chat.profile)]?.first { $0.name == name }
    }

    /// The chat's calls with screens, placed under their replies: asked for when the chat has a
    /// step of an MCP tool that wasn't there the last time, and only of tools that have screens.
    /// A server that can't say (an older plugin) is asked again only with new steps.
    func refresh(_ chat: Chat, messages: [Message]) async {
        let names = messages.flatMap { $0.role == .assistant ? $0.tools.map(\.name).filter { $0.hasPrefix(McpApp.prefix) } : [] }
        let chatKey = key(chat.session)
        guard !names.isEmpty, askedFor[chatKey] != names.count, !asking.contains(chatKey) else { return }
        asking.insert(chatKey)
        defer { asking.remove(chatKey) }
        let toolsKey = key(chat.profile)
        if (indexed[toolsKey].map { Date.now.timeIntervalSince($0) > 300 } ?? true) {
            indexed[toolsKey] = .now
            tools[toolsKey] = (try? await ask("index \(chat.profile)")).map(McpApp.tools) ?? []
        }
        askedFor[chatKey] = names.count
        let withScreens = Set((tools[toolsKey] ?? []).map(\.name))
        guard names.contains(where: withScreens.contains), let kept = try? await ask("calls \(chat.profile) \(chat.session)") else { return }
        placed[chatKey] = McpApp.attach(messages, McpApp.calls(kept))
    }

    /// A screen's page, kept for as long as the app runs.
    func screen(for call: McpApp.Call, in chat: Chat) async throws -> McpApp.Screen {
        let screenKey = key("\(chat.profile)|\(call.server)|\(call.uri)")
        if let kept = screens[screenKey] { return kept }
        let reply = try await ask("ui \(chat.profile) " + Self.encoded(["server": .string(call.server), "uri": .string(call.uri)]))
        guard let screen = McpApp.screen(reply) else { throw Failure.refused(String(localized: "The tool's screen is empty.", comment: "MCP app screen in a reply: its server sent no page")) }
        screens[screenKey] = screen
        return screen
    }

    /// A page calling a tool of its own server.
    func callTool(_ name: String, arguments: JSONValue, server: String, in chat: Chat) async throws -> JSONValue {
        let reply = try await ask("call \(chat.profile) " + Self.encoded(["server": .string(server), "tool": .string(name), "arguments": arguments]))
        return reply["result"] ?? .object([:])
    }

    /// A page reading one of its server's resources.
    func read(_ uri: String, server: String, in chat: Chat) async throws -> JSONValue {
        let reply = try await ask("read \(chat.profile) " + Self.encoded(["server": .string(server), "uri": .string(uri)]))
        return reply["result"] ?? .object([:])
    }

    // MARK: Telling the agent

    func keepContext(_ text: String, from call: McpApp.Call, in chat: Chat) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = (tool(named: call.name, in: chat)?.title ?? call.tool)
        contexts[key(chat.session), default: [:]][named] = said.isEmpty ? nil : said
    }

    /// What the chat's pages want the agent told, once: for the message about to go.
    func takeContext(session: String?) -> String? {
        guard let session, let kept = contexts.removeValue(forKey: key(session)), !kept.isEmpty else { return nil }
        return kept.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
    }

    // MARK: The plugin

    private func key(_ text: String) -> String { serverKey() + "|" + text }

    private func ask(_ arguments: String) async throws -> JSONValue {
        let output: String
        do {
            output = try await plugin("apps " + arguments)
        } catch PushError.noPlugin {
            throw Failure.noPlugin
        }
        guard let reply = PluginReply.json(output, "apps") else { throw Failure.noPlugin }
        if let refused = reply["error"]?.string { throw Failure.refused(refused) }
        return reply
    }

    nonisolated static func encoded(_ fields: [String: JSONValue]) -> String {
        guard let data = try? JSONEncoder().encode(JSONValue.object(fields)) else { return "" }
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension Conversation {
    /// This chat on a Hermes, for the screens in its replies: nil before its first message, and
    /// on any other kind of server.
    var mcpAppChat: McpApps.Chat? {
        if let demo = McpApps.shared.demo { return demo }
        guard connection == .hermesServe || connection == .hermesSessions, let session = serverSessionID else { return nil }
        return .init(session: session, profile: routeProfile ?? settings.hermesProfile.nilIfEmpty ?? "default")
    }
}

#if DEBUG
/// The lab's counter (`scripts/hermes-lab/mcp_apps_stub.py`) as a plugin would hand it over, for
/// `-echo.demoMcpApp` (McpAppUITests).
@MainActor final class McpAppDemo {
    static let session = "demo-mcp"
    private var count = 3

    func answer(_ words: String) -> String {
        let parts = words.split(separator: " ").map(String.init)
        func reply(_ value: JSONValue) -> String {
            let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
            return "redde-push apps " + String(decoding: data, as: UTF8.self)
        }
        let uri = JSONValue.string("ui://lab/counter.html")
        switch parts.dropFirst().first {
        case "index":
            return reply(.object(["apps": .array([
                .object(["name": .string("mcp__labapps__lab_counter"), "server": .string("labapps"), "tool": .string("lab_counter"),
                         "title": .string("Lab counter"), "uri": uri]),
                .object(["name": .string("mcp__labapps__lab_counter_add"), "server": .string("labapps"), "tool": .string("lab_counter_add"),
                         "uri": uri, "visibility": .array([.string("app")])]),
            ])]))
        case "calls":
            return reply(.object(["calls": .array([.object([
                "id": .string("demo-call"), "name": .string("mcp__labapps__lab_counter"), "server": .string("labapps"),
                "tool": .string("lab_counter"), "uri": uri, "args": .object(["start": .number(3)]),
                "result": Self.result(3), "at": .number(Date.now.timeIntervalSince1970),
            ])])]))
        case "ui":
            return reply(.object(["screen": .object(["html": .string(Self.page), "prefersBorder": .bool(true)])]))
        case "call":
            let asked = parts.count > 3 ? Self.decoded(parts[3]) : nil
            guard asked?["tool"]?.string == "lab_counter_add" else {
                return reply(.object(["error": .string("\(asked?["tool"]?.string ?? "That tool") can't be called from a screen.")]))
            }
            count = (asked?["arguments"]?["count"]?.int ?? count) + (asked?["arguments"]?["by"]?.int ?? 1)
            return reply(.object(["result": Self.result(count)]))
        default:
            return reply(.object(["error": .string("No apps command.")]))
        }
    }

    static func result(_ count: Int) -> JSONValue {
        .object(["content": .array([.object(["type": .string("text"), "text": .string("The counter is at \(count).")])]),
                 "structuredContent": .object(["count": .number(Double(count))])])
    }

    static func decoded(_ words: String) -> JSONValue? {
        var text = words.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: text).flatMap { try? JSONValue.parse($0) }
    }

    static let page = """
    <!doctype html>
    <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
      body { font: 16px -apple-system, system-ui, sans-serif; margin: 0; padding: 16px;
             color: var(--color-text-primary, #111); background: var(--color-background-primary, #fff); }
      #count { font-size: 34px; font-weight: 700; margin: 6px 0 12px; }
      button { font: inherit; padding: 8px 14px; border-radius: 10px; border: 1px solid #8884; background: #8881; color: inherit; }
    </style></head>
    <body>
      <div id="count" role="status">Count: …</div>
      <button id="add">Add one</button> <button id="tell">Tell the agent</button> <button id="big">Full screen</button>
      <p id="said"></p>
    <script>
      let next = 1, count = 0;
      const waiting = {};
      function ask(method, params) {
        const id = next++;
        window.parent.postMessage({ jsonrpc: "2.0", id, method, params }, "*");
        return new Promise(done => { waiting[id] = done; });
      }
      function tell(method, params) { window.parent.postMessage({ jsonrpc: "2.0", method, params }, "*"); }
      function size() { tell("ui/notifications/size-changed", { width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight }); }
      function show(n) { count = n; document.getElementById("count").textContent = "Count: " + n; size(); }
      window.addEventListener("message", event => {
        const m = event.data;
        if (!m || m.jsonrpc !== "2.0") return;
        if (m.id !== undefined && waiting[m.id] && !m.method) { waiting[m.id](m); delete waiting[m.id]; return; }
        if (m.method === "ui/notifications/tool-input") show((m.params.arguments || {}).start || 0);
        if (m.method === "ui/notifications/tool-result" && m.params.structuredContent) show(m.params.structuredContent.count);
        if (m.method === "ui/resource-teardown" || m.method === "ping") window.parent.postMessage({ jsonrpc: "2.0", id: m.id, result: {} }, "*");
      });
      document.getElementById("add").onclick = async () => {
        const reply = await ask("tools/call", { name: "lab_counter_add", arguments: { count, by: 1 } });
        const s = reply.result && reply.result.structuredContent;
        if (s) show(s.count); else document.getElementById("said").textContent = JSON.stringify(reply.error || reply.result);
      };
      document.getElementById("tell").onclick = async () => {
        const reply = await ask("ui/message", { role: "user", content: { type: "text", text: "The lab counter is at " + count + "." } });
        document.getElementById("said").textContent = reply.error ? "Not sent" : "Sent";
        size();
      };
      document.getElementById("big").onclick = () => ask("ui/request-display-mode", { mode: "fullscreen" });
      ask("ui/initialize", { protocolVersion: "2026-01-26", appCapabilities: { availableDisplayModes: ["inline", "fullscreen"] } })
        .then(() => { tell("ui/notifications/initialized", {}); size(); });
    </script>
    </body></html>
    """
}
#endif
