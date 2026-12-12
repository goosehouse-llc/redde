import SwiftUI
import WebKit

/// What a chat gives the screens in its replies (`McpAppSlot`): which chat it is on the server,
/// its messages (to place the calls), and how a page sends words as the person's.
struct McpAppsContext: Equatable {
    let conversation: UUID
    let chat: @MainActor () -> McpApps.Chat?
    let messages: @MainActor () -> [Message]
    let say: (@MainActor (String) -> Bool)?

    static func == (a: McpAppsContext, b: McpAppsContext) -> Bool { a.conversation == b.conversation }
}

extension EnvironmentValues {
    /// Unset where replies can't have screens (Claude Code, a worker's run).
    @Entry var mcpApps: McpAppsContext? = nil
}

/// The screens of the MCP tools a reply called (MCP Apps, 2026-12-11), under it, each as its
/// server drew it. Nothing at all where it has none (no gap in the reply).
struct McpAppSlot: View {
    let message: Message
    @Environment(\.mcpApps) private var apps

    var body: some View {
        if let apps, let chat = apps.chat() {
            let calls = McpApps.shared.calls(in: chat, under: message.id)
            if !calls.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(calls) { call in McpAppCard(call: call, chat: chat, say: apps.say) }
                }
            }
        }
    }
}

/// Asks which replies of a chat have screens: when it opens, and when a turn ends (not on every
/// word of one).
struct McpAppsRefresh: ViewModifier {
    let conversation: Conversation

    func body(content: Content) -> some View {
        let key = "\(conversation.id)|\(conversation.serverSessionID ?? "")|\(conversation.messages.last?.id.uuidString ?? "")|\(conversation.isStreaming)"
        content.task(id: key) {
            guard !conversation.isStreaming, let chat = conversation.mcpAppChat else { return }
            await McpApps.shared.refresh(chat, messages: conversation.messages)
        }
    }
}

/// One call's screen: the tool's name over the page its server made, as tall as the page asks
/// (up to `maxHeight`), full screen when the page asks.
struct McpAppCard: View {
    let call: McpApp.Call
    let chat: McpApps.Chat
    let say: (@MainActor (String) -> Bool)?

    static let maxHeight: CGFloat = 560

    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var screen: McpAppScreen?
    @State private var width: CGFloat = 0

    private var title: String { McpApps.shared.tool(named: call.name, in: chat)?.title ?? Self.spaced(call.tool) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "square.on.square.dashed").foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).chatFont(.subheadline, weight: .semibold).lineLimit(1)
                    Text(call.server).chatFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if let screen, screen.phase == .shown {
                    Button { screen.show(fullScreen: true) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Full Screen", comment: "MCP app screen in a reply: shows the tool's screen full screen"))
                    .accessibilityIdentifier("mcpApp.fullScreen")
                }
            }
            Group {
                switch screen?.phase ?? .loading {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                case let .failed(words):
                    Label(words, systemImage: "exclamationmark.triangle")
                        .chatFont(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("mcpApp.failed")
                case .shown:
                    if let screen {
                        McpAppWebView(screen: screen, inline: true, fullScreen: screen.fullScreen)
                            .frame(height: screen.height)
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityIdentifier("mcpApp.screen")
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .padding(12)
        .background(theme.surfaceColor.opacity(0.6), in: .rect(cornerRadius: 16))
        .overlay {
            if screen?.prefersBorder != false {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.08))
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
        .task(id: call.id) {
            // Shown already (the reply scrolled back into view): carries on as it was.
            if let screen, screen.call.id == call.id, screen.phase == .shown || screen.phase == .loading { return }
            let made = McpAppScreen(call: call, chat: chat)
            screen = made
            await made.start(context: context(fullScreen: false), say: say, open: { openURL($0) })
        }
        .onChange(of: scheme) { screen?.contextChanged(["theme": .string(scheme == .dark ? "dark" : "light"),
                                                        "styles": .object(["variables": .object(variables.mapValues(JSONValue.string))])]) }
        .onChange(of: width) { screen?.contextChanged(["containerDimensions": dimensions(fullScreen: false)]) }
        .fullScreenCover(isPresented: Binding(get: { screen?.fullScreen ?? false }, set: { if !$0 { screen?.show(fullScreen: false) } })) {
            if let screen { McpAppFullScreen(screen: screen, title: title) }
        }
    }

    private func context(fullScreen: Bool) -> JSONValue {
        #if os(iOS)
        let mobile = true
        #else
        let mobile = false
        #endif
        return McpAppBridge.context(call: call, tool: McpApps.shared.tool(named: call.name, in: chat), dark: scheme == .dark,
                                    variables: variables, width: max(width, 280), maxHeight: Self.maxHeight,
                                    displayMode: fullScreen ? "fullscreen" : "inline", mobile: mobile)
    }

    private func dimensions(fullScreen: Bool) -> JSONValue {
        .object(["width": .number(Double(max(width, 280).rounded())), "maxHeight": .number(Double(Self.maxHeight))])
    }

    /// Redde's colours and type, as the spec's CSS variables.
    private var variables: [String: String] {
        let dark = scheme == .dark
        return ["--color-background-primary": PageChrome.css(theme.surfaceColor, dark: dark),
                "--color-background-secondary": PageChrome.css(theme.pageColor, dark: dark),
                "--color-text-primary": PageChrome.css(theme.textColor, dark: dark),
                "--color-text-secondary": PageChrome.css(theme.textColor.opacity(0.65), dark: dark),
                "--color-border-primary": PageChrome.css(Color.primary.opacity(0.15), dark: dark),
                "--color-accent": PageChrome.css(theme.accent, dark: dark),
                "--font-sans": "-apple-system, BlinkMacSystemFont, system-ui, sans-serif",
                "--font-mono": "ui-monospace, Menlo, monospace",
                "--border-radius-sm": "6px", "--border-radius-md": "10px", "--border-radius-lg": "16px"]
    }

    /// "show_counter" as "Show counter".
    static func spaced(_ name: String) -> String {
        let words = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// A screen full screen, the same page carried on (`McpAppScreen.webView` moves here and back).
private struct McpAppFullScreen: View {
    let screen: McpAppScreen
    let title: String

    var body: some View {
        NavigationStack {
            McpAppWebView(screen: screen, inline: false, fullScreen: screen.fullScreen)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "Done")) { screen.show(fullScreen: false) }
                            .accessibilityIdentifier("mcpApp.done")
                    }
                }
        }
        .macSheetSize(width: 900, height: 760)
    }
}

