import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The message composer: draft field, attachment strip and pickers, slash-command menu,
/// steer/queue/stop buttons, and edit-and-resend banner. ContentView owns only the state
/// that outside features write into (share-extension hand-off, edit callbacks, ⌘L focus);
/// everything else lives here.
struct ComposerView: View {
    @Binding var draft: String
    @Binding var pendingAttachments: [Attachment]
    /// "Edit & resend": the message being replaced; sending truncates the transcript from it.
    @Binding var editing: Message?
    @FocusState.Binding var focused: Bool
    /// The field's cursor (Shift-Return's line break goes there).
    /// The cursor, on the Mac only: kept on every letter, it was a second update of the whole
    /// composer per letter on the iPhone (2026-11-18), where Shift-Return asks the field itself.
    @State private var selection: TextSelection?
    /// What the composer's own layout needs to know of the draft (`DraftFacts`), kept by
    /// `DraftWatcher`: a letter that changes none of it doesn't run this view again.
    @State private var facts = DraftFacts()
    /// The round button beside the field when there's nothing to send: voice mode, listening at
    /// once, hands-free if Settings → Voice says so.
    let openHandsFree: () -> Void
    let openModelPicker: () -> Void

    @Environment(Conversation.self) private var conversation
    @Environment(VoiceSession.self) private var voiceSession
    @Environment(\.theme) private var theme
    @Environment(\.wideLayout) private var wide
    @State private var settings = Settings.shared
    /// One row of the @ menu, for its height when it scrolls.
    @ScaledMetric(relativeTo: .callout) private var mentionRowHeight: CGFloat = 41
    /// The microphone in the field: speech into the draft, nothing sent.
    @State private var dictation = Dictation()
    /// The draft as it stood when dictation began; what is heard is added to this.
    @State private var dictationBase: String?
    /// The draft on a page of its own.
    @State private var showEditor = false
    /// A video being made small enough to send.
    @State private var preparingVideo = false

    /// Slash-command menu: what the Dashboard offers for the current "/…" draft, or the commands an
    /// ACP agent announced (`AcpCommand`).
    @State private var slashItems: [HermesServeClient.SlashCompletion] = []
    @State private var slashReplaceFrom = 1
    /// The field's height on one line, measured; the round buttons beside it match it so they
    /// sit level at any text size.
    @State private var buttonSize: CGFloat = 48
    /// A one-line field taller than this is a measuring glitch; ignore it.
    @ScaledMetric(relativeTo: .body) private var singleLineCap: CGFloat = 72
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    /// Add → Scan Document, Add → Drawing, and Mark Up on a pending photo (iPhone and iPad).
    @State private var showScanner = false
    @State private var showDrawing = false
    @State private var markingUp: Attachment?
    /// A scan being made into a PDF or pictures; a long one takes a moment.
    @State private var preparingScan = false
    @State private var attachmentError: String?
    /// Text just moved into the field from a pasted-text chip, so the Mac doesn't take it out again.
    @State private var keptInField: String?
    /// What the draft mentions that can be attached (`ComposerContext`), minus what was
    /// dismissed or already attached for this draft.
    @State private var contextSuggestions: [ComposerContext.Suggestion] = []
    @State private var dismissedContext: Set<String> = []
    @State private var contextBusy: String?
    /// Attachments that came from a chip: they stay in the field as filled chips, not in the
    /// strip above it.
    @State private var contextAttached: Set<UUID> = []

    private func noteForLayout() {
        LayoutCarry.shared.composer = .init(conversation: conversation.id, wide: wide, showEditor: showEditor,
                                            dismissedContext: dismissedContext, contextAttached: contextAttached)
    }

    private var stripAttachments: [Attachment] { pendingAttachments.filter { !contextAttached.contains($0.id) } }
    private var attachedContext: [Attachment] { pendingAttachments.filter { contextAttached.contains($0.id) } }

    /// The "/" menu is a hermes serve feature; other backends get the text as typed.
    private var slashMenuActive: Bool {
        (conversation.connection == .hermesServe || conversation.connection == .acp) && facts.slash != nil && !conversation.isStreaming
    }

