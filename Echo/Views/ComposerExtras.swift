import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import UniformTypeIdentifiers

/// The draft on a page of its own, for a message too long for the field: the whole screen to
/// write in, Return for a new line whatever the setting, and Send or Done at the top.
struct ComposerEditor: View {
    @Binding var draft: String
    let sendLabel: String
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .accessibilityLabel("Message")
                .navigationTitle("Message")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(sendLabel) {
                            dismiss()
                            send()
                        }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
        .onAppear { focused = true }
    }
}

/// Lets a picture on the clipboard be pasted into the composer, from the field's own Paste (or
/// ⌘V), where a text field would only take text.
///
/// The field is SwiftUI's. Its text view turns Paste down when the clipboard holds no text, and
/// nothing public changes its mind: a paste configuration is ignored, and the responders above
/// it (the window, the application) are SwiftUI's own too. So the one text view that is the
/// composer's is given a subclass of its class, made at run time, that overrides two methods and
/// passes everything else through, the way key-value observing does. While the composer has
/// the focus and the clipboard holds a picture and no text, it says yes to Paste and takes it:
/// the picture becomes an attachment and nothing goes into the text. Long text on the clipboard
/// is taken the same way, as a text file (`isLongPaste`). In every other case the original
/// answers. If the field is ever backed by something that isn't a text view, nothing
/// is changed, and pasting is what it was.
///
/// On the Mac (2026-12-07, he couldn't paste a screenshot) ⌘V is caught on its way to the field
/// instead (`listenForMacPaste`): a copied picture, or files copied in the Finder (a screenshot
/// saved on the desktop), become attachments; text pastes as before.
final class ComposerPaste {
    static let shared = ComposerPaste()

    #if os(macOS)
    /// The window whose composer has the focus, and the key-down watcher (one, for the app).
    weak var window: NSWindow?
    private var monitor: Any?
    #endif

    /// Where pasted pictures go, with anything that couldn't be read said the composer's way.
    /// Set while the composer's field has the focus, nil otherwise.
    var deliver: (([Attachment], [String]) -> Void)?

    /// Where a long paste goes, as a text file beside the message (`Attachment.pastedText`).
    /// Set and cleared with `deliver`.
    var deliverText: ((String) -> Void)?

    /// Paste means a picture just now: the composer is listening, and the clipboard has one and
    /// no text. (Asking whether it has either doesn't read it, and brings up no "Allow Paste".)
    var takesPictures: Bool { deliver != nil && UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings }

    /// Text this long goes beside the message as a file, not into the field: a log, a page of
    /// code, an email thread. In the field it pushed the chat off the screen and was hard to
    /// edit around (Conduit's "long paste as an attachment", build list 2026-11-13).
    nonisolated static let longPasteCharacters = 1500
    nonisolated static let longPasteLines = 25

    nonisolated static func isLongPaste(_ text: String) -> Bool {
        if text.count >= longPasteCharacters { return true }
        var lines = 1
        for character in text where character.isNewline {
            lines += 1
            if lines >= longPasteLines { return true }
        }
        return false
    }

    /// Paste with long text on the clipboard: it's handed over as a file and the field is left
    /// as it was. False when the composer isn't listening or the text is short, for the field
    /// to paste it itself. Read only from the person's own Paste, which asks no "Allow Paste".
    func pasteLongText() -> Bool {
        guard let deliverText, UIPasteboard.general.hasStrings, !UIPasteboard.general.hasImages,
              let text = UIPasteboard.general.string, Self.isLongPaste(text) else { return false }
        deliverText(text)
        return true
    }

    /// Whether `new` is longer than `old` by as much as a long paste: that many characters, or
    /// that many more lines.
    nonisolated static func grewByLongPaste(old: String, new: String) -> Bool {
        let grew = new.count - old.count
        if grew >= longPasteCharacters { return true }
        guard grew >= longPasteLines - 1 else { return false }
        let lines = { (text: String) in text.reduce(0) { $1.isNewline ? $0 + 1 : $0 } }
        return lines(new) - lines(old) >= longPasteLines - 1
    }

    /// Whether the change from `old` to `new` is `pasted` going in at one place (over a
    /// selection or not), and nothing else. A Mac's field pastes on its own, so a long paste is
    /// taken back out of it after the fact, and only a change that is exactly the clipboard's
    /// text is: the field then goes back to `old`, selection and all, as on the iPhone, where
    /// the paste never reaches it.
    nonisolated static func isPaste(old: String, new: String, pasted: String) -> Bool {
        guard !pasted.isEmpty, new.count >= pasted.count else { return false }
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let tailRoom = min(old.count, new.count) - prefix
        let suffix = zip(old.reversed(), new.reversed()).prefix(tailRoom).prefix { $0 == $1 }.count
        return new.dropFirst(prefix).dropLast(suffix) == Substring(pasted)
    }

