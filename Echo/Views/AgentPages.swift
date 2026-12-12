import SwiftUI
import WebKit

/// `::preview{file="page.html"}`: a page the agent wrote, live in its reply as the Hermes desktop
/// app shows it (its `inline-preview-directive.tsx`). Scripts run and the page is interactive,
/// but it is kept apart from the app: its own web view, nothing stored between visits, links
/// opened outside. The app's colours reach it as CSS variables (`--foreground`,
/// `--muted-foreground`, `--accent`, `--border`, `--card`) before the page's own styles, so a
/// widget reads as part of the chat and a full page keeps its own look. It is as tall as its
/// content (120 to 1200 points, scrolling past that) and as wide as its content first measures.
/// A page talks back with `window.hermes.send(prompt)` or `data-hermes-send` on anything it can
/// tap: the agent gets the prompt as a turn of its own with no bubble for it
/// (`Conversation.sendFromPage`), answers by writing the page again, and the page is read again.
struct AgentPage: View {
    /// The page, or a design's front and back as pages of their own (`DesignDoc.groups`).
    let attachments: [Attachment]
    /// The reply it is in, which the page's answers update.
    let messageID: UUID

    @Environment(\.sendFromPage) private var sendFromPage
    @Environment(Toaster.self) private var toaster: Toaster?

    init(attachment: Attachment, messageID: UUID) { self.init(attachments: [attachment], messageID: messageID) }

    init(attachments: [Attachment], messageID: UUID) {
        self.attachments = attachments
        self.messageID = messageID
    }

    private var first: Attachment? { attachments.first }

    var body: some View {
        if let first {
            // The key a page's height has always been kept under.
            DesignCard(title: first.filename, sources: attachments.map(DesignSource.init(attachment:)),
                       heightID: "\(messageID.uuidString) \(first.page ?? first.filename)", onSend: send)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(first.filename)
        }
    }

    private func send(_ prompt: String) -> Bool {
        guard let sendFromPage, let page = first?.page else { return false }
        switch sendFromPage.send(prompt, page, messageID) {
        case .sent: return true
        case .busy:
            toaster?.show(String(localized: "Wait for the reply, then try again"))
            return false
        case .unavailable:
            toaster?.show(String(localized: "This page can't reach the agent from here"))
            return false
        }
    }

    /// A fetched page as the reply keeps it: the page's path beside its bytes, to read it again from.
    static func attachment(_ fetched: Attachment, from path: String) -> Attachment {
        let mime = DesignDoc.isSVG(filename: fetched.filename, mimeType: fetched.mimeType) ? "image/svg+xml" : "text/html"
        var page = Attachment(kind: .text, filename: fetched.filename, mimeType: mime, data: fetched.data)
        page.page = path
        return page
    }
}

/// What came of a page's message (`Conversation.sendFromPage`).
nonisolated enum PageSend: Sendable { case sent, busy, unavailable }

