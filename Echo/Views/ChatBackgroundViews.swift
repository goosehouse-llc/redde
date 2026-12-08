import PhotosUI
import SwiftUI

/// What's behind a chat: the theme's page colour, and with a picture of your own
/// (`ChatBackground`) that picture filling the screen, `Settings.chatBackgroundShows` of it
/// showing through the colour. Fills the safe areas, as the plain colour did.
struct ChatBackdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        if let image = ChatBackground.shared.image {
            ChatBackdropPicture(image: image, page: theme.pageColor, shows: Settings.shared.chatBackgroundShows)
                .ignoresSafeArea()
        } else {
            theme.pageColor.ignoresSafeArea()
        }
    }

    /// Whether a chat's composer should let the backdrop show behind it, as a glass theme's does,
    /// rather than sit on the plain page colour.
    @MainActor static func clearBehindComposer(_ theme: ResolvedTheme) -> Bool {
        theme.usesGlass || ChatBackground.shared.isSet
    }
}

/// The picture over the page colour, cropped to fill whatever size it's given.
struct ChatBackdropPicture: View {
    let image: PlatformImage
    let page: Color
    let shows: Double

    var body: some View {
        page
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(shows)
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Settings → Appearance → Chat background: choose a picture, see it as a chat will, say how much
/// of it shows, or take it away.
struct ChatBackgroundRow: View {
    @State private var settings = Settings.shared
    @State private var background = ChatBackground.shared
    @State private var item: PhotosPickerItem?
    @State private var reading = false
    @State private var problem: String?
    // Dev hook: `-echo.expandChatBackground` opens it, for screenshots.
    #if DEBUG
    @State private var expanded = DevHooks.expandChatBackground
    #else
    @State private var expanded = false
    #endif

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if let image = background.image {
                preview(image)
            }
            PhotosPicker(selection: $item, matching: .images) {
                if background.isSet {
                    Label("Choose Another Photo", systemImage: "photo")
                } else {
                    Label("Choose Photo", systemImage: "photo")
                }
            }
            .disabled(reading)
            if background.isSet {
                VStack(alignment: .leading, spacing: 4) {
                    Text("How much of it shows", comment: "Settings › Appearance › Chat background: a slider, from faint to clear")
                        .accessibilityHidden(true)
                    Slider(value: $settings.chatBackgroundShows, in: Settings.chatBackgroundRange) {
                        Text("How much of it shows", comment: "Settings › Appearance › Chat background: a slider, from faint to clear")
                    } minimumValueLabel: {
                        Image(systemName: "sun.min").accessibilityHidden(true)
                    } maximumValueLabel: {
                        Image(systemName: "sun.max").accessibilityHidden(true)
                    }
                }
                Button("Remove Photo", systemImage: "xmark.circle", role: .destructive) {
                    background.remove()
                    item = nil
                }
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            Text("Behind every chat, on this device. Your theme's color lies over it, so replies stay easy to read.",
                 comment: "Settings › Appearance › Chat background: footer")
                .font(.caption).foregroundStyle(.secondary)
        } label: {
            DisclosureSummary(title: String(localized: "Chat background", comment: "Settings › Appearance: a picture of your own behind every chat")) {
                if let image = background.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 22, height: 22)
                        .clipShape(.rect(cornerRadius: 5))
                        .accessibilityLabel(Text("Picture"))
                } else {
                    Text("None")
                }
            }
        }
        .onChange(of: item) { _, item in
            guard let item else { return }
            reading = true
            problem = nil
            Task {
                defer { reading = false }
                let data = try? await item.loadTransferable(type: Data.self)
                if let data, await background.set(data) {
                    expanded = true
                    return
                }
                problem = String(localized: "That photo couldn't be read. Try another one.")
            }
        }
    }

    /// The picture as a chat will show it: the theme's page colour over it, a reply's words on top.
    private func preview(_ image: PlatformImage) -> some View {
        let theme = settings.resolvedTheme
        return ChatBackdropPicture(image: image, page: theme.pageColor, shows: settings.chatBackgroundShows)
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomLeading) {
                Text(verbatim: "Aa")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.textColor)
                    .padding(12)
                    .accessibilityHidden(true)
            }
            .clipShape(.rect(cornerRadius: 12))
            .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}