    /// The bots a tag being typed ("@sc") could be: in a bot's chat, the others, for it to pass the
    /// message on to; in a normal chat, any but its agent, to ask them here (`BotAsides`).
    private var mentionSuggestions: [HermesBot] {
        guard let typed = facts.mention else { return [] }
        if let bot = conversation.bot {
            // Its Hermes's bots (on the Dashboard), and the agents elsewhere (`TagRoster`).
            let listed = BotDirectory.shared.roster?.listed ?? []
            let own = conversation.connection == .hermesServe && BotDirectory.shared.key == settings.connectionKey ? listed : []
            return Array(BotMentions.suggestions(for: typed, roster: own + conversation.tagRoster, to: bot.profile).prefix(Self.mostMentions))
        }
        // In a normal chat: anyone, the open Hermes's bots, bridge agents and other servers' bots
        // alike (`TagRoster`), but the chat's own agent.
        return Array(BotMentions.suggestions(for: typed, roster: conversation.tagRoster, to: conversation.tagSpeaker).prefix(Self.mostMentions))
    }

    var body: some View {
        // In stages, the column behind AnyView: in one chain an unoptimized build kept 249 KB of
        // the phone's 1 MB main-thread stack here, and Debug builds crashed at launch (2026-11-13).
        composerPickers(composerWork(AnyView(composerColumn)))
    }

    private var composerColumn: some View {
        VStack(spacing: 8) {
            if slashMenuActive, !slashItems.isEmpty { slashMenu }
            let mentions = mentionSuggestions
            if !mentions.isEmpty { mentionMenu(mentions) }
            if let editing {
                HStack(spacing: 8) {
                    Image(systemName: "pencil").foregroundStyle(.secondary)
                    Text("Editing. Sending replaces this message and everything after it.")
                        .chatFont(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Cancel editing", systemImage: "xmark.circle.fill") { cancelEditing() }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .accessibilityElement(children: .combine)
                .id(editing.id)
            }
            if let quoting = conversation.quoting {
                QuoteStrip(quote: quoting) { conversation.quoting = nil }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !stripAttachments.isEmpty {
                AttachmentStrip(attachments: stripAttachments, markUp: markUpAction, putInMessage: putInMessage) { id in
                    pendingAttachments.removeAll { $0.id == id }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if preparingVideo {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Preparing the video…")
                }
                .chatFont(.caption).foregroundStyle(.secondary)
            }
            if preparingScan {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Preparing the scan…")
                }
                .chatFont(.caption).foregroundStyle(.secondary)
            }
            if let attachmentError {
                Text(attachmentError).chatFont(.caption).foregroundStyle(.red)
            }
            composerRow
        }
    }

    /// Keeping the field's context, layout and animations up to date as it changes.
    private func composerWork(_ content: some View) -> some View {
        content
        .background {
            DraftWatcher(draft: $draft, facts: $facts) { old, new in
                #if os(macOS)
                _ = takeBackLongPaste(old: old, new: new)
                #endif
                // A tag begun: the other servers' agents and bots asked again, if not lately.
                if new.hasSuffix("@") { TagRoster.shared.refreshIfStale(settings) }
            } settled: { refreshContext($0) }
        }
        // A picture on the clipboard pastes into the field as an attachment, and long text as a
        // text file (`ComposerPaste`).
        .onChange(of: focused, initial: true) { _, isFocused in
            ComposerPaste.shared.deliver = !isFocused ? nil : { attachments, problems in
                pendingAttachments += attachments
                if let problem = problems.first { attachmentError = problem }
            }
            ComposerPaste.shared.deliverText = !isFocused ? nil : { text in
                pendingAttachments.append(.pastedText(text, alongside: pendingAttachments))
            }
            guard isFocused else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(80))   // the field is first responder a moment after the focus says so
                ComposerPaste.shared.teachFocusedField()
            }
        }
        .dictating(dictation, base: $dictationBase, draft: $draft, problem: $attachmentError)
        .sheet(isPresented: $showEditor) {
            ComposerEditor(draft: $draft, sendLabel: conversation.isStreaming ? String(localized: "Send after this reply") : String(localized: "Send"),
                           send: send)
                .tint(theme.accent)
        }
        // Built again in the other layout (an iPhone Duo opened or closed): the draft's page stays
        // open, and the chips stay as they were (`LayoutCarry`). The draft itself is the chat's.
        .onAppear {
            if let carried = LayoutCarry.shared.composer(for: conversation.id, wide: wide) {
                showEditor = carried.showEditor
                dismissedContext = carried.dismissedContext
                contextAttached = carried.contextAttached
            }
            noteForLayout()
        }
        .onChange(of: showEditor) { noteForLayout() }
        .onChange(of: dismissedContext) { noteForLayout() }
        .onChange(of: contextAttached) { noteForLayout() }
        .onChange(of: pendingAttachments.count) {
            contextAttached = contextAttached.filter { id in pendingAttachments.contains { $0.id == id } }
            refreshContext(draft)
        }
        .padding(.horizontal)
        .padding(.bottom, 6)
        .animation(.snappy(duration: 0.3), value: pendingAttachments.count)
        .animation(.snappy(duration: 0.3), value: editing?.id)
        .animation(.snappy(duration: 0.3), value: conversation.quoting)
        .animation(.snappy(duration: 0.3), value: contextSuggestions)
        // A swipe down on the message box puts the keyboard away, as a drag down the chat does
        // (asked 2026-10-26, "swipe to remove the keyboard"). Alongside the field's own gestures,
        // so taps, selection and the buttons go on working; only a mostly downward swipe while
        // it has the keyboard, and not in a long draft, where a drag scrolls its lines.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                let down = drag.translation.height
                guard focused, down > 40, abs(drag.translation.width) < down,
                      draft.count < 200, draft.filter(\.isNewline).count < 3 else { return }
                focused = false
            }
        )
        .background {
            // ⌘↩ sends from anywhere; lives here because send() does.
            Button("Send") { send() }.keyboardShortcut(.return, modifiers: .command)
                .disabled(conversation.isStreaming || !hasDraft)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
        .task(id: slashMenuActive ? facts.slash ?? "" : "") {
            guard slashMenuActive else { slashItems = []; return }
            if conversation.connection == .acp {
                // The agent said its commands up front: matched here, no round trip.
                let commands = AcpClient.current()?.commands(for: conversation.serverSessionID) ?? []
                slashItems = AcpCommand.matching(draft, in: commands).prefix(8).map {
                    .init(text: "/\($0.name)" + ($0.hint == nil ? "" : " "), display: "/\($0.name)", meta: $0.detail, kind: "command")
                }
                slashReplaceFrom = 0
                return
            }
            try? await Task.sleep(for: .milliseconds(120))   // let typing settle
            guard !Task.isCancelled, let (items, from) = try? await HermesServeClient.shared.completeSlash(draft) else { return }
            slashItems = Array(items.prefix(8))
            slashReplaceFrom = from
        }
    }

