#if os(macOS)
import AppKit
import SwiftUI

/// A finished reply's text on the Mac, selectable across its paragraphs: each run of headings,
/// paragraphs and lists is one text view, so a drag goes from the first word to the last as it
/// does in Mail or Safari (2026-12-12: a selection stopped at the end of a paragraph, each one a
/// `Text` of its own, and SwiftUI selects inside one `Text` only). Code, tables, diagrams, maths
/// and pictures are drawn by `MarkdownBlockView` and select within themselves; a quote's text
/// selects inside its bar. The iPhone's long-press copy (`SelectableReply`) is the same idea.
struct MacReplyText: View {
    let text: String
    var linkPaths = false
    /// Parsed as the view is made: no empty first frame for the transcript to jump over.
    @State private var blocks: [MarkdownBlock]

    init(text: String, linkPaths: Bool = false) {
        self.text = text
        self.linkPaths = linkPaths
        _blocks = State(initialValue: MarkdownView.blocks(text, linkPaths: linkPaths))
    }

    var body: some View {
        MacSelectableBlocks(blocks: blocks, secondary: false)
            // Code blocks and table cells are SwiftUI text, selectable as before.
            .textSelection(.enabled)
            .onChange(of: text) { blocks = MarkdownView.blocks(text, linkPaths: linkPaths) }
    }
}

private struct MacSelectableBlocks: View {
    let blocks: [MarkdownBlock]
    /// A quote's: in the secondary colour, as `MarkdownBlockView` draws it.
    let secondary: Bool
    @Environment(\.theme) private var theme

    private enum Segment {
        case text([MarkdownBlock])
        case quote([MarkdownBlock])
        case other(MarkdownBlock)
    }

    /// Runs of text blocks together; everything else on its own.
    private var segments: [Segment] {
        var out: [Segment] = []
        var run: [MarkdownBlock] = []
        func flush() { if !run.isEmpty { out.append(.text(run)); run = [] } }
        for block in blocks {
            switch block {
            case .heading, .paragraph, .list: run.append(block)
            case let .quote(inner): flush(); out.append(.quote(inner))
            default: flush(); out.append(.other(block))
            }
        }
        flush()
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: secondary ? 6 : 8) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case let .text(run):
                    MacTextRun(blocks: run, secondary: secondary)
                        // `MarkdownBlockView` pads every heading's top, the first one's too.
                        .padding(.top, Self.headingPad(run.first))
                case let .quote(inner):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(theme.quoteBarColor).frame(width: 3)
                        MacSelectableBlocks(blocks: inner, secondary: true)
                    }
                    .foregroundStyle(.secondary)
                case let .other(block):
                    MarkdownBlockView(block: block).equatable()
                }
            }
        }
    }

    static func headingPad(_ block: MarkdownBlock?) -> CGFloat {
        guard case let .heading(level, _) = block else { return 0 }
        return level <= 2 ? 4 : 2
    }
}

/// One run of a reply's text in a text view: selects with a drag, a double-click (a word) and a
/// triple-click (a paragraph); ⌘C and ⌘A as any text; links open as the reply's always have.
private struct MacTextRun: NSViewRepresentable {
    let blocks: [MarkdownBlock]
    let secondary: Bool
    @Environment(\.theme) private var theme
    @Environment(\.fontResolutionContext) private var fonts
    @Environment(\.openURL) private var openURL
    @Environment(\.asksAboutSelection) private var asksAbout

    /// Everything the text is made from: only a change in one of these sets it again, which
    /// would clear a selection.
    struct Source: Equatable {
        let blocks: [MarkdownBlock]
        let secondary: Bool
        let style: MacReplyStyle.Key
    }

