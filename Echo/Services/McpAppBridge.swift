import CoreGraphics
import Foundation

/// The host's half of the MCP Apps protocol for one screen (spec 2026-01-26): JSON-RPC 2.0 with
/// the page over postMessage. The web view only carries the messages (`McpAppScreen`); this
/// answers them, hands the page the tool's input and result once it is ready, and does what the
/// page asks through `Host`: call a tool or read a resource of its own server (through Redde's
/// plugin, which lets a page call only tools its server lets pages call), open a link, send a
/// message in the chat, grow, go full screen, tell the agent what it shows.
@MainActor final class McpAppBridge {
    struct Host {
        /// A message to the page.
        var post: @MainActor (JSONValue) -> Void
        var callTool: @MainActor (_ name: String, _ arguments: JSONValue) async throws -> JSONValue
        var readResource: @MainActor (_ uri: String) async throws -> JSONValue
        var openLink: @MainActor (URL) -> Void
        /// Sends words in the chat as the person's; false when it couldn't. Nil where nothing
        /// can be sent (a worker's run, a chat read only).
        var say: (@MainActor (String) -> Bool)?
        var resize: @MainActor (_ height: CGFloat) -> Void
        /// Asks for a display mode the page can take; answers the one it is in after.
        var displayMode: @MainActor (String) -> String
        /// What the page wants the agent told with the next message (the last one counts).
        var keepContext: @MainActor (String) -> Void
    }

    enum Code: Int {
        case notFound = -32601, invalid = -32602, failed = -32000
    }

    let call: McpApp.Call
    let tool: McpApp.Tool?
    private(set) var context: JSONValue
    private let host: Host
    /// The page said it is ready (`ui/notifications/initialized`): the tool's input and result were sent.
    private(set) var ready = false
    /// The display modes the page said it can be shown in.
    private(set) var pageModes: Set<String> = ["inline"]
    private var lastSaid: Date?
    private var asked = 0

    init(call: McpApp.Call, tool: McpApp.Tool?, context: JSONValue, host: Host) {
        self.call = call
        self.tool = tool
        self.context = context
        self.host = host
    }

    // MARK: From the page

