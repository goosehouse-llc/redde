import Foundation

/// MCP Apps (asked 2026-12-11, the last of the Claude-app visuals): an MCP tool with a screen of
/// its own (`_meta.ui.resourceUri`, a `ui://` page of HTML; the extension
/// "io.modelcontextprotocol/ui", spec 2026-01-26), drawn under the reply that called it, as Claude
/// draws one. Hermes hands the model only the tool's text, so Redde's plugin (1.66.0,
/// `mcp_apps.py`) lists the tools with screens, keeps each call of one with what it was given and
/// gave back, hands over the page, and passes on what a page asks its own server for.
nonisolated enum McpApp {
    /// How Hermes names an MCP tool for the agent: `mcp__<server>__<tool>`.
    static let prefix = "mcp__"
    static let mime = "text/html;profile=mcp-app"
    static let protocolVersion = "2026-01-26"

    /// A tool with a screen, as `apps index` lists it.
    struct Tool: Equatable, Sendable {
        var name: String
        var server: String
        var tool: String
        var uri: String
        /// Who may call it: "model" (the agent), "app" (a screen of its server).
        var visibility: [String]
        var title: String?
    }

    /// One call of a tool with a screen, as the plugin kept it (`apps calls`).
    struct Call: Equatable, Sendable, Identifiable {
        /// Hermes's id for the call; else made of its place, so two never share one.
        var id: String
        var name: String
        var server: String
        var tool: String
        var uri: String
        var args: JSONValue
        /// MCP's CallToolResult: content, structuredContent, _meta.
        var result: JSONValue
        var at: Date
    }

    /// A screen's page and what it asks of the host (`apps ui`).
    struct Screen: Equatable, Sendable {
        var html: String
        var csp: Policy
        var prefersBorder: Bool?
    }

    // MARK: The plugin's answers

    static func tools(_ reply: JSONValue?) -> [Tool] {
        (reply?["apps"]?.array ?? []).compactMap { app in
            guard let name = app["name"]?.string, name.hasPrefix(prefix), let server = app["server"]?.string,
                  let tool = app["tool"]?.string, let uri = app["uri"]?.string, uri.hasPrefix("ui://") else { return nil }
            let visibility = app["visibility"]?.array?.compactMap(\.string) ?? ["model", "app"]
            return Tool(name: name, server: server, tool: tool, uri: uri, visibility: visibility, title: app["title"]?.string)
        }
    }

    static func calls(_ reply: JSONValue?) -> [Call] {
        (reply?["calls"]?.array ?? []).enumerated().compactMap { index, call in
            guard let name = call["name"]?.string, let server = call["server"]?.string, let tool = call["tool"]?.string,
                  let uri = call["uri"]?.string, uri.hasPrefix("ui://") else { return nil }
            let at = call["at"]?.number.map { Date(timeIntervalSince1970: $0) } ?? .distantPast
            let id = call["id"]?.string?.nilIfEmpty ?? "\(name)#\(index)@\(Int(at.timeIntervalSince1970))"
            return Call(id: id, name: name, server: server, tool: tool, uri: uri, args: call["args"] ?? .object([:]),
                        result: call["result"] ?? .object([:]), at: at)
        }
    }

    static func screen(_ reply: JSONValue?) -> Screen? {
        guard let page = reply?["screen"], let html = page["html"]?.string, !html.isEmpty else { return nil }
        return Screen(html: html, csp: Policy(page["csp"]), prefersBorder: page["prefersBorder"]?.bool)
    }

    // MARK: The page's content policy

    /// What a screen may load and reach (`_meta.ui.csp`): only the domains it declares, each an
    /// https (or wss) origin; anything else it names is left out.
    struct Policy: Equatable, Sendable {
        var connect: [String] = []
        var resource: [String] = []
        var frame: [String] = []
        var baseURI: [String] = []

        init(connect: [String] = [], resource: [String] = [], frame: [String] = [], baseURI: [String] = []) {
            (self.connect, self.resource, self.frame, self.baseURI) = (connect, resource, frame, baseURI)
        }

        init(_ value: JSONValue?) {
            func domains(_ key: String) -> [String] {
                Array((value?[key]?.array ?? []).compactMap(\.string).filter(Policy.isOrigin).prefix(32))
            }
            self.init(connect: domains("connectDomains"), resource: domains("resourceDomains"),
                      frame: domains("frameDomains"), baseURI: domains("baseUriDomains"))
        }

        /// "https://api.example.com", "https://*.example.com", "wss://live.example.com:8443": no
        /// path, no quotes or separators that would open the policy further.
        static func isOrigin(_ text: String) -> Bool {
            text.wholeMatch(of: /(https|wss):\/\/(\*\.)?[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*(:\d{1,5})?/) != nil
        }

        /// The Content-Security-Policy: the spec's default (scripts and styles of the page's own,
        /// pictures and sound from data: only, no connections), opened only as declared.
        var header: String {
            func with(_ base: String, _ extra: [String]) -> String { ([base] + extra).joined(separator: " ") }
            return [
                "default-src 'none'",
                with("script-src 'self' 'unsafe-inline'", resource),
                with("style-src 'self' 'unsafe-inline'", resource),
                with("img-src 'self' data: blob:", resource),
                with("font-src data:", resource),
                with("media-src 'self' data: blob:", resource),
                connect.isEmpty ? "connect-src 'none'" : with("connect-src", connect),
                frame.isEmpty ? "frame-src 'none'" : with("frame-src", frame),
                baseURI.isEmpty ? "base-uri 'none'" : with("base-uri", baseURI),
                "form-action 'none'",
                "object-src 'none'",
            ].joined(separator: "; ")
        }
    }

    // MARK: Which reply a call goes with

    /// The calls under each reply: a reply's own steps of tools with screens, matched to the
    /// plugin's calls from the newest back (it keeps the last 40 of a chat), by the tool's name
    /// and, where the step has them, by its arguments.
    static func attach(_ messages: [Message], _ calls: [Call]) -> [UUID: [Call]] {
        var left = calls
        var placed: [UUID: [Call]] = [:]
        for message in messages.reversed() where message.role == .assistant {
            for step in message.tools.reversed() where step.name.hasPrefix(prefix) {
                let sameArgs = { (call: Call) in step.args == nil || step.args == ToolActivity.detail(call.args) }
                guard let at = left.lastIndex(where: { $0.name == step.name && sameArgs($0) })
                        ?? left.lastIndex(where: { $0.name == step.name }) else { continue }
                let chosen = left.remove(at: at)
                placed[message.id, default: []].insert(chosen, at: 0)
                // A newer call left over has no step here (its reply was cut, or compressed away):
                // it isn't an older reply's.
                left.removeAll { $0.name == step.name && $0.at > chosen.at }
            }
        }
        return placed
    }

    /// Whether a reply has a step of an MCP tool (and so may have a screen).
    static func mayHaveScreens(_ message: Message) -> Bool {
        message.role == .assistant && message.tools.contains { $0.name.hasPrefix(prefix) }
    }
}