/// What a page may send, checked as the desktop app checks it (`evaluateIntent`): a sentence,
/// not a payload, at the speed of a hand. Anything else is refused back to the page with the
/// reason, never cut short or dropped behind its back.
nonisolated enum PageIntent {
    static let maxLength = 500
    static let interval: TimeInterval = 1

    /// What `hermes.send()` resolves to inside the page.
    struct Ack: Equatable {
        var error: String?
        var maxLength: Int?
        var retryAfterMs: Int?
        static let ok = Ack()
        static let undelivered = Ack(error: "undelivered")
        var object: [String: Any] {
            guard let error else { return ["ok": true] }
            var out: [String: Any] = ["ok": false, "error": error]
            if let maxLength { out["maxLength"] = maxLength }
            if let retryAfterMs { out["retryAfterMs"] = retryAfterMs }
            return out
        }
    }

    enum Decision: Equatable {
        case accept(String)
        case reject(Ack)
    }

    static func evaluate(_ body: Any?, now: Date, lastAccepted: Date?) -> Decision {
        let prompt = (body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if prompt.isEmpty { return .reject(Ack(error: "invalid")) }
        if prompt.count > maxLength { return .reject(Ack(error: "too_long", maxLength: maxLength)) }
        if let lastAccepted, now.timeIntervalSince(lastAccepted) < interval {
            return .reject(Ack(error: "throttled", retryAfterMs: Int(((interval - now.timeIntervalSince(lastAccepted)) * 1000).rounded(.up))))
        }
        return .accept(prompt)
    }
}

/// The page around what the agent wrote: the app's look first, so the page's own styles win, and
/// the two scripts the desktop app adds, here in their own worlds.
nonisolated enum PageChrome {
    static let minHeight: CGFloat = 120
    static let maxHeight: CGFloat = 1200
    static let startHeight: CGFloat = 280
    /// Changes smaller than this are rounding, and a page sized by the screen would otherwise
    /// chase its own height.
    static let tolerance: CGFloat = 4

    static func prelude(vars: [(String, String)], dark: Bool, monospaced: Bool) -> String {
        let tokens = vars.map { "\($0.0):\($0.1)" }.joined(separator: ";")
        let font = monospaced ? "ui-monospace,Menlo,monospace" : "-apple-system,system-ui,sans-serif"
        return "<style>:root{color-scheme:\(dark ? "dark" : "light");\(tokens)}"
            + "html,body{margin:0;padding:0;background:transparent;color:var(--foreground,inherit);font-family:\(font);-webkit-text-size-adjust:100%}</style>"
    }

    /// The prelude goes after a doctype, so the page keeps the standards mode it asked for, and a
    /// page that doesn't say how wide it is drawn for the phone's width, not a desktop's.
    static func framed(_ doc: String, prelude: String) -> String {
        var head = prelude
        if doc.range(of: #"<meta[^>]+name\s*=\s*["']?viewport"#, options: [.regularExpression, .caseInsensitive]) == nil {
            head = #"<meta name="viewport" content="width=device-width, initial-scale=1">"# + head
        }
        if let doctype = doc.range(of: #"^\s*<!doctype[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            return String(doc[..<doctype.upperBound]) + head + String(doc[doctype.upperBound...])
        }
        return head + doc
    }

    /// A colour as CSS, in the appearance the page is drawn in.
    static func css(_ color: Color, dark: Bool) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if canImport(UIKit)
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        #else
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            (NSColor(color).usingColorSpace(.sRGB) ?? .black).getRed(&r, green: &g, blue: &b, alpha: &a)
        }
        #endif
        let c = [r, g, b].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return a >= 0.999 ? String(format: "#%02X%02X%02X", c[0], c[1], c[2])
            : String(format: "rgba(%d,%d,%d,%.3f)", c[0], c[1], c[2], Double(a))
    }

    /// In the page's own world, so the page can call it: `hermes.send(prompt)` answers with the
    /// app's verdict, and a tap on anything with `data-hermes-send` sends that.
    static let bridge = """
    (function(){
      function send(p) {
        if (typeof p !== 'string' || !p.trim()) return Promise.resolve({ ok: false, error: 'invalid' });
        try {
          return window.webkit.messageHandlers.hermes.postMessage(p)
            .catch(function () { return { ok: false, error: 'undelivered' }; });
        } catch (e) { return Promise.resolve({ ok: false, error: 'undelivered' }); }
      }
      window.hermes = { send: send, maxLength: \(PageIntent.maxLength) };
      addEventListener('click', function (e) {
        var el = e.target && e.target.closest ? e.target.closest('[data-hermes-send]') : null;
        if (el) send(el.getAttribute('data-hermes-send') || '');
      }, true);
    })();
    """

    /// In a world of the app's own, out of the page's reach: the content's height (the body, not
    /// the screen it fills) and its width (the span of what the body holds).
    static let measure = """
    (function(){
      var lastH = 0, lastW = 0;
      function post() {
        var b = document.body;
        if (!b) return;
        var L = Infinity, R = 0, B = 0, kids = b.children;
        for (var i = 0; i < kids.length; i++) {
          var r = kids[i].getBoundingClientRect();
          if (r.width === 0 && r.height === 0) continue;
          if (r.left < L) L = r.left;
          if (r.right > R) R = r.right;
          if (r.bottom + window.scrollY > B) B = r.bottom + window.scrollY;
        }
        var s = getComputedStyle(b);
        // Shrunk to fit (DesignDoc.script), the body still says its height at full size.
        var z = parseFloat(document.documentElement.style.zoom) || 1;
        var h = Math.ceil(Math.max(b.scrollHeight * z, B + (parseFloat(s.paddingBottom || 0) + parseFloat(s.marginBottom || 0)) * z));
        var w = R > L ? Math.ceil(R - L) : 0;
        if (Math.abs(h - lastH) > 1 || Math.abs(w - lastW) > 1) {
          lastH = h; lastW = w;
          window.webkit.messageHandlers.pageSize.postMessage({ height: h, width: w });
        }
      }
      window.__reddeMeasure = function () { lastH = 0; lastW = 0; post(); };
      if (typeof ResizeObserver === 'function') {
        var ro = new ResizeObserver(post);
        ro.observe(document.documentElement);
        if (document.body) ro.observe(document.body);
      }
      addEventListener('load', post);
      post();
    })();
    """
}