    func makeNSView(context: Context) -> ReplyRunTextView {
        // TextKit 1, built by hand: `init(usingTextLayoutManager:)` on a subclass can skip its own
        // stored properties (it did on the iPhone), and the measuring below is TextKit 1 too.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let view = ReplyRunTextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.isAutomaticLinkDetectionEnabled = false
        view.allowsUndo = false
        view.usesFindBar = false
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: ReplyRunTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.openURL = openURL
        view.asksAbout = asksAbout
        let style = MacReplyStyle(theme: theme, fonts: fonts)
        let source = Source(blocks: blocks, secondary: secondary, style: style.key)
        guard coordinator.source != source else { return }
        coordinator.source = source
        let text = MacReplyStyle.attributed(blocks, style: style, secondary: secondary)
        coordinator.measure = Measure(text)
        view.linkTextAttributes = [.foregroundColor: style.link, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                   .cursor: NSCursor.pointingHand]
        view.textStorage?.setAttributedString(text)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ReplyRunTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 100_000
        guard width > 0, width.isFinite, let measure = context.coordinator.measure else { return nil }
        return measure.size(width: width)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        fileprivate var source: Source?
        fileprivate var measure: Measure?
        var openURL: OpenURLAction?

        /// Links open through the transcript's `openURL`: a file path opens the file
        /// (`OpensServerPaths`), the rest go to the browser.
        func textView(_ view: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
            guard let openURL else { return false }
            let url = (link as? URL) ?? (link as? String).flatMap { URL(string: $0) }
            guard let url else { return false }
            openURL(url)
            return true
        }

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at index: Int) -> NSMenu? {
            (view as? ReplyRunTextView)?.addAsk(to: menu)
            return menu
        }
    }

    /// The text's size at a width, laid out once per width the transcript asks about, apart from
    /// the view so asking doesn't move its lines.
    @MainActor
    final class Measure {
        private let storage: NSTextStorage
        private let layout = NSLayoutManager()
        private let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        private var sizes: [CGFloat: CGSize] = [:]

        init(_ text: NSAttributedString) {
            storage = NSTextStorage(attributedString: text)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
        }

        func size(width: CGFloat) -> CGSize {
            if let size = sizes[width] { return size }
            container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container)
            // As wide as the text, as `Text` is, so a short reply's bubble stays short.
            let size = CGSize(width: min(width, ceil(used.width)), height: ceil(used.height))
            if sizes.count > 8 { sizes.removeAll() }
            sizes[width] = size
            return size
        }
    }
}

/// The text view of a run: one selection at a time across the transcript, and a right-click on
/// the reply (not on its selected text) still opens the reply's menu.
final class ReplyRunTextView: NSTextView {
    var asksAbout = false

    /// Another text taking the selection lets this one go, as one page has one selection.
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned, selectedRange().length > 0 { setSelectedRange(NSRange(location: selectedRange().location, length: 0)) }
        return resigned
    }

    /// On selected text: the text's own menu (Copy, Look Up, Share…). Anywhere else on the
    /// reply: the reply's menu (Copy, Reply, React…), as before the text was a text view.
    override func rightMouseDown(with event: NSEvent) {
        if onSelection(event) { super.rightMouseDown(with: event) } else { nextResponder?.rightMouseDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        // A control-click is a right-click.
        if event.modifierFlags.contains(.control), !onSelection(event) {
            nextResponder?.mouseDown(with: event)
            return
        }
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onSelection(event) ? super.menu(for: event) : nil
    }

    private func onSelection(_ event: NSEvent) -> Bool {
        let range = selectedRange()
        guard range.length > 0, let layout = layoutManager, let container = textContainer else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var hit = false
        layout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                       in: container) { rect, stop in
            if rect.contains(point) { hit = true; stop.pointee = true }
        }
        return hit
    }

    /// "Ask about this" first in the selection's menu, as on the iPhone: the selection quoted in
    /// the message being written.
    func addAsk(to menu: NSMenu) {
        guard asksAbout else { return }
        let range = selectedRange()
        guard range.length > 0 else { return }
        let selection = (string as NSString).substring(with: range)
        guard !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let item = NSMenuItem(title: String(localized: "Ask about this"), action: #selector(askAboutSelection(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = selection
        item.image = NSImage(systemSymbolName: "quote.bubble", accessibilityDescription: nil)
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
    }

    @objc private func askAboutSelection(_ item: NSMenuItem) {
        guard let selection = item.representedObject as? String else { return }
        LaunchRouter.shared.requestDraft(text: "", attachments: [], quote: selection)
    }
}