/// One call's screen as it lives: its web view, the bridge to its page, and how it's shown.
@MainActor @Observable final class McpAppScreen {
    enum Phase: Equatable { case loading, shown, failed(String) }

    private(set) var phase: Phase = .loading
    private(set) var height: CGFloat = 160
    private(set) var fullScreen = false
    private(set) var prefersBorder: Bool?

    let call: McpApp.Call
    let chat: McpApps.Chat
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var bridge: McpAppBridge?
    @ObservationIgnored private let relay = Relay()

    init(call: McpApp.Call, chat: McpApps.Chat) {
        self.call = call
        self.chat = chat
        let config = WKWebViewConfiguration()
        // Nothing a screen keeps outlives it, and it opens no windows.
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        #if os(iOS)
        config.dataDetectorTypes = []
        config.allowsInlineMediaPlayback = true
        #endif
        config.userContentController.add(relay, contentWorld: .page, name: "mcpApp")
        webView = WKWebView(frame: .zero, configuration: config)
        #if os(iOS)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #else
        webView.underPageBackgroundColor = .clear
        webView.setValue(false, forKey: "drawsBackground")
        #endif
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.navigationDelegate = relay
        relay.screen = self
    }

    /// Fetches the page and shows it.
    func start(context: JSONValue, say: (@MainActor (String) -> Bool)?, open: @escaping @MainActor (URL) -> Void) async {
        guard bridge == nil else { return }
        do {
            let page = try await McpApps.shared.screen(for: call, in: chat)
            prefersBorder = page.prefersBorder
            let (call, chat) = (self.call, self.chat)
            bridge = McpAppBridge(call: call, tool: McpApps.shared.tool(named: call.name, in: chat), context: context, host: .init(
                post: { [weak self] in self?.post($0) },
                callTool: { name, arguments in try await McpApps.shared.callTool(name, arguments: arguments, server: call.server, in: chat) },
                readResource: { uri in try await McpApps.shared.read(uri, server: call.server, in: chat) },
                openLink: open,
                say: say,
                resize: { [weak self] in self?.resize($0) },
                displayMode: { [weak self] mode in
                    self?.show(fullScreen: mode == "fullscreen")
                    return mode == "fullscreen" ? "fullscreen" : "inline"
                },
                keepContext: { McpApps.shared.keepContext($0, from: call, in: chat) }))
            let variables = (context["styles"]?["variables"]?.object ?? [:]).compactMapValues(\.string)
            webView.loadHTMLString(Self.hostPage(page, title: call.tool, dark: context["theme"]?.string == "dark", variables: variables), baseURL: nil)
            phase = .shown
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func show(fullScreen: Bool) {
        guard fullScreen != self.fullScreen else { return }
        self.fullScreen = fullScreen
        bridge?.update(["displayMode": .string(fullScreen ? "fullscreen" : "inline")])
    }

    func contextChanged(_ changes: [String: JSONValue]) {
        bridge?.update(changes)
    }

    private func resize(_ reported: CGFloat) {
        let fitted = min(McpAppCard.maxHeight, max(60, reported.rounded()))
        if abs(fitted - height) > 1 { height = fitted }
    }

    fileprivate func received(_ body: Any) {
        guard let text = body as? String, let message = try? JSONValue.parse(Data(text.utf8)) else { return }
        bridge?.receive(message)
    }

    private func post(_ message: JSONValue) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        webView.callAsyncJavaScript("window.__reddeToPage && window.__reddeToPage(m)", arguments: ["m": String(decoding: data, as: UTF8.self)],
                                    in: nil, in: .page, completionHandler: nil)
    }

    /// The page in a frame of its own, sandboxed (scripts, forms and its own storage, which ends
    /// with the screen: no windows, no taking the web view elsewhere, which the navigation rules
    /// stop too), under the policy its server declared. The host page around it only carries
    /// messages between the frame and the app, in a web view of its own, so the frame sharing its
    /// origin (which pages made with the MCP Apps kit expect, for their storage) reaches nothing
    /// else.
    static func hostPage(_ screen: McpApp.Screen, title: String, dark: Bool = false, variables: [String: String] = [:]) -> String {
        let policy = screen.csp.header
        // Redde's colours and type as the spec's variables on the page's root, and light or dark,
        // for a page that uses them without the MCP Apps kit applying them (its own come after).
        let root = ([("color-scheme", dark ? "dark" : "light")] + variables.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
            .filter { $0.0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } && !$0.1.contains(where: { ";{}<>".contains($0) }) }
            .map { "\($0.0): \($0.1)" }.joined(separator: "; ")
        let framed = PageChrome.framed(screen.html, prelude: #"<meta http-equiv="Content-Security-Policy" content="\#(policy)">"#
                                       + "<style>:root { \(root) }</style>")
        // As one string in the host's script, with no "<" left in it: nothing in the page can end
        // the script or start a comment that keeps it from ending.
        let source = (try? JSONEncoder().encode(JSONValue.string(framed))).map {
            String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        } ?? "\"\""
        let named = title.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "<", with: "")
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(policy)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;padding:0;height:100%;overflow:hidden;background:transparent}
        iframe{border:0;display:block;width:100%;height:100%;background:transparent}</style>
        </head><body><iframe id="page" title="\(named)" sandbox="allow-scripts allow-same-origin allow-forms"></iframe>
        <script>
        (function () {
          var frame = document.getElementById("page");
          window.addEventListener("message", function (event) {
            if (event.source !== frame.contentWindow) return;
            try { window.webkit.messageHandlers.mcpApp.postMessage(JSON.stringify(event.data)); } catch (e) {}
          });
          window.__reddeToPage = function (text) { frame.contentWindow.postMessage(JSON.parse(text), "*"); };
          frame.srcdoc = \(source);
        })();
        </script></body></html>
        """
    }

    /// Carries the page's messages to the screen, and keeps the web view on its page: no link
    /// takes it anywhere (a page opens links through `ui/open-link`).
    final class Relay: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        weak var screen: McpAppScreen?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "mcpApp" else { return }
            screen?.received(message.body)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let scheme = action.request.url?.scheme?.lowercased() ?? ""
            let inFrame = action.targetFrame.map { !$0.isMainFrame } ?? false
            // The host page and its frame (about:blank, about:srcdoc); a frame of the page's own
            // within it (its policy says which).
            decisionHandler(scheme == "about" || (inFrame && scheme == "https") ? .allow : .cancel)
        }
    }
}

/// The screen's web view, in the reply or full screen: the one web view moves to whichever is
/// showing, so the page carries on as it was.
#if os(iOS)
struct McpAppWebView: UIViewRepresentable {
    let screen: McpAppScreen
    let inline: Bool
    /// Read in the view that shows this, so a change comes here as one.
    let fullScreen: Bool

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = .clear
        adopt(into: holder)
        return holder
    }

    func updateUIView(_ holder: UIView, context: Context) { adopt(into: holder) }

    private func adopt(into holder: UIView) {
        guard fullScreen != inline, screen.webView.superview !== holder else { return }
        screen.webView.removeFromSuperview()
        screen.webView.frame = holder.bounds
        screen.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(screen.webView)
    }
}
#else
struct McpAppWebView: NSViewRepresentable {
    let screen: McpAppScreen
    let inline: Bool
    let fullScreen: Bool

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        adopt(into: holder)
        return holder
    }

    func updateNSView(_ holder: NSView, context: Context) { adopt(into: holder) }

    private func adopt(into holder: NSView) {
        guard fullScreen != inline, screen.webView.superview !== holder else { return }
        screen.webView.removeFromSuperview()
        screen.webView.frame = holder.bounds
        screen.webView.autoresizingMask = [.width, .height]
        holder.addSubview(screen.webView)
    }
}
#endif