/// Sends what a page in a reply says to the agent (`Conversation.sendFromPage`): the prompt, the
/// page's path and the reply it is in. The same for as long as the conversation is.
struct PageSender: Equatable {
    let conversation: UUID
    let send: @MainActor (String, String, UUID) -> PageSend

    static func == (a: PageSender, b: PageSender) -> Bool { a.conversation == b.conversation }
}

extension EnvironmentValues {
    /// Unset where a page can't talk back.
    @Entry var sendFromPage: PageSender? = nil
}

/// The web view a page lives in.
#if os(iOS)
struct PageWebView: UIViewRepresentable {
    let html: String
    let heightKey: String
    @Binding var height: CGFloat
    @Binding var width: CGFloat?
    let onSend: (String) -> Bool
    /// The side of a design to show, when the page has a front and a back (-1: as written).
    var side = 0
    /// How many sides the page has: 2, or 0 (`DesignDoc.script`).
    var onSides: ((Int) -> Void)? = nil
    /// Where what a React component saves is kept (`ReactArtifact.storageSpace`), worked out
    /// from its source here, not taken from the page; nil: the page saves nothing.
    var storageSpace: String? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PageView {
        let view = PageView(frame: .zero, configuration: Self.configuration(context.coordinator))
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        #if DEBUG
        view.isInspectable = true
        #endif
        context.coordinator.view = view
        update(context.coordinator)
        view.show(html)
        return view
    }

    func updateUIView(_ view: PageView, context: Context) {
        update(context.coordinator)
        view.show(html)
    }

    static func dismantleUIView(_ view: PageView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }
}
#else
struct PageWebView: NSViewRepresentable {
    let html: String
    let heightKey: String
    @Binding var height: CGFloat
    @Binding var width: CGFloat?
    let onSend: (String) -> Bool
    var side = 0
    var onSides: ((Int) -> Void)? = nil
    var storageSpace: String? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PageView {
        let view = PageView(frame: .zero, configuration: Self.configuration(context.coordinator))
        view.underPageBackgroundColor = .clear
        view.setValue(false, forKey: "drawsBackground")   // the reply's own background shows through
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        #if DEBUG
        view.isInspectable = true
        #endif
        context.coordinator.view = view
        update(context.coordinator)
        view.show(html)
        return view
    }

    func updateNSView(_ view: PageView, context: Context) {
        update(context.coordinator)
        view.show(html)
    }

    static func dismantleNSView(_ view: PageView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }
}
#endif

extension PageWebView {
    private func update(_ coordinator: Coordinator) {
        coordinator.heightKey = heightKey
        coordinator.height = $height
        coordinator.width = $width
        coordinator.onSend = onSend
        coordinator.onSides = onSides
        coordinator.storageSpace = storageSpace
        coordinator.show(side: side)
    }

