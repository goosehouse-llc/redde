import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// One page a design is drawn from: a page file the agent wrote, or a code block in its reply.
/// Read only when it is drawn (a file's bytes are on disk).
struct DesignSource: Equatable {
    /// Changes when what it draws does.
    let id: String
    let filename: String
    let load: () -> String
    /// A React component's: where what it saves is kept (`ReactArtifact.storageSpace`).
    var storageSpace: String? = nil

    static func == (a: DesignSource, b: DesignSource) -> Bool { a.id == b.id }

    init(attachment: Attachment) {
        id = attachment.id.uuidString
        filename = attachment.filename
        load = { DesignDoc.page(file: attachment.data, filename: attachment.filename, mimeType: attachment.mimeType) }
    }

    init(language: String?, code: String) {
        id = WebBlockHeights.key(kind: "design", source: code)
        filename = "design." + (["svg", "xml"].contains(language?.lowercased() ?? "") ? "svg" : "html")
        load = { DesignDoc.page(language: language, code: code) }
        if ReactArtifact.languages.contains(language?.lowercased() ?? "") { storageSpace = ReactArtifact.storageSpace(code) }
    }
}

/// A design in a reply: its name, a Flip button when it has a front and a back, and a menu to
/// see it full screen, save it to Photos or as a PDF, or print it; the page itself under that.
/// A page file the agent wrote (`AgentPage`) and a code block (`DesignBlock`) are both shown so.
struct DesignCard<Extra: View>: View {
    let title: String
    let sources: [DesignSource]
    /// Where its drawn height is remembered.
    let heightID: String
    /// A code block's: nothing outside it loads (`DesignDoc.sealed`).
    var sealed = false
    /// In a box of its own, as code and diagrams are; a page file sits in the reply as it is.
    var boxed = false
    /// What Copy Source copies, for a code block.
    var code: String? = nil
    var onSend: (String) -> Bool = { _ in false }
    @ViewBuilder var extra: () -> Extra

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Toaster.self) private var toaster: Toaster?
    @State private var side = 0
    /// Sides found inside one page (`DesignDoc.script`).
    @State private var pageSides = 0
    @State private var turn = 0.0
    @State private var busy = false
    @State private var pdf: DesignPDF?
    @State private var savingPDF = false
    @State private var opened: OpenedFile?

    private var sides: Int { sources.count > 1 ? sources.count : pageSides }
    /// What a saved picture or PDF is called.
    private var name: String {
        let stem = ((sources.first?.filename ?? "") as NSString).deletingPathExtension
        let words = stem.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { !["front", "back"].contains($0.lowercased()) }
        return words.isEmpty || stem == "design" ? String(localized: "Design", comment: "A design the agent drew (a page or an SVG): its name when saved, and the button that shows it again after its source") : words.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: boxed ? 0 : 4) {
            bar
            DesignPageView(sources: sources, heightID: heightID, sealed: sealed, onSend: onSend, side: side) { pageSides = $0 }
                .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                .padding(.horizontal, boxed ? 6 : 0).padding(.bottom, boxed ? 6 : 0)
        }
        .background {
            if boxed { RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)) }
        }
        .fileExporter(isPresented: $savingPDF, document: pdf, contentType: .pdf, defaultFilename: name) { _ in pdf = nil }
        .sheet(item: $opened) { FileViewer(file: $0) }
    }

    private var bar: some View {
        HStack(spacing: 12) {
            Text(title).chatFont(.caption2, weight: .medium).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if sides > 1 {
                // The side shown, then what turns it over: one button, all of it a target (a
                // plain button takes touches only on its words and icon, and a tap between them
                // did nothing).
                Button(action: flip) {
                    HStack(spacing: 6) {
                        Text(sideName)
                        Image(systemName: "arrow.left.arrow.right")
                        Text("Flip", comment: "A design with a front and a back (a ticket, a card): the button that turns it over")
                    }
                    .chatFont(.caption2)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "Flip", comment: "A design with a front and a back (a ticket, a card): the button that turns it over"))
                .accessibilityAddTraits(.isButton)
                .accessibilityValue(sideName)
                .accessibilityHint(String(localized: "Shows the other side", comment: "A design's Flip button, read aloud"))
            }
            extra()
            Menu {
                Button(String(localized: "Open Full Screen", comment: "A design's menu: opens it full screen, where it can be zoomed"), systemImage: "arrow.up.left.and.arrow.down.right") {
                    drawn { data in opened = DesignExport.file(data, named: name).map { OpenedFile(url: $0) } }
                }
                Button {
                    drawn { data in
                        let pictures = DesignExport.pictures(fromPDF: data)
                        toaster?.show(await SavedPictures.save(pictures: pictures))
                    }
                } label: {
                    Label { Text("Save to Photos", comment: "A picture's menu: saves it to the Photos library") } icon: { Image(systemName: "photo.badge.arrow.down") }
                }
                Button(String(localized: "Save as PDF…", comment: "A design's menu: saves it as a PDF, in Files"), systemImage: "doc.richtext") {
                    drawn { data in pdf = DesignPDF(data: data); savingPDF = true }
                }
                Button(String(localized: "Print…", comment: "A design's menu: prints it"), systemImage: "printer") {
                    drawn { data in DesignExport.print(data, named: name) }
                }
                if let code {
                    Divider()
                    Button("Copy source", systemImage: "doc.on.doc") { UIPasteboard.general.string = code }
                }
            } label: {
                Group {
                    if busy { ProgressView().controlSize(.mini) } else { Image(systemName: "ellipsis.circle").chatFont(.caption) }
                }
                .padding(4)
                .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(String(localized: "Save or Print", comment: "A design's menu, read aloud: full screen, Save to Photos, Save as PDF, Print"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.horizontal, boxed ? 10 : 2).padding(.vertical, boxed ? 2 : 0)
    }

    private var sideName: String {
        side == 0 ? String(localized: "Front", comment: "A design's side: its front (a ticket's, a card's)")
            : String(localized: "Back", comment: "A design's side: its back (a ticket's, a card's)")
    }

    /// Turned over like a card: a quarter turn away, the other side, a quarter turn back.
    private func flip() {
        let next = (side + 1) % max(sides, 1)
        guard !reduceMotion else { side = next; return }
        withAnimation(.easeIn(duration: 0.14)) { turn = 90 } completion: {
            side = next
            turn = -90
            withAnimation(.easeOut(duration: 0.18)) { turn = 0 }
        }
    }

    /// The design drawn as a PDF, a page a side, in light colours (paper is white), then `then`.
    private func drawn(_ then: @escaping @MainActor (Data) async -> Void) {
        guard !busy else { return }
        busy = true
        let pages = sources.map { DesignPageView.html($0.load(), theme: theme, dark: false, sealed: sealed) }
        Task {
            defer { busy = false }
            do {
                await then(try await DesignExport.pdf(pages))
            } catch {
                toaster?.show(String(localized: "That design couldn't be drawn.", comment: "A design's menu: making its picture or PDF failed"))
            }
        }
    }
}

extension DesignCard where Extra == EmptyView {
    init(title: String, sources: [DesignSource], heightID: String, sealed: Bool = false, boxed: Bool = false,
         code: String? = nil, onSend: @escaping (String) -> Bool = { _ in false }) {
        self.init(title: title, sources: sources, heightID: heightID, sealed: sealed, boxed: boxed, code: code, onSend: onSend) { EmptyView() }
    }
}

/// A ```svg block, or a ```html one: drawn, with Source to read its code. A whole page or a
/// picture opens drawn; a piece of a page opens as code, with Design to draw it.
struct DesignBlock: View {
    let language: String?
    let code: String
    @State private var showSource: Bool

    init(language: String?, code: String, drawn: Bool) {
        self.language = language
        self.code = code
        _showSource = State(initialValue: !drawn)
    }

    var body: some View {
        if showSource {
            CodeBlock(language: language, code: code, accessory: AnyView(
                Button(String(localized: "Design", comment: "A design the agent drew (a page or an SVG): its name when saved, and the button that shows it again after its source")) { showSource = false }
                    .chatFont(.caption2).buttonStyle(.plain).foregroundStyle(.secondary)))
        } else {
            DesignCard(title: ReactArtifact.languages.contains(language?.lowercased() ?? "") ? "REACT" : (language ?? "html").uppercased(),
                       sources: [DesignSource(language: language, code: code)],
                       heightID: WebBlockHeights.key(kind: "design", source: code), sealed: true, boxed: true, code: code) {
                Button(String(localized: "Source", comment: "Button: shows a diagram's text")) { showSource = true }
                    .chatFont(.caption2)
            }
        }
    }
}

/// A page in the chat, live: as tall as its content (`PageChrome`), booted once on screen, in
/// the app's colours, one side at a time when it has two.
struct DesignPageView: View {
    let sources: [DesignSource]
    let heightID: String
    var sealed = false
    var onSend: (String) -> Bool = { _ in false }
    /// Which side: the page of that side when the sides are pages of their own, else the side
    /// inside the one page.
    var side = 0
    var onSides: ((Int) -> Void)? = nil

    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.lazyWebBlocks) private var lazy
    @State private var height: CGFloat
    @State private var width: CGFloat?
    /// The reply's width, last seen.
    @State private var span: CGFloat?
    @State private var html = ""
    @State private var drawnScheme: ColorScheme?
    /// Booted once on screen (or at once without a remembered height), as diagrams are.
    @State private var nearViewport: Bool

    init(sources: [DesignSource], heightID: String, sealed: Bool = false, onSend: @escaping (String) -> Bool = { _ in false },
         side: Int = 0, onSides: ((Int) -> Void)? = nil) {
        self.sources = sources
        self.heightID = heightID
        self.sealed = sealed
        self.onSend = onSend
        self.side = side
        self.onSides = onSides
        let remembered = WebBlockHeights.height(for: Self.heightKey(heightID, side: 0))
        _height = State(initialValue: remembered ?? PageChrome.startHeight)
        _nearViewport = State(initialValue: remembered == nil)
    }

    /// The first side keeps the key a page has always had, so its height is still known.
    static func heightKey(_ id: String, side: Int) -> String {
        WebBlockHeights.key(kind: "page", source: side == 0 ? id : "\(id) side \(side)")
    }

    private var heightKey: String { Self.heightKey(heightID, side: side) }
    private var ownPages: Bool { sources.count > 1 }
    private var shown: DesignSource? { sources.isEmpty ? nil : sources[ownPages ? min(max(side, 0), sources.count - 1) : 0] }

    /// The page is made again only when one of these changes (a new file, the appearance).
    private struct Key: Equatable {
        let page: DesignSource?
        let dark: Bool
        let theme: ResolvedTheme
    }

    private var key: Key { Key(page: shown, dark: (drawnScheme ?? colorScheme) == .dark, theme: theme) }


    var body: some View {
        Group {
            if !lazy || nearViewport, !html.isEmpty {
                PageWebView(html: html, heightKey: heightKey, height: $height, width: $width, onSend: onSend,
                            side: ownPages ? -1 : side, onSides: onSides, storageSpace: shown?.storageSpace)
            } else {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04))
            }
        }
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .frame(height: height)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The reply drawn wider or narrower (an iPhone Duo opened or closed): the page is measured
        // again at the new width, from the height it had there before if it has been.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { span in
            defer { self.span = span }
            guard let before = self.span, abs(span - before) > 1 else { return }
            width = nil
            if let remembered = WebBlockHeights.height(for: heightKey, width: span) { height = remembered }
        }
        .animation(.easeOut(duration: 0.2), value: height)
        .modifier(StableColorScheme(drawn: $drawnScheme))
        .onChange(of: key, initial: true) {
            guard let shown else { return }
            html = Self.html(shown.load(), theme: theme, dark: (drawnScheme ?? colorScheme) == .dark, sealed: sealed)
        }
        // Written again by the agent, or the other side's own page: measured again, as a new page.
        .onChange(of: shown?.id) { width = nil }
        .onScrollVisibilityChange(threshold: 0.01) { if $0 { nearViewport = true } }
    }

    /// The page as drawn: the app's colours as CSS variables before the page's own styles.
    static func html(_ doc: String, theme: ResolvedTheme, dark: Bool, sealed: Bool) -> String {
        let vars: [(String, String)] = [
            ("--foreground", PageChrome.css(theme.textColor, dark: dark)),
            ("--muted-foreground", PageChrome.css(.secondary, dark: dark)),
            ("--accent", PageChrome.css(theme.accent, dark: dark)),
            ("--border", PageChrome.css(Color(.separator), dark: dark)),
            ("--card", PageChrome.css(theme.surfaceColor, dark: dark)),
        ]
        let prelude = (sealed ? DesignDoc.sealed : "") + PageChrome.prelude(vars: vars, dark: dark, monospaced: theme.palette.monoFontName != nil)
        return PageChrome.framed(doc, prelude: prelude)
    }
}