    func pastePictures() {
        guard let deliver else { return }
        let providers = UIPasteboard.general.itemProviders.filter {
            Self.isPicture(types: $0.registeredContentTypes, readsAsText: $0.canLoadObject(ofClass: NSString.self))
        }
        guard !providers.isEmpty else { return }
        Task {
            let loaded = await DroppedItems.load(providers)
            deliver(loaded.attachments, loaded.problems)
        }
    }

    /// Whether a clipboard item is a picture: it has an image and isn't something to read as
    /// text (a link copied off a web page can carry its preview picture along).
    nonisolated static func isPicture(types: [UTType], readsAsText: Bool) -> Bool {
        types.contains { $0.conforms(to: .image) } && !readsAsText
    }

    /// What the Mac's composer takes from the clipboard itself, where its text field can't.
    enum MacTake: Equatable { case files, pictures }

    /// Files copied in the Finder are attached as a drop attaches them, not pasted as their
    /// names. A picture is taken when no text comes with it, or always from Paste Picture
    /// (`asked`). Nil leaves it to the field: text pastes as text.
    nonisolated static func macTake(files: Int, hasImages: Bool, hasStrings: Bool, asked: Bool = false) -> MacTake? {
        if files > 0 { return .files }
        if hasImages, asked || !hasStrings { return .pictures }
        return nil
    }

    /// The composer's field has just taken the focus: teach the text view behind it.
    func teachFocusedField() {
        #if os(iOS)
        guard deliver != nil, let field = UIResponder.currentFirstResponder, field is UITextView || field is UITextField,
              !(field is FieldTextView) else { return }   // ComposerField pastes this way itself
        PicturePasting.teach(field)
        #elseif os(macOS)
        guard deliver != nil else { return }
        listenForMacPaste(in: NSApp.keyWindow)
        #endif
    }
}

#if os(macOS)
extension ComposerPaste {
    /// Files copied in the Finder, folders left out.
    static var copiedFiles: [URL] {
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true }
    }

    /// Paste Picture has something to take. Only asks what kinds are there: nothing is read.
    static var macHasSomethingToTake: Bool {
        UIPasteboard.general.hasImages
            || NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// Takes from the clipboard what the field can't (`macTake`), into `deliver` as a drop's
    /// attachments. False when there is nothing of that kind, for the field to paste.
    @discardableResult
    static func takeOnMac(asked: Bool = false, into deliver: @escaping ([Attachment], [String]) -> Void) -> Bool {
        let files = copiedFiles
        let providers: [NSItemProvider]
        switch macTake(files: files.count, hasImages: UIPasteboard.general.hasImages, hasStrings: UIPasteboard.general.hasStrings, asked: asked) {
        case .files?:
            // Named as the Finder names them (a provider made from a file suggests no name, and a
            // picture came out "PNG image.jpg").
            providers = files.compactMap { url in
                let provider = NSItemProvider(contentsOf: url)
                provider?.suggestedName = url.lastPathComponent
                return provider
            }
        case .pictures?:
            providers = UIPasteboard.general.itemProviders.filter {
                isPicture(types: $0.registeredContentTypes, readsAsText: $0.canLoadObject(ofClass: NSString.self))
            }
        case nil:
            return false
        }
        guard !providers.isEmpty else { return false }
        Task {
            let loaded = await DroppedItems.load(providers)
            deliver(loaded.attachments, loaded.problems)
        }
        return true
    }

    /// ⌘V in the composer, seen before the field: it greys out Paste over a picture and pastes a
    /// copied file's name. What the composer takes itself goes no further; anything else (text,
    /// another field, another window) goes on as it was.
    func listenForMacPaste(in window: NSWindow?) {
        self.window = window
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let paste = ComposerPaste.shared
            guard let deliver = paste.deliver, let window = event.window, window === paste.window,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  window.firstResponder is NSTextView,
                  Self.takeOnMac(into: deliver) else { return event }
            return nil
        }
    }
}
#endif