    func receive(_ message: JSONValue) {
        guard message["jsonrpc"]?.string == "2.0", let method = message["method"]?.string else { return }
        let params = message["params"] ?? .object([:])
        guard let id = message["id"], !id.isNull else { return notified(method, params) }
        switch method {
        case "ui/initialize":
            let modes = params["appCapabilities"]?["availableDisplayModes"]?.array?.compactMap(\.string) ?? []
            pageModes = Set(modes).intersection(["inline", "fullscreen"]).union(["inline"])
            answer(id, Self.initializeResult(context: context))
        case "ping":
            answer(id, .object([:]))
        case "tools/call":
            guard let name = params["name"]?.string, !name.isEmpty else { return refuse(id, .invalid, "No tool named.") }
            let arguments = params["arguments"] ?? .object([:])
            Task { await run(id) { try await self.host.callTool(name, arguments) } }
        case "resources/read":
            guard let uri = params["uri"]?.string, !uri.isEmpty else { return refuse(id, .invalid, "No address.") }
            Task { await run(id) { try await self.host.readResource(uri) } }
        case "ui/open-link":
            guard let url = params["url"]?.string.flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                return refuse(id, .invalid, "Only web links open.")
            }
            host.openLink(url)
            answer(id, .object([:]))
        case "ui/message":
            let text = Self.text(params["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return refuse(id, .invalid, "Nothing to send.") }
            guard let say = host.say else { return refuse(id, .failed, "Messages can't be sent from here.") }
            // A page can't send a stream of them: one a second at most.
            if let lastSaid, Date.now.timeIntervalSince(lastSaid) < 1 { return refuse(id, .failed, "Too soon after the last message.") }
            lastSaid = .now
            if say(String(text.prefix(4_000))) { answer(id, .object([:])) } else { refuse(id, .failed, "The message wasn't sent.") }
        case "ui/update-model-context":
            var said = Self.text(params["content"])
            if let structured = params["structuredContent"], !structured.isNull {
                said += (said.isEmpty ? "" : "\n") + structured.displayText
            }
            host.keepContext(said)
            answer(id, .object([:]))
        case "ui/request-display-mode":
            let wanted = params["mode"]?.string ?? ""
            let mode = pageModes.contains(wanted) ? host.displayMode(wanted) : (context["displayMode"]?.string ?? "inline")
            answer(id, .object(["mode": .string(mode)]))
        default:
            refuse(id, .notFound, "Redde doesn't do \(method).")
        }
    }

    private func notified(_ method: String, _ params: JSONValue) {
        switch method {
        case "ui/notifications/initialized":
            guard !ready else { return }
            ready = true
            notify("ui/notifications/tool-input", .object(["arguments": call.args.isNull ? .object([:]) : call.args]))
            notify("ui/notifications/tool-result", call.result)
        case "ui/notifications/size-changed":
            if let height = params["height"]?.number, height.isFinite, height > 0 { host.resize(CGFloat(height)) }
        default:
            break   // notifications/message (the page's log) and anything newer: nothing to do
        }
    }

    private func run(_ id: JSONValue, _ work: () async throws -> JSONValue) async {
        do {
            answer(id, try await work())
        } catch {
            refuse(id, .failed, error.localizedDescription)
        }
    }

    // MARK: To the page

    private func answer(_ id: JSONValue, _ result: JSONValue) {
        host.post(.object(["jsonrpc": .string("2.0"), "id": id, "result": result]))
    }

    private func refuse(_ id: JSONValue, _ code: Code, _ message: String) {
        host.post(.object(["jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .number(Double(code.rawValue)), "message": .string(message)])]))
    }

    private func notify(_ method: String, _ params: JSONValue) {
        host.post(.object(["jsonrpc": .string("2.0"), "method": .string(method), "params": params]))
    }

    /// The host's context changed (light or dark, full screen or not, its size): the page is told
    /// what changed, once it is ready.
    func update(_ changes: [String: JSONValue]) {
        guard case var .object(fields) = context else { return }
        let changed = changes.filter { fields[$0.key] != $0.value }
        guard !changed.isEmpty else { return }
        fields.merge(changed) { $1 }
        context = .object(fields)
        if ready { notify("ui/notifications/host-context-changed", .object(changed)) }
    }

    /// The screen is going away: the page may save what it needs to.
    func teardown() {
        guard ready else { return }
        asked += 1
        host.post(.object(["jsonrpc": .string("2.0"), "id": .string("redde-teardown-\(asked)"), "method": .string("ui/resource-teardown"),
                           "params": .object(["reason": .string("The screen was closed.")])]))
    }

    // MARK: What the host says about itself

    static func initializeResult(context: JSONValue) -> JSONValue {
        .object([
            "protocolVersion": .string(McpApp.protocolVersion),
            "hostInfo": .object(["name": .string("Redde"), "version": .string(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")]),
            "hostCapabilities": .object(["openLinks": .object([:]), "serverTools": .object([:]), "serverResources": .object([:]),
                                         "logging": .object([:])]),
            "hostContext": context,
        ])
    }

    /// The page's surroundings: whose call it is, light or dark, Redde's colours and type as CSS
    /// variables, how it's shown and how big it may be, the person's language and time zone, and
    /// the device.
    static func context(call: McpApp.Call, tool: McpApp.Tool?, dark: Bool, variables: [String: String], width: CGFloat,
                        maxHeight: CGFloat, displayMode: String = "inline", locale: Locale = .current, timeZone: TimeZone = .current,
                        mobile: Bool) -> JSONValue {
        var toolInfo: [String: JSONValue] = ["name": .string(call.tool)]
        if let title = tool?.title { toolInfo["title"] = .string(title) }
        return .object([
            "toolInfo": .object(["id": .string(call.id), "tool": .object(toolInfo)]),
            "theme": .string(dark ? "dark" : "light"),
            "styles": .object(["variables": .object(variables.mapValues(JSONValue.string))]),
            "displayMode": .string(displayMode),
            "availableDisplayModes": .array([.string("inline"), .string("fullscreen")]),
            "containerDimensions": .object(["width": .number(Double(width.rounded())), "maxHeight": .number(Double(maxHeight.rounded()))]),
            "locale": .string(locale.identifier(.bcp47)),
            "timeZone": .string(timeZone.identifier),
            "userAgent": .string("Redde"),
            "platform": .string(mobile ? "mobile" : "desktop"),
            "deviceCapabilities": .object(["touch": .bool(mobile), "hover": .bool(!mobile)]),
            "safeAreaInsets": .object(["top": .number(0), "right": .number(0), "bottom": .number(0), "left": .number(0)]),
        ])
    }

    /// The words of MCP content: a text block, or a list of them.
    static func text(_ content: JSONValue?) -> String {
        if let text = content?["text"]?.string { return text }
        if let text = content?.string { return text }
        return (content?.array ?? []).compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: "\n")
    }
}