/// A design's PDF, for Save as PDF.
struct DesignPDF: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// A design drawn off screen, as a PDF a side to a page (the side cut out on its own, as wide as
/// the design is), and from that a picture of each side, or paper.
enum DesignExport {
    struct Failure: Error {}

    static func pdf(_ pages: [String]) async throws -> Data {
        let out = PDFDocument()
        for html in pages {
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: configuration())
            let loader = Loader()
            view.navigationDelegate = loader
            try await loader.load(html, in: view)
            _ = try? await view.callAsyncJavaScript("if (document.fonts) { await document.fonts.ready; } return 1", contentWorld: .defaultClient)
            // A React component draws after its libraries load (`artifact.js`), in the page's own
            // world; a page's chart (Chart.js, D3, Mermaid) once it has grown in.
            _ = try? await view.callAsyncJavaScript("""
                if (window.__reddeReady) { await Promise.race([window.__reddeReady, new Promise(function (r) { setTimeout(r, 4000); })]); }
                else if (window.Chart || window.d3 || window.mermaid) { await new Promise(function (r) { setTimeout(r, 1200); }); }
                return 1
                """, contentWorld: .page)
            // As wide as the design is drawn, up to a poster's.
            let natural = try? await number(view, "document.documentElement.style.zoom = ''; document.documentElement.scrollWidth")
            if let natural, natural > 400 {
                view.frame.size.width = min(natural, 2400)
                try? await Task.sleep(for: .milliseconds(120))
            }
            let count = Int((try? await number(view, "__reddeSides()")) ?? 0)
            for side in count > 1 ? Array(0..<count) : [-1] {
                let json = try? await view.evaluateJavaScript("__reddeSide(\(side)); document.documentElement.style.zoom = ''; JSON.stringify(__reddeBounds())",
                                                               in: nil, contentWorld: .defaultClient) as? String
                var rect = bounds(json) ?? CGRect(x: 0, y: 0, width: view.frame.width, height: 0)
                if rect.height <= 0 {
                    rect.size.height = (try? await number(view, "document.body ? document.body.scrollHeight : 0")) ?? 0
                }
                guard rect.width > 0, rect.height > 0 else { continue }
                if rect.maxY > view.frame.height {
                    view.frame.size.height = min(rect.maxY, 20_000)
                    try? await Task.sleep(for: .milliseconds(80))
                }
                let config = WKPDFConfiguration()
                config.rect = rect
                guard let made = PDFDocument(data: try await view.pdf(configuration: config)) else { continue }
                for i in 0..<made.pageCount {
                    if let page = made.page(at: i) { out.insert(page, at: out.pageCount) }
                }
            }
        }
        guard out.pageCount > 0, let data = out.dataRepresentation() else { throw Failure() }
        return data
    }

    /// A PNG of each page, on white, at up to 4x (the longest side no more than `longest`).
    nonisolated static func pictures(fromPDF data: Data, longest: CGFloat = 3200) -> [Data] {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              let space = CGColorSpace(name: CGColorSpace.sRGB), document.numberOfPages > 0 else { return [] }
        var out: [Data] = []
        for n in 1...document.numberOfPages {
            guard let page = document.page(at: n) else { continue }
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { continue }
            let scale = max(1, min(4, longest / max(box.width, box.height)))
            let width = Int((box.width * scale).rounded()), height = Int((box.height * scale).rounded())
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
            guard let image = context.makeImage() else { continue }
            let png = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, image, nil)
            if CGImageDestinationFinalize(destination) { out.append(png as Data) }
        }
        return out
    }

    /// The PDF as a file of its own, to open full screen.
    static func file(_ data: Data, named name: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "designs/\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = folder.appending(path: (safe.isEmpty ? "Design" : safe) + ".pdf")
        return (try? data.write(to: url)) == nil ? nil : url
    }

    static func print(_ data: Data, named name: String) {
        #if os(iOS)
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = name
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true)
        #else
        guard let document = PDFDocument(data: data),
              let operation = document.printOperation(for: .shared, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        operation.jobTitle = name
        if let window = NSApp.keyWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
        #endif
    }

    /// The drawing page's: nothing kept after it, and the design script, to find the sides and cut them out.
    private static func configuration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.setURLSchemeHandler(WebBlockAssets.handler, forURLScheme: WebBlockAssets.scheme)   // a React design's libraries
        config.userContentController.addUserScript(WKUserScript(source: frames, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        config.userContentController.addUserScript(WKUserScript(source: DesignDoc.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        return config
    }

    /// Off screen a page gets no animation frames, and Chart.js draws only in one: its chart was
    /// saved blank, D3's transitions and Recharts' bars never grew. Timers stand in for them.
    static let frames = """
        window.requestAnimationFrame = function (f) { return setTimeout(function () { f(performance.now()); }, 16); };
        window.cancelAnimationFrame = function (id) { clearTimeout(id); };
        """

    private static func number(_ view: WKWebView, _ script: String) async throws -> CGFloat? {
        (try await view.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient) as? NSNumber).map { CGFloat(truncating: $0) }
    }

    nonisolated static func bounds(_ json: String?) -> CGRect? {
        guard let data = json?.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Double],
              let x = o["x"], let y = o["y"], let w = o["width"], let h = o["height"], w > 0, h > 0 else { return nil }
        return CGRect(x: max(0, x), y: max(0, y), width: w, height: h).integral
    }

    /// Waits for a page to load, up to 15 seconds.
    private final class Loader: NSObject, WKNavigationDelegate {
        private var waiting: CheckedContinuation<Void, Error>?

        func load(_ html: String, in view: WKWebView) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                waiting = continuation
                view.loadHTMLString(html, baseURL: nil)
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    self?.finish(Failure())
                }
            }
        }

        private func finish(_ error: Error?) {
            guard let waiting else { return }
            self.waiting = nil
            if let error { waiting.resume(throwing: error) } else { waiting.resume() }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error) }

        // Nothing navigates away: a link in a design isn't followed while it is drawn.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let blank = action.request.url?.absoluteString == "about:blank"
            decisionHandler(blank || action.targetFrame?.isMainFrame == false || action.navigationType == .other ? .allow : .cancel)
        }
    }
}