/// A reply's faces and colours for AppKit, resolved from the theme's SwiftUI fonts so the text
/// view's type is the `Text`'s exactly, at the Mac's zoom (`TextZoom`).
@MainActor
struct MacReplyStyle {
    let body: Font
    let code: NSFont
    let marker: NSFont
    let text: NSColor
    /// SwiftUI's `.secondary` over the text's colour: list markers, ticked items, quotes.
    let secondaryText: NSColor
    let link: NSColor
    let codeTint: NSColor
    let checkbox: NSColor
    private let theme: ResolvedTheme
    private let fonts: Font.Context
    /// What the fonts and colours were made from, to know when to make the text again.
    let key: Key

    struct Key: Equatable {
        let body: Font
        let code: Font
        let headings: [Font]
        let text: Color
        let link: Color
        let checkbox: Color
        let fonts: Font.Context
    }

    init(theme: ResolvedTheme, fonts: Font.Context) {
        self.theme = theme
        self.fonts = fonts
        body = theme.messageFont
        code = theme.codeFont.resolve(in: fonts).ctFont as NSFont
        marker = theme.messageFont.monospacedDigit().resolve(in: fonts).ctFont as NSFont
        text = theme.text.map { NSColor($0) } ?? .labelColor
        secondaryText = theme.text.map { Self.secondary(NSColor($0)) } ?? .secondaryLabelColor
        link = NSColor(theme.linkColor)
        codeTint = NSColor(theme.linkColor.opacity(0.12))
        checkbox = NSColor(theme.checkboxColor)
        key = Key(body: theme.messageFont, code: theme.codeFont, headings: (1...3).map { theme.headingFont($0) },
                  text: theme.textColor, link: theme.linkColor, checkbox: theme.checkboxColor, fonts: fonts)
    }

    func heading(_ level: Int) -> Font { theme.headingFont(level) }