#if os(iOS)
/// The run-time subclass `ComposerPaste` describes.
nonisolated enum PicturePasting {
    private static let prefix = "ReddePicturePasting_"

    static func teach(_ field: UIResponder) {
        guard let original: AnyClass = object_getClass(field) else { return }
        let originalName = NSStringFromClass(original)
        guard !originalName.hasPrefix(prefix) else { return }   // taught already
        guard let taught = NSClassFromString(prefix + originalName) ?? make(from: original, named: prefix + originalName) else { return }
        object_setClass(field, taught)
    }

    private static func make(from original: AnyClass, named name: String) -> AnyClass? {
        let can = #selector(UIResponder.canPerformAction(_:withSender:))
        let paste = #selector(UIResponderStandardEditActions.paste(_:))
        guard let canMethod = class_getInstanceMethod(original, can), let pasteMethod = class_getInstanceMethod(original, paste),
              let made = objc_allocateClassPair(original, name, 0) else { return nil }

        typealias Can = @convention(c) (AnyObject, Selector, Selector, AnyObject?) -> Bool
        let originalCan = unsafeBitCast(method_getImplementation(canMethod), to: Can.self)
        let newCan: @convention(block) (AnyObject, Selector, AnyObject?) -> Bool = { field, action, sender in
            if action == paste, MainActor.assumeIsolated({ ComposerPaste.shared.takesPictures }) { return true }
            return originalCan(field, can, action, sender)
        }
        class_addMethod(made, can, imp_implementationWithBlock(newCan), method_getTypeEncoding(canMethod))

        typealias Paste = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let originalPaste = unsafeBitCast(method_getImplementation(pasteMethod), to: Paste.self)
        let newPaste: @convention(block) (AnyObject, AnyObject?) -> Void = { field, sender in
            if MainActor.assumeIsolated({ ComposerPaste.shared.takesPictures }) {
                MainActor.assumeIsolated { ComposerPaste.shared.pastePictures() }
            } else if !MainActor.assumeIsolated({ ComposerPaste.shared.pasteLongText() }) {
                originalPaste(field, paste, sender)
            }
        }
        class_addMethod(made, paste, imp_implementationWithBlock(newPaste), method_getTypeEncoding(pasteMethod))

        // Anyone who asks the view what it is hears its own class, as with key-value observing.
        let classSelector = NSSelectorFromString("class")
        let newClass: @convention(block) (AnyObject) -> AnyClass = { _ in original }
        if let classMethod = class_getInstanceMethod(original, classSelector) {
            class_addMethod(made, classSelector, imp_implementationWithBlock(newClass), method_getTypeEncoding(classMethod))
        }
        objc_registerClassPair(made)
        return made
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// The first responder, found by sending an action nobody is named for: UIKit hands it to
    /// the first responder, which notes itself.
    static var currentFirstResponder: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(noteAsFirstResponder(_:)), to: nil, from: nil, for: nil)
        return found
    }

    @objc private func noteAsFirstResponder(_ sender: Any?) { UIResponder.found = self }
}
#endif

/// A ring that fills as the conversation fills the model's context window, with the share
/// beside it; tapped, it says how many tokens that is, or opens the chat's Session Details when
/// given `open` (the chat's header).
struct ContextRing: View {
    let used: Int
    let window: Int
    var open: (() -> Void)? = nil
    @State private var showDetail = false
    @Environment(\.theme) private var theme

    private var share: Double { window > 0 ? min(1, Double(used) / Double(window)) : 0 }
    /// Amber from three quarters, red from nine tenths: the point where a new conversation helps.
    private var tint: Color { share >= 0.9 ? .red : share >= 0.75 ? .orange : theme.accent }

    var body: some View {
        Button { if let open { open() } else { showDetail = true } } label: {
            HStack(spacing: 4) {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2)
                    Circle().trim(from: 0, to: share).stroke(tint, style: .init(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 11, height: 11)
                Text(share, format: .percent.precision(.fractionLength(0))).font(.caption.monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.vertical, 4).padding(.horizontal, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Context")
        .accessibilityValue(Self.sentence(used: used, window: window))
        .accessibilityHint(open == nil ? Text("Shows how much of the model's context this conversation uses") : Text("Opens the session's details"))
        .popover(isPresented: $showDetail) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Context").font(.headline)
                Text(Self.sentence(used: used, window: window)).font(.subheadline)
                ProgressView(value: share).tint(tint)
                Text("Everything said in this conversation is read again with each message. When it fills up the oldest part is summarised or dropped; a new conversation starts empty.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(width: 280)
            .presentationCompactAdaptation(.popover)
        }
    }

    /// "54,210 of 128,000 tokens (42%)".
    nonisolated static func sentence(used: Int, window: Int) -> String {
        let share = window > 0 ? min(1, Double(used) / Double(window)) : 0
        return String(localized: "\(used.formatted()) of \(window.formatted()) tokens (\(share.formatted(.percent.precision(.fractionLength(0)))))",
                      comment: "How full the model's context is, e.g. “54,210 of 128,000 tokens (42%)”")
    }
}