    /// The camera, scanner, drawing, markup and file pickers the attach menu opens.
    private func composerPickers(_ content: some View) -> some View {
        content
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let image, let att = Attachment.image(image) { pendingAttachments.append(att) }
                showCamera = false
            }
            .ignoresSafeArea()
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner { pages in
                showScanner = false
                if let pages, !pages.isEmpty { Task { await attachScan(pages) } }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showDrawing) {
            DrawingSheet { drawing in
                showDrawing = false
                if let drawing { pendingAttachments.append(drawing) }
            }
        }
        .fullScreenCover(item: $markingUp) { photo in
            DrawingSheet(photo: UIImage(data: photo.data), photoName: photo.filename) { marked in
                if let marked, let index = pendingAttachments.firstIndex(where: { $0.id == photo.id }) {
                    pendingAttachments[index] = marked
                }
                markingUp = nil
            }
        }
        #endif
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoSelection, maxSelectionCount: 4, matching: .any(of: [.images, .videos]))
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case let .success(urls):
                for url in urls {
                    if Attachment.isVideo(url) {
                        attachVideo(at: url, named: url.lastPathComponent)
                    } else if Attachment.isZip(url) {
                        attachZip(url)
                    } else {
                        do { pendingAttachments.append(try Attachment.file(url: url)) }
                        catch { attachmentError = error.localizedDescription }
                    }
                }
            case let .failure(error):
                attachmentError = error.localizedDescription
            }
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                        guard let picked = try? await item.loadTransferable(type: PickedVideo.self) else {
                            attachmentError = String(localized: "That video couldn't be read.")
                            continue
                        }
                        await attachVideo(picked.url, named: "video." + picked.url.pathExtension, removing: true)
                    } else if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                              let att = Attachment.image(image) {
                        pendingAttachments.append(att)
                    }
                }
                photoSelection = []
            }
        }
    }

    /// Mark Up on a pending photo's tile; the iPhone's and iPad's (the Mac has no PencilKit canvas).
    private var markUpAction: ((Attachment) -> Void)? {
        #if os(iOS)
        { markingUp = $0 }
        #else
        nil
        #endif
    }

    #if os(iOS)
    /// A scan goes as one PDF where this chat takes files (the Dashboard, or the Hermes API with
    /// the Dashboard's login, which puts it on the server), and as its pages' pictures where it
    /// takes only pictures. Made off the main thread: a long scan is a lot of pixels.
    private func attachScan(_ pages: [UIImage]) async {
        let images = pages.compactMap(\.cgImage)
        let takesFiles = conversation.connection == .hermesServe
            || (conversation.connection == .hermesSessions && HermesServeClient.shared.hasCredentials)
        preparingScan = true
        defer { preparingScan = false }
        let made: Result<[Attachment], Error> = await Task.detached(priority: .userInitiated) {
            takesFiles ? Result { [try ScannedDocument.pdfAttachment(pages: images)] }
                       : .success(ScannedDocument.pictureAttachments(pages: images))
        }.value
        switch made {
        case let .success(attachments):
            pendingAttachments.append(contentsOf: attachments)
            if !takesFiles, images.count > ScannedDocument.pictureLimit {
                attachmentError = String(localized: "Only the first \(ScannedDocument.pictureLimit) pages were attached, as pictures: this connection takes pictures, not PDFs.")
            }
        case let .failure(error):
            attachmentError = error.localizedDescription
        }
    }
    #endif

    /// A video goes in as it is when it fits, and smaller when it doesn't; that can take a while.
    private func attachVideo(_ url: URL, named name: String, removing: Bool = false) async {
        preparingVideo = true
        defer { preparingVideo = false }
        do {
            pendingAttachments.append(try await Attachment.video(fileURL: url, filename: name))
        } catch {
            attachmentError = error.localizedDescription
        }
        if removing { try? FileManager.default.removeItem(at: url) }
    }

    private func attachVideo(at url: URL, named name: String) {
        Task { await attachVideo(url, named: name) }
    }

    /// A zip's files, taken out of it off the main thread (its pictures are made small).
    private func attachZip(_ url: URL) {
        Task {
            do {
                let unpacked = try await Task.detached(priority: .userInitiated) { try Attachment.files(url: url) }.value
                pendingAttachments.append(contentsOf: unpacked.attachments)
                if let note = unpacked.note { attachmentError = note }
            } catch {
                attachmentError = error.localizedDescription
            }
        }
    }

    // MARK: Dictation

    private func toggleDictation() {
        if dictation.isActive {
            dictation.stop()
        } else {
            attachmentError = nil
            dictationBase = draft
            dictation.start()
        }
    }

    /// Ends dictation where it stands; what it heard so far is in the draft already.
    private func stopDictating() {
        dictationBase = nil
        dictation.cancel()
    }

    /// Long enough that a page of its own helps.
    private var draftIsLong: Bool { facts.isLong }

    /// Commands, skills and bundles the gateway offers for the draft. Tap one to fill it in;
    /// commands that take an argument end with a space so you keep typing.
    private var slashMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(slashItems) { item in
                Button { applySlash(item) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: item.kind == "skill" ? "sparkles" : "terminal")
                            .chatFont(.caption).foregroundStyle(theme.accent).frame(width: 16)
                        Text(item.display.trimmingCharacters(in: .whitespaces))
                            .font(.callout.monospaced().weight(.medium))
                            .lineLimit(1)
                        if !item.meta.isEmpty {
                            Text(item.meta).chatFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if item.id != slashItems.last?.id { Divider().padding(.leading, 38) }
            }
        }
        .background(theme.surfaceColor, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityLabel("Command suggestions")
    }

    /// Bots to tag in a bot's chat: tap one to finish the tag. The bot it is sent to asks that one.
    /// At most this many offered, the menu scrolling past `mentionRows` of them.
    static let mostMentions = 12
    static let mentionRows = 6

    private func mentionMenu(_ bots: [HermesBot]) -> some View {
        Group {
            if bots.count > Self.mentionRows {
                // Half a row more than fits shows there are more.
                ScrollView { mentionRows(bots) }
                    .frame(height: mentionRowHeight * (CGFloat(Self.mentionRows) - 0.5))
            } else {
                mentionRows(bots)
            }
        }
        .background(theme.surfaceColor, in: .rect(cornerRadius: 14))
        .clipShape(.rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityLabel("Bots to mention")
    }

    private func mentionRows(_ bots: [HermesBot]) -> some View {
        let faces = BotDirectory.shared.roster?.faces ?? [:]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(bots) { bot in
                Button {
                    draft = BotMentions.complete(draft, with: bot)
                    focused = true
                } label: {
                    HStack(spacing: 10) {
                        BotAvatar(face: faces[bot.name] ?? bot.face ?? BotFace(seed: bot.name), name: bot.label(mainName: settings.headerTitle), size: 22)
                        Text("@" + BotMentions.tag(for: bot)).chatFont(.callout, weight: .medium).lineLimit(1)
                        Text(bot.label(mainName: settings.headerTitle)).chatFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                        if let place = bot.elsewhere {
                            // Where it is: the bridge or the other server it's asked on.
                            Text(place.serverName).chatFont(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mention-" + BotMentions.tag(for: bot))
                if bot.id != bots.last?.id { Divider().padding(.leading, 44) }
            }
        }
    }

    private func applySlash(_ item: HermesServeClient.SlashCompletion) {
        let keep = String(draft.prefix(max(0, min(slashReplaceFrom, draft.count))))
        draft = keep + item.text
        focused = true
    }

    private var hasDraft: Bool { facts.hasText || !pendingAttachments.isEmpty }

    // MARK: Context chips

    /// A day or a file the draft mentions, one tap from being attached.
    private var contextChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Attached from a chip: filled, with its × to take it off again.
                ForEach(attachedContext) { att in
                    HStack(spacing: 6) {
                        Image(systemName: att.filename.hasPrefix("calendar-") ? "calendar" : "doc")
                        Text(att.filename.hasPrefix("calendar-") ? String(localized: "Calendar attached") : att.filename).lineLimit(1)
                        Button {
                            pendingAttachments.removeAll { $0.id == att.id }
                        } label: {
                            Image(systemName: "xmark").chatFont(.caption2, weight: .bold)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(att.filename)")
                    }
                    .chatFont(.caption, weight: .semibold)
                    .foregroundStyle(theme.userBubbleText)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(theme.accent, in: .capsule)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                ForEach(contextSuggestions) { suggestion in
                    HStack(spacing: 6) {
                        Button {
                            attachContext(suggestion)
                        } label: {
                            HStack(spacing: 6) {
                                if contextBusy == suggestion.id {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: suggestion.symbol)
                                }
                                Text(suggestion.title).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(contextBusy != nil)
                        Button {
                            dismissedContext.insert(suggestion.id)
                            refreshContext(draft)
                        } label: {
                            Image(systemName: "xmark").chatFont(.caption2, weight: .bold)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss")
                    }
                    .chatFont(.caption, weight: .semibold)
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(theme.accent.opacity(0.14), in: .capsule)
                    .overlay(Capsule().strokeBorder(theme.accent.opacity(0.35)))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.bottom, 6)
        }
        .scrollClipDisabled()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chipRowHeight = $0 }
        .animation(.snappy(duration: 0.3), value: attachedContext)
    }

    private func refreshContext(_ draft: String) {
        let attachedNames = Set(pendingAttachments.map(\.filename))
        let recent = ComposerContext.recentFiles(current: conversation.messages, store: conversation.storeForContext)
        contextSuggestions = ComposerContext.suggestions(for: draft, recentFiles: recent).filter { suggestion in
            guard !dismissedContext.contains(suggestion.id) else { return false }
            switch suggestion {
            case let .calendar(day):
                return !attachedNames.contains("calendar-" + day.formatted(.iso8601.year().month().day()) + ".txt")
            case let .file(att):
                return !attachedNames.contains(att.filename)
            }
        }
        if draft.isEmpty { dismissedContext = [] }
    }

    private func attachContext(_ suggestion: ComposerContext.Suggestion) {
        switch suggestion {
        case let .file(att):
            contextAttached.insert(att.id)
            pendingAttachments.append(att)
        case let .calendar(day):
            contextBusy = suggestion.id
            Task {
                if let att = await ComposerContext.calendarAttachment(for: day) {
                    contextAttached.insert(att.id)
                    pendingAttachments.append(att)
                } else {
                    attachmentError = String(localized: "Redde has no access to your calendar. Allow it in the iPhone's Settings → Apps → Redde.")
                    dismissedContext.insert(suggestion.id)
                }
                contextBusy = nil
                refreshContext(draft)
            }
        }
    }

    /// One rounded field (attach and the text) and one round button beside it whose job
    /// follows what you're doing: hands-free voice, send, or stop.
    /// The message field. On the iPhone and iPad without a selection binding: the field said
    /// where its cursor went after every letter, and the whole composer was updated again for it
    /// (2026-11-18). Shift-Return puts its line break in through the field itself (`ReturnSends`).
    @ViewBuilder
    private func messageField(_ prompt: String) -> some View {
        #if os(macOS)
        TextField(prompt, text: $draft, selection: $selection, axis: .vertical)
        #else
        if ComposerField.swiftUIFieldForComparison {
            TextField(prompt, text: $draft, axis: .vertical)
        } else {
            // A UITextView that tells SwiftUI its height only when its lines change (ComposerField).
            ComposerField(text: $draft, placeholder: prompt, focused: $focused, returnSends: settings.returnSends, accent: theme.accent)
        }
        #endif
    }

    private var composerRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 2) {
                Menu {
                    // Pictures, then documents, then commands. The first item sits nearest the
                    // button, so the most used ones are under the thumb.
                    Button("Photo Library", systemImage: "photo.on.rectangle") { showPhotoPicker = true }
                    if CameraPicker.isAvailable {
                        Button("Camera", systemImage: "camera") { showCamera = true }
                    }
                    #if os(iOS)
                    Button("Drawing", systemImage: "pencil.tip.crop.circle") { showDrawing = true }
                    #endif
                    #if os(macOS)
                    // A Mac's text field turns Paste down when the clipboard has a picture and no
                    // text; here it is taken as the iPhone's field takes it (`ComposerPaste`).
                    Button("Paste Picture", systemImage: "doc.on.clipboard") { pastePictures() }
                        .disabled(!UIPasteboard.general.hasImages)
                    #endif
                    Divider()
                    Button("Files", systemImage: "folder") { showFileImporter = true }
                    #if os(iOS)
                    if DocumentScanner.isAvailable {
                        Button("Scan Document", systemImage: "doc.viewfinder") { showScanner = true }
                    }
                    #endif
                    if conversation.connection == .hermesServe {
                        Divider()
                        Button("Commands", systemImage: "terminal") { draft = "/"; focused = true }
                            .disabled(conversation.isStreaming)
                    }
                } label: {
                    Image(systemName: "plus")
                        .chatFont(.title3, weight: .medium)
                        .foregroundStyle(.secondary)
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .accessibilityLabel("Add")
                .accessibilityHint("Add a photo or file to your message")
                messageField(dictation.isActive ? String(localized: "Listening…")
                          : conversation.canSteer ? String(localized: "Steer the reply…")
                          : String(localized: "Ask \(conversation.bot?.name ?? ProfileCatalog.agentName(conversation.elsewhere?.profile ?? settings.profileName, settings: settings))", comment: "The message field's placeholder: ask the agent, by its name"))
                    .lineLimit(1 ... 5)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 9)
                    .focused($focused)
                    .accessibilityIdentifier("composer")
                    .onSubmit(send)
                    .modifier(ReturnSends(draft: $draft, selection: $selection, isFocused: focused, canSend: { hasDraft }, send: send))
                    // A field built again over a half-typed draft (the iPhone Duo opened or closed)
                    // took up the old cursor, and typing went in after the first letter.
                    .onAppear {
                        #if os(macOS)
                        if !draft.isEmpty { selection = TextSelection(insertionPoint: draft.endIndex) }
                        #endif
                    }
                if draftIsLong {
                    Button("Open the editor", systemImage: "arrow.up.left.and.arrow.down.right") {
                        // The field lets the keyboard go first: the editor page takes it.
                        focused = false
                        showEditor = true
                    }
                        .chatFont(.footnote, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 38)
                        .contentShape(.rect)
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the message on a page of its own")
                        .transition(.opacity)
                }
                DictateButton(dictation: dictation, toggle: toggleDictation)
                    .disabled(voiceSession.mightBeBusy)
            }
            .animation(.easeOut(duration: 0.2), value: draftIsLong)
            .onGeometryChange(for: CGFloat.self) { $0.size.height + 10 } action: { height in
                // Only trust the measurement while the draft is a single line.
                if !draft.contains("\n"), height < singleLineCap { buttonSize = height }
            }
            // What the draft mentions, one tap from attached: inside the field, under the text.
            if !contextSuggestions.isEmpty || !attachedContext.isEmpty { contextChips }
            }
            .padding(5)
            .background(theme.usesGlass ? AnyShapeStyle(.clear) : AnyShapeStyle(theme.surfaceColor),
                        in: .rect(cornerRadius: buttonSize / 2))
            .glassEffect(theme.usesGlass ? .regular : .identity, in: .rect(cornerRadius: buttonSize / 2))
            // A faint ring in the accent while there is something to send.
            .overlay {
                RoundedRectangle(cornerRadius: buttonSize / 2)
                    .strokeBorder(theme.accent.opacity(focused && hasDraft ? 0.45 : 0), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.25), value: focused && hasDraft)
            trailingButtons
                .padding(.bottom, contextSuggestions.isEmpty && attachedContext.isEmpty ? 0 : chipRowHeight)
        }
        .labelStyle(.iconOnly)
    }

    /// The chip row's height, so the buttons beside the field stay level with the text line.
    @State private var chipRowHeight: CGFloat = 0

    /// Which buttons sit beside the field; the row animates between them.
    private var trailingState: String {
        if conversation.isStreaming {
            guard hasDraft else { return "stop" }
            return conversation.canSteer && facts.hasText ? "steer+queue" : "queue"
        }
        return hasDraft ? "send" : "talk"
    }

    /// Each button springs in and the one it replaces shrinks away, instead of a hard cut.
    private var trailingButtons: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if conversation.isStreaming {
                if hasDraft {
                    // Typing during a reply: steer this answer, or queue the next question behind it.
                    if conversation.canSteer, facts.hasText {
                        ComposerButton(symbol: "arrow.turn.down.right", label: String(localized: "Steer this reply"), tint: .orange, size: buttonSize) {
                            steer()
                        }
                        .transition(Self.buttonSwap)
                    }
                    ComposerButton(symbol: "text.line.last.and.arrowtriangle.forward", label: String(localized: "Send after this reply"),
                                   tint: theme.accent, size: buttonSize) {
                        send()
                    }
                    .transition(Self.buttonSwap)
                } else {
                    ComposerButton(symbol: "stop.fill", label: String(localized: "Stop"), tint: .red, size: buttonSize) {
                        conversation.cancel()
                    }
                    .transition(Self.buttonSwap)
                }
            } else if hasDraft {
                ComposerButton(symbol: "arrow.up", label: String(localized: "Send"), tint: theme.actionTint, size: buttonSize, glyph: theme.actionGlyph) {
                    send()
                }
                .accessibilityIdentifier("composer.send")   // the same in every language (FreshPhoneUITests)
                .transition(Self.buttonSwap)
            } else {
                ComposerButton(symbol: "waveform", label: settings.handsFreeByDefault ? String(localized: "Talk hands-free") : String(localized: "Talk"),
                               tint: theme.actionTint, size: buttonSize, waveform: true, glyph: theme.actionGlyph) {
                    openHandsFree()
                }
                .accessibilityHint(settings.handsFreeByDefault ? String(localized: "Opens voice mode and keeps listening after each reply")
                                                              : String(localized: "Opens voice mode and starts listening"))
                .transition(Self.buttonSwap)
            }
        }
        .animation(.snappy(duration: 0.3, extraBounce: 0.15), value: trailingState)
    }

    private static let buttonSwap: AnyTransition = .scale(scale: 0.4).combined(with: .opacity)

    private func steer() {
        let text = draft
        draft = ""
        conversation.steer(text)
    }

    /// A text file's words moved into the message, after what's typed: a long paste the person
    /// wants to edit after all.
    private func putInMessage(_ attachment: Attachment) {
        guard let text = attachment.inlineText else { return }
        pendingAttachments.removeAll { $0.id == attachment.id }
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        keptInField = text
        draft = typed.isEmpty ? text : typed + "\n\n" + text
        focused = true
    }

    #if os(macOS)
    /// A long paste the Mac's field took in itself, taken back out as a text file. True when
    /// it was; not for text just moved in from a chip (`putInMessage`).
    private func takeBackLongPaste(old: String, new: String) -> Bool {
        let kept = keptInField
        keptInField = nil
        // The clipboard is read only after a jump no typing makes, never on a keystroke.
        guard focused, ComposerPaste.grewByLongPaste(old: old, new: new), let pasted = UIPasteboard.general.string, pasted != kept,
              ComposerPaste.isLongPaste(pasted), ComposerPaste.isPaste(old: old, new: new, pasted: pasted) else { return false }
        pendingAttachments.append(.pastedText(pasted, alongside: pendingAttachments))
        draft = old
        return true
    }

    private func pastePictures() {
        let providers = UIPasteboard.general.itemProviders.filter {
            ComposerPaste.isPicture(types: $0.registeredContentTypes, readsAsText: $0.canLoadObject(ofClass: NSString.self))
        }
        guard !providers.isEmpty else { return }
        Task {
            let loaded = await DroppedItems.load(providers)
            pendingAttachments += loaded.attachments
            if let problem = loaded.problems.first { attachmentError = problem }
        }
    }
    #endif

    /// Sends what is in the field, a moment later. A keyboard's Return (`ReturnSends`'s key press)
    /// and ⌘Return run their handlers while SwiftUI is still handling the key, and there the draft
    /// reads as it stood when this view was last drawn. The composer is drawn again only when
    /// `facts` change, which in a new chat was at its first letter: an iPad's Magic Keyboard sent
    /// a whole first message as "I" (2026-11-24). Once the key is handled, the draft reads as it is.
    private func send() {
        Task { sendNow() }
    }

    private func sendNow() {
        stopDictating()
        // The draft itself, not `facts`: a second Return right behind the first finds it empty.
        guard DraftFacts(draft).hasText || !pendingAttachments.isEmpty else { return }   // Return, set to send, on an empty field
        // Bare /model opens the picker; with an argument it stays a serve slash command.
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "/model" {
            draft = ""
            openModelPicker()
            return
        }
        // A slash command goes as typed: a quote in front of it would make it a message.
        let quote = draft.hasPrefix("/") ? nil : conversation.quoting
        let text = Quote.message(draft, quoting: quote)
        let attachments = pendingAttachments
        draft = ""
        pendingAttachments = []
        attachmentError = nil
        if quote != nil { conversation.quoting = nil }
        if let editing {
            self.editing = nil
            Task { await conversation.resend(replacing: editing.id, text: text, attachments: attachments) }
        } else {
            conversation.send(text, attachments: attachments)
            if !conversation.isIncognito { SiriHooks.donateSend(text) }
        }
        if Self.dropsKeyboardOnSend { focused = false }
    }

    /// After a message goes, an iPhone's keyboard goes down, so the reply has the screen (asked
    /// 2026-10-28). An iPad or a Mac, often typed on with a real keyboard, keeps the cursor in the
    /// field for the next one.
    static var dropsKeyboardOnSend: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    private func cancelEditing() {
        editing = nil
        draft = ""
        pendingAttachments = []
    }
}