    /// What every page is given: nothing kept after it, no windows of its own, Redde's bridge
    /// and its measuring.
    static func configuration(_ coordinator: Coordinator) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        // Nothing a page keeps outlives it.
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        #if os(iOS)
        config.dataDetectorTypes = []
        #endif
        // The libraries in the app (`Web/artifacts`), for a React component in a reply.
        config.setURLSchemeHandler(WebBlockAssets.handler, forURLScheme: WebBlockAssets.scheme)
        let content = config.userContentController
        content.addUserScript(WKUserScript(source: PageChrome.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        content.addUserScript(WKUserScript(source: PageChrome.measure, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        content.addUserScript(WKUserScript(source: DesignDoc.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        content.addScriptMessageHandler(coordinator, contentWorld: .page, name: "hermes")
        content.addScriptMessageHandler(coordinator, contentWorld: .page, name: "reddeStorage")   // `window.storage`
        content.add(coordinator, contentWorld: .defaultClient, name: "pageSize")
        content.add(coordinator, contentWorld: .defaultClient, name: "pageSides")
        return config
    }

    /// Loads only once it has a width: a page laid out at none measures as one tall column.
    final class PageView: WKWebView {
        private var shown = ""
        private var waiting: String?
        private var lastWidth: CGFloat = 0

        func show(_ html: String) {
            guard html != shown, html != waiting else { return }
            if bounds.width > 0 { load(html) } else { waiting = html }
        }

        private func load(_ html: String) {
            shown = html
            waiting = nil
            loadHTMLString(html, baseURL: nil)
        }

        #if os(iOS)
        override func layoutSubviews() {
            super.layoutSubviews()
            resized()
        }
        #else
        override func layout() {
            super.layout()
            resized()
        }
        #endif

        private func resized() {
            guard abs(bounds.width - lastWidth) > 0.5 else { return }
            lastWidth = bounds.width
            if let waiting, bounds.width > 0 { load(waiting); return }
            // Off screen a page gets no resize callbacks of its own; fit it and measure again.
            evaluateJavaScript("window.__reddeFit ? window.__reddeFit() : window.__reddeMeasure && window.__reddeMeasure(); 1", in: nil, in: .defaultClient, completionHandler: nil)
        }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
        weak var view: PageView?
        var heightKey = ""
        var height: Binding<CGFloat>?
        var width: Binding<CGFloat?>?
        var onSend: ((String) -> Bool)?
        var onSides: ((Int) -> Void)?
        var storageSpace: String?
        private var lastAccepted: Date?
        /// The side asked for, and how many the page showing has.
        private var side = 0
        private var sides = 0

        func show(side: Int) {
            guard side != self.side else { return }
            self.side = side
            if sides > 0 { view?.evaluateJavaScript("window.__reddeSide && window.__reddeSide(\(side)); 1", in: nil, in: .defaultClient, completionHandler: nil) }
        }

        // The page's size, and its sides.
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "pageSides" {
                sides = (message.body as? NSNumber)?.intValue ?? 0
                onSides?(sides)
                if sides > 0 { message.webView?.evaluateJavaScript("window.__reddeSide(\(side)); 1", in: nil, in: .defaultClient, completionHandler: nil) }
                return
            }
            guard message.name == "pageSize", let body = message.body as? [String: Any],
                  let reported = (body["height"] as? NSNumber).map({ CGFloat(truncating: $0) }), reported > 0,
                  let view, view.bounds.width > 0 else { return }
            let h = min(PageChrome.maxHeight, max(PageChrome.minHeight, reported.rounded()))
            if let height, abs(h - height.wrappedValue) > PageChrome.tolerance {
                height.wrappedValue = h
                WebBlockHeights.store(h, for: heightKey, width: view.bounds.width)
            }
            // Its width once, from the first report, at the reply's full width: a widget of a set
            // size sits to the left like a picture, a page that fills what it's given stays wide.
            // Following it after would shrink a page made of percentages a little each time. (The
            // reply drawn at another width starts it over: `span`.)
            if let w = (body["width"] as? NSNumber).map({ CGFloat(truncating: $0) }), w > 0, let width, width.wrappedValue == nil {
                width.wrappedValue = w.rounded(.up)
            }
            #if os(iOS)
            view.scrollView.isScrollEnabled = reported > PageChrome.maxHeight || view.scrollView.contentSize.width > view.bounds.width + 1
            #endif
        }

        // What the page sends.
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            // What a React component saves (`window.storage`), kept by Redde for it.
            if message.name == "reddeStorage" {
                guard message.frameInfo.isMainFrame, let storageSpace, var call = message.body as? [String: Any] else {
                    replyHandler(["error": "Saving isn\u{2019}t available here."], nil)
                    return
                }
                call["space"] = storageSpace
                replyHandler(ArtifactStorage.shared.answer(call), nil)
                return
            }
            guard message.frameInfo.isMainFrame else { replyHandler(PageIntent.Ack.undelivered.object, nil); return }
            switch PageIntent.evaluate(message.body, now: .now, lastAccepted: lastAccepted) {
            case let .reject(ack):
                replyHandler(ack.object, nil)
            case let .accept(prompt):
                lastAccepted = .now
                replyHandler((onSend?(prompt) == true ? PageIntent.Ack.ok : .undelivered).object, nil)
            }
        }

        // Kept in place: links open outside, frames inside it load, and the page itself never
        // goes anywhere else.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            let blank = action.request.url?.absoluteString == "about:blank"
            decisionHandler(blank || action.targetFrame?.isMainFrame == false ? .allow : .cancel)
        }

        // `window.open` and `target="_blank"`: outside the app.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if action.navigationType == .linkActivated, let url = action.request.url,
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(url)
            }
            return nil
        }
    }
}