    /// A theme's own text colour faded as `.secondary` fades the system's: the secondary label's
    /// opacity in each appearance (a terminal theme's markers are a dimmer green, not grey).
    private static func secondary(_ colour: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            var faded = colour
            appearance.performAsCurrentDrawingAppearance {
                let alpha = NSColor.secondaryLabelColor.usingColorSpace(.sRGB)?.alphaComponent ?? 0.5
                let base = colour.usingColorSpace(.sRGB) ?? colour
                faded = base.withAlphaComponent(base.alphaComponent * alpha)
            }
            return faded
        }
    }

    /// `font` as AppKit draws it, bold and italic as SwiftUI would make them.
    func ns(_ font: Font, bold: Bool = false, italic: Bool = false) -> NSFont {
        var font = font
        if bold { font = font.bold() }
        if italic { font = font.italic() }
        return font.resolve(in: fonts).ctFont as NSFont
    }

    /// A run of a reply's Markdown blocks as `MarkdownBlockView` draws them: the same faces,
    /// colours and spacing, lists with their markers in a column.
    static func attributed(_ blocks: [MarkdownBlock], style: MacReplyStyle, secondary: Bool) -> NSAttributedString {
        let colour = secondary ? style.secondaryText : style.text
        let out = NSMutableAttributedString()
        for (i, block) in blocks.enumerated() {
            let last = i == blocks.count - 1
            let after: CGFloat = last ? 0 : (secondary ? 6 : 8)
            switch block {
            case let .heading(level, text):
                let paragraph = NSMutableParagraphStyle()
                // The first's is the run's padding (`MacSelectableBlocks`).
                paragraph.paragraphSpacingBefore = i == 0 ? 0 : (level <= 2 ? 4 : 2)
                paragraph.paragraphSpacing = after
                out.append(inline(text, font: style.heading(level), colour: colour, style: style, paragraph: paragraph))
            case let .paragraph(text):
                let paragraph = NSMutableParagraphStyle()
                paragraph.paragraphSpacing = after
                out.append(inline(text, font: style.body, colour: colour, style: style, paragraph: paragraph))
            case let .list(items):
                for (j, item) in items.enumerated() {
                    out.append(listItem(item, last: j == items.count - 1, after: after, colour: colour, style: style))
                    if j < items.count - 1 { out.append(NSAttributedString(string: "\n")) }
                }
            default:
                continue
            }
            if !last { out.append(NSAttributedString(string: "\n")) }
        }
        return out
    }

    private static func listItem(_ item: MarkdownBlock.ListItem, last: Bool, after: CGFloat, colour: NSColor, style: MacReplyStyle) -> NSAttributedString {
        let body = style.ns(style.body)
        let lead = CGFloat(item.indent) * 16
        let marker: NSAttributedString
        if let checked = item.checked {
            let tint = checked ? style.checkbox : style.secondaryText
            let symbol = NSImage(systemSymbolName: checked ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: body.pointSize, weight: .regular))
            let attachment = NSTextAttachment()
            if let symbol {
                // Tinted as one colour with the tick cut out, as SwiftUI draws the symbol (a palette
                // of one colour filled the tick in too). Drawn as shown, so the tint follows the
                // appearance.
                attachment.image = NSImage(size: symbol.size, flipped: false) { rect in
                    symbol.draw(in: rect)
                    tint.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                attachment.bounds = CGRect(x: 0, y: body.descender + 1, width: symbol.size.width, height: symbol.size.height)
            }
            marker = NSAttributedString(attachment: attachment)
        } else {
            marker = NSAttributedString(string: item.marker, attributes: [.font: style.marker, .foregroundColor: style.secondaryText])
        }
        // The marker's column: at least 22 points for numbers, 10 for bullets, its text 6 after.
        let column = item.checked == nil ? max(item.ordered ? 22 : 10, ceil(marker.size().width)) : marker.size().width
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: lead + column), NSTextTab(textAlignment: .left, location: lead + column + 6)]
        paragraph.headIndent = lead + column + 6
        paragraph.paragraphSpacing = last ? after : 4
        let line = NSMutableAttributedString(string: "\t", attributes: [.font: body, .paragraphStyle: paragraph])
        line.append(marker)
        line.append(NSAttributedString(string: "\t", attributes: [.font: body]))
        let done = item.checked == true
        let text = NSMutableAttributedString(attributedString: inline(item.text, font: style.body, colour: done ? style.secondaryText : colour,
                                                                      style: style, paragraph: paragraph))
        if done { text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: text.length)) }
        line.append(text)
        line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
        return line
    }

    /// Bold, italic, strikethrough, code spans and links, as `MarkdownView.styledInline` reads them.
    private static func inline(_ text: String, font: Font, colour: NSColor, style: MacReplyStyle, paragraph: NSParagraphStyle) -> NSAttributedString {
        // A line break inside a paragraph stays a line break, not a new paragraph with its spacing.
        let text = text.replacingOccurrences(of: "\n", with: "\u{2028}")
        let base: [NSAttributedString.Key: Any] = [.font: style.ns(font), .foregroundColor: colour, .paragraphStyle: paragraph]
        guard let parsed = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return NSAttributedString(string: text, attributes: base)
        }
        let out = NSMutableAttributedString()
        for run in parsed.runs {
            var attributes = base
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) {
                attributes[.font] = style.code
                attributes[.backgroundColor] = style.codeTint
            } else if intent.contains(.stronglyEmphasized) || intent.contains(.emphasized) {
                attributes[.font] = style.ns(font, bold: intent.contains(.stronglyEmphasized), italic: intent.contains(.emphasized))
            }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                // The text view's link attributes draw it so too; here as well, so it never depends on them.
                attributes[.link] = link
                attributes[.foregroundColor] = style.link
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            out.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return out
    }
}
#endif