/// What the composer's layout needs to know of the draft. A letter changes it only when it
/// changes one of these: whether there is anything to send, whether the draft is long (Open the
/// editor), the "/" command being typed, the @tag being typed.
nonisolated struct DraftFacts: Equatable {
    var hasText = false
    var isLong = false
    /// The draft, while it is a one-line "/" command (the menu follows it letter by letter).
    var slash: String?
    /// The tag being typed ("sc" for "@sc"), on one line.
    var mention: String?

    init() {}

    init(_ draft: String) {
        hasText = !draft.trimmingCharacters(in: .whitespaces).isEmpty
        let lines = draft.utf8.count { $0 == 10 }
        isLong = draft.count > 160 || lines >= 3
        slash = lines == 0 && draft.hasPrefix("/") ? draft : nil
        mention = lines == 0 && draft.contains("@") ? BotMentions.typing(in: draft) : nil
    }
}

/// Watches the draft for the composer, so that typing runs this (and the field) for each letter
/// rather than the whole composer: keeps `facts`, hands each change to `changed`, and the draft to
/// `settled` once typing pauses (the context chips: a day or a file it mentions), or at once when
/// it is emptied (2026-11-18, typing measured on Marta and in the simulator).
private struct DraftWatcher: View {
    @Binding var draft: String
    @Binding var facts: DraftFacts
    let changed: (String, String) -> Void
    let settled: (String) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: draft, initial: true) { old, new in
                let now = DraftFacts(new)
                if now != facts { facts = now }
                if old != new { changed(old, new) }
            }
            .task(id: draft) {
                let text = draft
                if !text.isEmpty {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                }
                settled(text)
            }
    }
}
