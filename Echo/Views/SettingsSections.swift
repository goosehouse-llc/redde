import SwiftUI
import WidgetKit

struct NameSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            TextField("Redde", text: $settings.displayName)
                .textInputAutocapitalization(.words)
                .settingRow(.name)
        } header: {
            Text("Name")
        } footer: {
            Text("Shown in the header and the message box. Siri phrases and the Home Screen icon keep the app's real name.")
        }
    }
}

struct AppearanceSettings: View {
    @State private var settings = Settings.shared
    #if DEBUG
    @State private var showThemes = false
    @State private var showColors = DevHooks.value("-echo.settingsAnchor") == "appearance"
    @State private var showFonts = DevHooks.value("-echo.settingsAnchor") == "fonts"
    #else
    @State private var showThemes = false
    @State private var showColors = false
    @State private var showFonts = false
    #endif

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $showThemes) {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(Settings.Appearance.allCases) { Text($0.label).tag($0) }
                }
                .adaptiveSegmented()
                .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
                .accessibilityLabel("Light, dark or system appearance")
                .disabled(active.palette.scheme != nil)
                if active.palette.scheme != nil {
                    Text("The wallpaper sets light or dark, so the text reads on it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Theme.allCases) { theme in
                    Button { settings.theme = theme } label: {
                        HStack(spacing: 12) {
                            ThemeSwatch(theme: settings.resolved(theme)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.label).foregroundStyle(.primary)
                                Text(theme.blurb).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if settings.theme == theme {
                                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(settings.theme == theme ? .isSelected : [])
                }
            } label: {
                DisclosureSummary(title: String(localized: "Theme")) {
                    Text("\(settings.theme.label), \(settings.appearance.label.lowercased())")
                }
            }
            .settingRow(.theme)

            DisclosureGroup(isExpanded: $showColors) {
                ColorPicker("Accent", selection: accent, supportsOpacity: false)
                ColorPicker(active.promptPrefix != nil ? String(localized: "Your messages") : String(localized: "Your bubbles"),
                            selection: bubble, supportsOpacity: false)
                ColorPicker("Wallpaper", selection: wallpaper, supportsOpacity: false)
                if settings.themeColors[settings.theme.rawValue]?.wallpaper != nil {
                    Button("No wallpaper") { settings.themeColors[settings.theme.rawValue]?.wallpaper = nil }
                }
                if !(settings.themeColors[settings.theme.rawValue]?.isEmpty ?? true) {
                    Button("Use \(settings.theme.label)'s own colors") {
                        settings.themeColors[settings.theme.rawValue] = nil
                    }
                }
            } label: {
                DisclosureSummary(title: String(localized: "\(settings.theme.label) colors")) {
                    HStack(spacing: 4) {
                        Circle().fill(accent.wrappedValue).frame(width: 14, height: 14)
                        Circle().fill(bubble.wrappedValue).frame(width: 14, height: 14)
                        Circle().fill(wallpaper.wrappedValue).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(.quaternary))
                    }
                    .accessibilityHidden(true)
                }
            }
            .settingRow(.colors)

            ChatBackgroundRow()
                .settingRow(.chatBackground)

            DisclosureGroup(isExpanded: $showFonts) {
                ForEach(ChatFont.allCases) { font in
                    Button { settings.chatFont = font } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                // Each face in itself; the theme's own row in the theme's face.
                                Text(font.label)
                                    .font(font == .theme ? settings.theme.messageFont : font.preview)
                                    .foregroundStyle(.primary)
                                if font == .theme {
                                    Text("What \(settings.theme.label) sets its replies in.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if settings.chatFont == font {
                                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(settings.chatFont == font ? .isSelected : [])
                }
                Text("Replies and your messages. Code keeps its monospaced face.")
                    .font(.caption).foregroundStyle(.secondary)
            } label: {
                DisclosureSummary(title: String(localized: "Font", comment: "Settings → Appearance: the face of the conversation")) {
                    Text(settings.chatFont.label)
                }
            }
            .settingRow(.font)
            // Beside the font: the two say how the conversation reads.
            Picker("Chat text size", selection: $settings.chatTextSize) {
                ForEach(Array(Settings.chatTextSizes), id: \.self) { Text(ChatTextSize.label($0)).tag($0) }
            }
            .pickerStyle(.menu)
            .settingRow(.chatTextSize)

            Toggle(isOn: $settings.botFaces) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bot faces")
                    Text("Off, each bot, Redde too, is its initial on a circle of its color, and voice mode shows the Bubble orb in place of a face. The bots work the same either way.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.botFaces)
            // Pictures from Hermes: Settings → Replies & Writing. Calendar Events: Settings → Calendars.
            Picker(selection: $settings.cardColor) {
                ForEach(Settings.CardColor.allCases) { choice in
                    if let color = choice.color(in: active) {
                        Label { Text(choice.label) } icon: { Image(systemName: "circle.fill").foregroundStyle(color) }.tag(choice)
                    } else {
                        Text(choice.label).tag(choice)
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cards")
                    Text("Answer cards, approvals and questions: plain, or washed in a color.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.cards)
            Picker(selection: $settings.todayColor) {
                ForEach(Settings.TodayColor.allCases) { choice in
                    if case let .color(card) = choice, let color = card.color(in: active) {
                        Label { Text(choice.label) } icon: { Image(systemName: "circle.fill").foregroundStyle(color) }.tag(choice)
                    } else {
                        Text(choice.label).tag(choice)
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today Tiles", comment: "Settings → Appearance: the colour of the tiles in the chat list's Today row")
                    Text("The Today row in the chat list: plain, each kind in its own color, or all in one.",
                         comment: "Settings → Appearance: under Today Tiles")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.todayTiles)
            Picker(selection: $settings.cardAppearance) {
                ForEach(Settings.Appearance.allCases) { Text($0 == .system ? String(localized: "Automatic", comment: "Card Appearance: cards light or dark as the app is") : $0.label).tag($0) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Card Appearance", comment: "Settings → Appearance: cards drawn light or dark")
                    Text(settings.cardColor.solid == nil
                         ? String(localized: "Calendar and other cards light or dark, whatever the app is.", comment: "Card Appearance's note")
                         : String(localized: "This card color keeps its own look.", comment: "Card Appearance's note with White, Black and the like picked"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(settings.cardColor.solid != nil)
            .settingRow(.cardAppearance)
            Toggle(isOn: $settings.botColors) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bot colors in their chats")
                    Text("Your bubbles and the buttons in a bot's chat take its color, and Redde's own chats take its face's if it has one. Group chats keep the theme's.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.botColors)
            // What the chat list shows (bots, projects, the cards above the conversations):
            // Settings → Chat List. Link previews: Replies & Writing. The voice orb: Voice. The
            // CarPlay looks: CarPlay (2026-11-15).
            #if os(iOS)
            AppIconSettings()
                .settingRow(.appIcon)
            #endif
        } header: {
            Text("Appearance")
        } footer: {
            if showColors {
                Text("Each theme keeps its own colors. Text on your bubbles and on accent buttons turns light or dark to stay readable.")
            } else {
                Text("“Chat text size” sets the conversation larger or smaller than the rest of the iPhone's text. It still follows the iPhone's own text size from there.")
            }
        }
    }

    private var active: ResolvedTheme { settings.resolvedTheme }

    private var accent: Binding<Color> {
        Binding {
            active.accent
        } set: {
            settings.themeColors[settings.theme.rawValue, default: ThemeColors()].accent = ThemeColors.RGB($0)
        }
    }

    /// The page behind the chat, voice mode and group chats. Its text, and light or dark, follow
    /// from it (`Theme.resolved(with:)`).
    private var wallpaper: Binding<Color> {
        Binding {
            active.pageColor
        } set: {
            settings.themeColors[settings.theme.rawValue, default: ThemeColors()].wallpaper = ThemeColors.RGB($0)
        }
    }

    /// Prompt themes (Terminal, Amber CRT) have no bubble: the pick colors your prompt line.
    private var bubble: Binding<Color> {
        Binding {
            active.promptPrefix != nil ? active.promptColor : active.userBubble
        } set: {
            settings.themeColors[settings.theme.rawValue, default: ThemeColors()].bubble = ThemeColors.RGB($0)
        }
    }
}

/// How the message field behaves.
struct ComposerSettings: View {
    @State private var settings = Settings.shared

    private var fastLaneSet: Bool {
        Settings.normalizedBase(settings.fastLaneURL) != nil && !settings.fastLaneModel.isEmpty
    }

    private var suggestionSource: FollowUps.Source {
        FollowUps.source(fastLaneSet: fastLaneSet, preferFastLane: settings.suggestionsFromFastLane)
    }

    var body: some View {
        Section {
            // On even with no model: a reply that lists choices still gets them as chips.
            Toggle("Suggest Replies", isOn: $settings.suggestFollowUps)
                .settingRow(.suggestReplies)
            if settings.suggestFollowUps, fastLaneSet, FollowUps.onDeviceAvailable {
                Picker(String(localized: "Written By", comment: "Settings › Replies & Writing: which model writes the suggested replies, this device's (Apple Intelligence) or the OpenAI-compatible connection's"),
                       selection: $settings.suggestionsFromFastLane) {
                    Text(String(localized: "This Device", comment: "Settings › Replies & Writing › Written By: suggested replies written by Apple Intelligence on this device")).tag(false)
                    Text(verbatim: settings.fastLaneModel).tag(true)
                }
            }
        } header: {
            Text("Replies")
        } footer: {
            switch suggestionSource {
            case .onDevice:
                Text("Three things you might send next under each reply, written on this device by Apple Intelligence. Nothing is sent anywhere to write them.")
            case .fastLane:
                Text(String(localized: "Three things you might send next under each reply, written by the model on your OpenAI-compatible connection, which is sent the reply to write them.", comment: "Settings › Replies & Writing footer: suggested replies come from the fast-lane model"))
            case .none:
                Text(String(localized: "A reply that lists choices and asks which one shows them under it, to tap. For suggestions under every reply, turn on Apple Intelligence or set up an OpenAI-compatible connection.", comment: "Settings › Replies & Writing footer: no model can write suggested replies on this device"))
            }
        }
        // Agents asking each other by @name (2.7; three switches 11-17).
        AgentsTalkSection()
            .settingRow(.agentsTalk)
        // What comes under a reply: cards, maps and their units (on Settings → Agent until 2026-11-15).
        Section {
            Toggle(isOn: Binding(get: { Settings.shared.replyCards }, set: { Settings.shared.replyCards = $0 })) {
                Label("Cards in replies", systemImage: "map")
            }
            .settingRow(.cardsInReplies)
            Toggle(isOn: Binding(get: { Settings.shared.addressMaps }, set: { Settings.shared.addressMaps = $0 })) {
                Label("Maps for addresses", systemImage: "mappin.and.ellipse")
            }
            .settingRow(.addressMaps)
            Picker(selection: Binding(get: { Settings.shared.measureUnits }, set: { Settings.shared.measureUnits = $0 })) {
                Text(MeasureUnits.usesUS(.automatic) ? String(localized: "Automatic (US)") : String(localized: "Automatic (Metric)"))
                    .tag(MeasureUnits.automatic)
                Text("US (miles, °F)").tag(MeasureUnits.us)
                Text("Metric (km, °C)").tag(MeasureUnits.metric)
            } label: {
                Label("Units", systemImage: "ruler")
            }
            .settingRow(.units)
        } footer: {
            Text("Your agent can show a map, places, the weather and the time under its reply, through Redde's Hermes plugin. The weather comes from Open-Meteo. Off, it isn't offered them, which makes every prompt a little shorter. With Maps for addresses on, a reply or a heads-up that names a street address gets a map of it, found by Apple Maps.")
        }
        // Pictures in the chat that come from elsewhere (on Settings → Appearance until 2026-11-15).
        Section {
            Toggle(isOn: $settings.linkPreviews) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Link previews")
                    Text("A card with the page's title and picture under a message with a link, and pictures on purchase, recipe and show cards. To get them, Redde opens the page or the picture itself, so the site sees the visit. Off, Redde only talks to your own servers.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.linkPreviews)
            Toggle(isOn: $settings.botPictures) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pictures from Hermes")
                    Text("A bot with a picture, from Change Face or Hermes Desktop, shows that picture instead of its face.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.botPictures)
        }
        Section {
            Picker("Return key", selection: $settings.returnSends) {
                Text("New line").tag(false)
                Text("Sends").tag(true)
            }
            .pickerStyle(.menu)
            .settingRow(.returnKey)
        } header: {
            Text("Writing")
        } footer: {
            settings.returnSends
                ? Text("Return sends the message. On a keyboard, Shift-Return starts a new line; for a long message, the field's editor button opens a page where Return always does.")
                : Text("Return starts a new line, and the Send button sends. On a keyboard, ⌘Return sends.")
        }
    }
}

/// The first screen's Connection group: which Hermes server and profile Redde talks to (hidden on
/// the OpenAI-compatible connection), since they decide whose sessions, skills and memory
/// everything below shows, and the Connection page, its row saying which connection is in use.
/// The model rows follow it (`ModelSettings`).
struct ConnectionGroup: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            if settings.transport != .chatCompletions {
                NavigationLink { ServersView() } label: {
                    LabeledContent {
                        Text(settings.activeServer?.title ?? "").foregroundStyle(.secondary).lineLimit(1)
                    } label: {
                        Label("Server", systemImage: "server.rack")
                    }
                }
                .settingRow(.server)
                if settings.transport.isHermes {
                    NavigationLink { ProfilePickerView() } label: {
                        LabeledContent {
                            Text(settings.profileName ?? String(localized: "Default", comment: "The Hermes server's main profile")).foregroundStyle(.secondary).lineLimit(1)
                        } label: {
                            Label("Profile", systemImage: "person.2")
                        }
                    }
                    .settingRow(.profile)
                }
            }
            NavigationLink(value: SettingsPage.connection) {
                LabeledContent {
                    Text(settings.transport.name).foregroundStyle(.secondary).lineLimit(1)
                } label: {
                    Label(SettingsPage.connection.title, systemImage: SettingsPage.connection.symbol)
                }
            }
        } header: {
            Text("Connection", comment: "Settings: header of the group of the server, the profile, the connection and the model")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if settings.transport == .acp {
                    Text("The computer Redde reaches the agent on, through the Redde bridge. Chats are the agent's own: it keeps them, and they show on every device.",
                         comment: "Settings: footer of the ACP agent's server section")
                } else if settings.transport != .chatCompletions {
                    Text(String(localized: "The server and agent profile Redde talks to. Chats, skills, tools, cron jobs and memory all follow them.")
                         + (BotDirectory.reachable(settings)
                            ? " " + String(localized: "Bots are your other profiles, as Hermes Desktop shows them: each has one chat of its own, listed under Bots once the server has more than one profile.")
                                + (settings.transport == .hermesSessions ? " " + String(localized: "On the Hermes API they go by the Dashboard's login.") : "")
                            : ""))
                }
                // Kept in sight while the server is used with no sign-in (asked 2026-10-30): here
                // and on the Connection page.
                if settings.serveOpenAccess, settings.serveUsername.isEmpty, !settings.serveURL.isEmpty {
                    Label(DashboardFormMode.openWarning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

/// The first screen's Your Agent group: what the agent knows and does, Redde's plugin on the
/// server, and what of this device it may use (Email, Phone Tools and Calendars were rows of
/// Settings → Agent, and Location of Your Day, until 2026-11-15).
struct AgentGroup: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            ForEach(SettingsPage.agentPages) { page in
                NavigationLink(value: page) {
                    switch page {
                    case .phoneTools:
                        LabeledContent {
                            settings.phoneTools.on ? Text("On") : Text("Off")
                        } label: {
                            Label(page.title, systemImage: page.symbol)
                        }
                    case .calendars:
                        LabeledContent {
                            (settings.agendaCalendars.isEmpty ? Text("All") : Text(settings.agendaCalendars.joined(separator: ", "))).lineLimit(1)
                        } label: {
                            Label(page.title, systemImage: page.symbol)
                        }
                    default:
                        Label(page.title, systemImage: page.symbol)
                    }
                }
                // A row of its own, not inside Agent (asked 2026-10-23): it is on the server, and
                // much of Redde comes through it.
                if page == .agent {
                    ReddePluginLink().settingRow(.plugin)
                }
            }
        } header: {
            Text("Your Agent", comment: "Settings: header of the group of the agent's pages (Agent, Redde Plugin, Your Day, Email, Phone Tools, Calendars, Location)")
        }
    }
}

/// Which connection Redde uses, grouped by what it reaches: Hermes, other agents, a model
/// directly. A section per group, each row a choice with a checkmark (an inline picker draws its
/// sections' headers as rows).
struct TransportPicker: View {
    @Binding var selection: Transport
    /// Over the first group, on the setup screen.
    var question: LocalizedStringKey?

    var body: some View {
        ForEach(Transport.Kind.allCases) { kind in
            Section {
                ForEach(kind.transports) { transport in
                    Button { selection = transport } label: {
                        HStack {
                            Text(transport.shortLabel).foregroundStyle(Color.primary)
                            Spacer()
                            if transport == selection { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityAddTraits(transport == selection ? .isSelected : [])
                }
            } header: {
                VStack(alignment: .leading, spacing: 10) {
                    if let question, kind == Transport.Kind.allCases.first { Text(question) }
                    Label(kind.title, systemImage: kind.symbol)
                }
            }
        }
    }
}

struct TransportSettings: View {
    @Binding var showSetup: Bool
    @State private var settings = Settings.shared
    /// The server whose setup code is showing (the active one; its code carries the
    /// OpenAI-compatible endpoint too, so this is here for every connection).
    @State private var sharing: HermesServer?
    @Environment(Conversation.self) private var conversation: Conversation?

    var body: some View {
        // Another kind of connection on a server in use becomes a new server (`ServerSwitcher.choose`).
        TransportPicker(selection: Binding(get: { settings.transport },
                                           set: { ServerSwitcher.choose($0, conversation: conversation, settings: settings) }))
            .settingRow(.connectionKind)
        Section {
            Button("Set up connection…", systemImage: "network") { showSetup = true }
                .settingRow(.setUpConnection)
            Button("Set up another device…", systemImage: "qrcode") { sharing = settings.activeServer }
                .sheet(item: $sharing) { SetupCodeView(server: $0) }
                .settingRow(.setUpDevice)
        } footer: {
            // Kept in sight while the server is used with no sign-in (asked 2026-10-30).
            if settings.serveOpenAccess, settings.serveUsername.isEmpty, !settings.serveURL.isEmpty {
                Label(DashboardFormMode.openWarning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// The model and reasoning effort, per transport: the end of the first screen's Connection group.
struct ModelSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            NavigationLink {
                ModelPickerView(fromSettings: true)
            } label: {
                LabeledContent {
                    Text(modelSummary).foregroundStyle(.secondary).lineLimit(1)
                } label: {
                    Label("Model", systemImage: "cpu")
                }
            }
            .settingRow(.model)
            // Keys, endpoints, the default, fallback and helper models on the server (2026-11-11).
            if settings.transport.isHermes {
                NavigationLink {
                    ModelsProvidersView(profile: settings.profileName ?? "default", owner: settings.headerTitle)
                } label: {
                    Label("Models & Providers", systemImage: "square.stack.3d.up")
                }
                .settingRow(.modelsProviders)
            }
        } footer: {
            if settings.transport != .chatCompletions {
                Text("Each conversation has its own model, picked from its menu. Without one, it runs on the model your server is set to, or a bot's chat on the bot's own.",
                     comment: "Settings › Model: footer, now that each conversation has its own model")
            }
        }
    }

    private var modelSummary: String {
        let model = settings.transport == .chatCompletions ? settings.fastLaneModel
            : String(localized: "Per Conversation", comment: "Settings › Model: each conversation has its own model")
        let effort = settings.reasoningEffort.isEmpty ? "" : " · \(Settings.effortLabel(settings.reasoningEffort))"
        return model + effort
    }
}

/// Settings → Location → Current Location (`CurrentLocation`, asked 2026-10-30): the switch, and
/// under it, while on, what the agent hears, or that the device doesn't allow it, with the way to
/// Settings. Turning it on asks for the permission the first time.
struct CurrentLocationSection: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { Settings.shared.currentLocation }, set: { on in
                Settings.shared.currentLocation = on
                CurrentLocationService.shared.turned(on: on)
            })) {
                Label("Current Location", systemImage: "location")
            }
            .settingRow(.currentLocation)
            if Settings.shared.currentLocation { status }
        } footer: {
            Text("Only when you ask about places, directions, maps or the weather does your agent hear roughly where you are, the neighborhood and town. It goes to your own server and nowhere else.")
        }
        .id("currentLocation")
    }

    @ViewBuilder private var status: some View {
        let service = CurrentLocationService.shared
        Group {
            if service.refused {
                Button(String(localized: "Redde isn't allowed your location. Open Settings…",
                              comment: "Settings → Location → Current Location, when location is denied for Redde")) {
                    if let url = URL(string: Self.settingsLink) { openURL(url) }
                }
            } else if let kept = service.kept {
                let place = kept.words ?? String(format: "%.3f, %.3f", kept.latitude, kept.longitude)
                Label {
                    Text("Your agent hears “near \(place)”.", comment: "Settings → Location → Current Location: the place the agent is told, e.g. near Thornton Park, Orlando, FL")
                } icon: {
                    Image(systemName: "location.fill").foregroundStyle(.tint)
                }
                .foregroundStyle(.secondary)
            } else if service.allowed || service.finding {
                Label {
                    Text("Finding where you are…", comment: "Settings → Location → Current Location, while the first fix is found")
                } icon: {
                    ProgressView().controlSize(.small)
                }
                .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .onAppear { service.cameForward() }   // a fresh fix, if the last is a few minutes old
    }

    /// Location Services in the system's settings: the app's own page on the iPhone, the
    /// Location Services list on the Mac.
    private static var settingsLink: String {
        #if os(macOS)
        "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
        #else
        UIApplication.openSettingsURLString
        #endif
    }
}

/// Settings → Location → Leave-By Alerts (`LeaveBy`, asked 2026-10-30), and the Heads-Ups page under
/// Getting There: the switch; under it, while on, the way of getting about (`showsWay`) and the
/// next alert, or what the device doesn't allow, with the way to Settings. Turning it on asks for
/// what it needs (`LeaveByAlerts.turned`).
struct LeaveByAlertsSection: View {
    var showsWay = true
    @State private var mode = LeaveTime.mode()
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { Settings.shared.leaveByAlerts }, set: { on in
                Settings.shared.leaveByAlerts = on
                if on { Task { await LeaveByAlerts.shared.turned(on: true) } }
            })) {
                Label("Leave-By Alerts", systemImage: symbol)
            }
            .settingRow(.leaveBy)
            if Settings.shared.leaveByAlerts {
                if showsWay {
                    Picker("Getting There", selection: $mode) {
                        Text("By Car").tag(LeaveTime.Mode.driving)
                        Text("By Transit").tag(LeaveTime.Mode.transit)
                        Text("On Foot").tag(LeaveTime.Mode.walking)
                        Text("Don't Work It Out").tag(LeaveTime.Mode.off)
                    }
                    .onChange(of: mode) { _, mode in
                        LeaveTime.setMode(mode)
                        LeaveByAlerts.shared.wayChanged()
                    }
                }
                status
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Redde looks at your calendar and Apple Maps on this device and tells you when to leave, a few minutes early. Only events with a street address.")
                // The traffic re-check (`LeaveCheck`, asked 2026-10-30): woken by the paired Hermes.
                if Settings.shared.leaveByAlerts {
                    Text("With your Hermes's Redde plugin 1.11 and the Dashboard login, traffic is checked again 20 minutes before you leave.",
                         comment: "Settings → Leave-By Alerts footer: the paired Hermes wakes this device to check the traffic again")
                }
            }
        }
        .id("leaveByAlerts")
        .onAppear { mode = LeaveTime.mode() }   // (the Heads-Ups page's picker may have changed it)
        .task { await LeaveByAlerts.shared.check() }
    }

    private var symbol: String {
        switch mode {
        case .transit: "tram"
        case .walking: "figure.walk"
        default: "car"
        }
    }

    @ViewBuilder private var status: some View {
        let alerts = LeaveByAlerts.shared
        Group {
            if !alerts.missing.isEmpty {
                Button(String(localized: "Redde needs access to \(missing(alerts.missing)). Open Settings…",
                              comment: "Settings → Leave-By Alerts, when a permission is denied: e.g. Calendars and Location")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else if mode == .off {
                Text("No alerts while Getting There is set to Don't Work It Out.", comment: "Settings → Leave-By Alerts, with the way of getting about set to none")
            } else if let next = alerts.next {
                Label {
                    Text("Next: \(next.title), leave by \(Self.when(next.leave))", comment: "Settings → Leave-By Alerts: the next alert, e.g. Next: Dentist, leave by 2:05 PM")
                } icon: {
                    Image(systemName: "clock").foregroundStyle(.tint)
                }
            } else if alerts.working {
                Label {
                    Text("Working out when to leave…", comment: "Settings → Leave-By Alerts, while the calendar and Apple Maps are looked at")
                } icon: {
                    ProgressView().controlSize(.small)
                }
            } else {
                Text("Nothing with a street address on your calendar in the next day and a half.", comment: "Settings → Leave-By Alerts, with no event to leave for")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    /// "Calendars, Location and Notifications", as the device's own settings name them.
    private func missing(_ missing: Set<LeaveByAlerts.Missing>) -> String {
        let names = [(LeaveByAlerts.Missing.calendar, String(localized: "Calendars")),
                     (.location, String(localized: "Location", comment: "The location permission, as the device's settings name it")),
                     (.notifications, String(localized: "Notifications"))]
        return ListFormatter.localizedString(byJoining: names.filter { missing.contains($0.0) }.map(\.1))
    }

    /// A time today ("2:05 PM"), or with its day ("Sat 8:10 AM").
    private static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

/// Skills, tools and the agent's context and memory files. All live on the gateway.
struct AgentSettings<Details: View>: View {
    /// An API key or a Dashboard login is stored.
    let canReachGateway: Bool
    /// The file editors need the Dashboard login specifically: the Hermes API server has no
    /// file endpoints (its capabilities report memory_write_api: false).
    let canEditFiles: Bool
    /// Where the Dashboard login is entered, linked from the locked file sections.
    @ViewBuilder let connectionDetails: () -> Details

    var body: some View {
        Section {
            NavigationLink { SkillsView() } label: { Label("Skills", systemImage: "sparkles") }
                .disabled(!canReachGateway)
                .settingRow(.skills)
        } footer: {
            Text("What Redde knows how to do. Create and edit from here; changes are live on the next turn.")
        }

        Section {
            NavigationLink { ToolsView() } label: { Label("Tools", systemImage: "wrench.and.screwdriver") }
                .disabled(!canReachGateway)
                .settingRow(.tools)
        } footer: {
            Text("Toolsets enabled on the gateway. Read through the Hermes API key or the Hermes Dashboard login, whichever is set.")
        }

        Section {
            NavigationLink { PluginsView(profile: nil, owner: String(localized: "Your agent")) } label: { Label("Plugins", systemImage: "puzzlepiece.extension") }
                .disabled(!canEditFiles)
                .settingRow(.plugins)
        } footer: {
            canEditFiles ? Text("Find and install Hermes plugins from Nous Research's catalog, and switch them on and off.") : Text("Find and install Hermes plugins: needs the Hermes Dashboard login.")
        }

        Section {
            NavigationLink { KeyRequestsView() } label: { Label("Keys Asked For", systemImage: "key") }
                .settingRow(.keysAskedFor)
        } footer: {
            Text("When an agent needs a key, it asks here, not in a chat. What you paste goes sealed straight into that profile's .env on your Hermes.")
        }

        // The day's jobs, goals, watches and approvals: Settings → Your Day (`YourDaySettings`).
        // Email, Phone Tools and Calendars: pages of their own on the first screen; cards, maps
        // and units in replies: Settings → Replies & Writing (2026-11-15).

        Section {
            if !canEditFiles { filesLocked }
            NavigationLink {
                ContextFileEditorView(title: "SOUL.md", file: "SOUL.md",
                                      purpose: String(localized: "The agent's persona: who Redde is, how it speaks, what it values."))
            } label: { Label("SOUL.md", systemImage: "person.text.rectangle") }
            .disabled(!canEditFiles)
            .settingRow(.soul)
            NavigationLink {
                ContextFileEditorView(title: "ENVIRONMENT.md", file: "ENVIRONMENT.md",
                                      purpose: String(localized: "Standing facts about your setup: machines, services, names, conventions."))
            } label: { Label("ENVIRONMENT.md", systemImage: "server.rack") }
            .disabled(!canEditFiles)
            .settingRow(.environment)
        } header: {
            Text("Context files")
        } footer: {
            if canEditFiles { Text("Edited in place on the Hermes host through the Hermes Dashboard.") }
        }
        .id("agentFiles")

        Section {
            // What it remembers, entry by entry (2.4); MEMORY.md and USER.md themselves are under it.
            NavigationLink { MemoryView() } label: { Label("What Your Agent Remembers", systemImage: "brain.head.profile") }
                .settingRow(.memory)
        } header: {
            Text("Memory")
        } footer: {
            canEditFiles
                ? Text("What your agent carries into every conversation, from when you say “remember that…”. Correct or prune it here; the files themselves are at the bottom.", comment: "Settings › Agent › Memory: footer")
                : Text("What your agent carries into every conversation, from when you say “remember that…”. Like the context files, it needs the Hermes Dashboard login.", comment: "Settings › Agent › Memory: footer without the Dashboard login")
        }
        .disabled(!canEditFiles)

        Section {
            NavigationLink { FilesView() } label: { Label("Files", systemImage: "folder") }
                .disabled(!canBrowseFiles)
                .settingRow(.files)
        } footer: {
            canBrowseFiles
                ? Text("The folders on the Hermes host: look at files, change text ones, upload from this iPhone, make folders and delete.")
                : Text("The folders on the Hermes host: look at files, upload from this iPhone, make folders and delete. Needs the Hermes Dashboard login.")
        }

        #if os(iOS)
        Section {
            NavigationLink { TerminalSettingsView() } label: { Label("Terminal", systemImage: "apple.terminal") }
                .settingRow(.terminal)
        } footer: {
            Text("A shell on your Hermes server over SSH, signed in with a key made on this iPhone. Also in a chat's More menu, in the chat's folder.")
        }
        #endif

        // Usage and spend across every conversation (2.4): Hermes's analytics over the Dashboard
        // login (every bot), else the Hermes API's list of sessions.
        Section {
            NavigationLink { UsageView(model: UsageModel(source: .current(dashboard: canEditFiles))) } label: {
                Label("Usage", systemImage: "chart.bar")
            }
            .disabled(!canReachGateway)
            .settingRow(.usage)
        } footer: {
            canEditFiles
                ? Text("What your agents used and what it cost: by day, bot, model and conversation.")
                : Text("What your agent used and what it cost: by day, model and conversation. The Hermes Dashboard login adds every bot.")
        }

        Section {
            NavigationLink { GatewayView() } label: { Label("Gateway", systemImage: "gearshape.2") }
                .disabled(!canAdminister)
                .settingRow(.gateway)
        } footer: {
            canAdminister
                ? Text("The Hermes server itself: what it is connected to, its MCP servers and logs, and restarting or updating it.")
                : Text("The Hermes server itself: what it is connected to, its MCP servers and logs, and restarting or updating it. Needs the Hermes Dashboard login.")
        }
    }

    /// The Gateway screen is the Dashboard's own administration, so it takes that login.
    private var canAdminister: Bool {
        #if DEBUG
        if DevHooks.demoGateway { return true }
        #endif
        return canEditFiles
    }

    /// The file browser is the Dashboard's file manager, so it takes that login too.
    private var canBrowseFiles: Bool {
        #if DEBUG
        if DevHooks.demoFiles { return true }
        #endif
        return canEditFiles
    }

    /// Why the files are greyed out with only the Hermes API set up, and the way to fix it
    /// without switching connections.
    private var filesLocked: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Needs the Hermes Dashboard login", systemImage: "lock")
                .font(.subheadline.weight(.semibold))
            Text("The Hermes API can't read or edit files on your server. Keep using it for chat, and add your Dashboard login (from hermes serve) to unlock these files and your memory.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            NavigationLink { connectionDetails() } label: {
                Text("Add Dashboard login").font(.subheadline.weight(.medium))
            }
        }
        .padding(.vertical, 4)
    }
}

struct VoiceSettings: View {
    @State private var settings = Settings.shared
    /// Motion & Fitness has been refused for Redde: the nod switch went back off, and says why.
    @State private var motionRefused = false
    @Environment(\.openURL) private var openURL

    private var listeningLanguageName: String {
        SpeechLanguageView.name(settings.speechLanguage.isEmpty ? Locale.current.identifier(.bcp47) : settings.speechLanguage)
    }

    /// The footer's opening: what the chosen voice is, and where the reply's text goes for it.
    private var voiceFooter: String {
        switch settings.replyVoice {
        case .onDevice:
            String(localized: "Apple's on-device synthesizer. Zero network, fastest start.") + " "
                + String(localized: "“Voice for replies”: Match each reply picks a voice for the language each reply is written in, so a reply in Spanish gets a Spanish voice. Download more voices in the iPhone's Settings → Accessibility → Read & Speak → Voices.") + " "
        case .kokoro:
            String(localized: "Streams audio from a Kokoro-compatible TTS server and starts playing before the sentence finishes. Falls back to the on-device voice if the server is unreachable.") + " "
                + String(localized: "Any other speech server that answers OpenAI's /v1/audio/speech works too: give the model it wants, and type a voice it has if it doesn't list them.") + " "
                + String(localized: "“Voice for replies”: Match each reply picks a voice for the language each reply is written in, so a reply in Spanish gets a Spanish voice (the built-in one when Kokoro has none for it).") + " "
        case .elevenLabs:
            String(localized: "ElevenLabs reads replies out on your own key, the one live calls with ElevenLabs use, starting before the sentence is finished, in any language. Each bot reads in an ElevenLabs voice of its own (Edit Bot → Voice), in group chats too. The reply's text goes from your iPhone to ElevenLabs, which bills your account by the character. ElevenLabs takes speeds from 0.7× to 1.2×. Falls back to the on-device voice without a key or a connection; the watch reads with its own.") + " "
        case .hermes:
            String(localized: "Your Hermes reads replies out with the voice set under tts in its config.yaml (ElevenLabs, OpenAI, Gemini, a voice running on the server, and others), through the Dashboard connection. The phone needs no voice key and no second server. The reply's text goes from your Hermes to that provider; Hermes's default, Edge, is Microsoft's online voice. “Say a test sentence” shows which one speaks. Speed and language are Hermes's settings too. Falls back to the on-device voice when the Dashboard can't speak.") + " "
        }
    }

    /// Wake Phrase's row: off, the one phrase, or how many.
    private var wakeSummary: String {
        let targets = settings.wakeListening ? settings.wakeTargets : []
        return targets.isEmpty ? String(localized: "Off") : targets.count == 1 ? targets[0].phrase : String(localized: "\(targets.count) phrases")
    }

    /// Voice mode as it is set: Redde's own, or a call.
    static func modeName(_ engine: LiveEngine?) -> String { engine.map(\.callName) ?? String(localized: "Listen and read aloud") }

    /// Two choices, kept apart (2026-10-26: "Conversation can be set to Redde, but the next down is
    /// kokoro, hermes, elevenlabs"): who holds voice mode, and which voice reads replies aloud.
    var body: some View {
        Section {
            NavigationLink {
                LiveVoiceSettings()
            } label: {
                LabeledContent("Voice mode") {
                    Text(Self.modeName(settings.voiceEngine.live)).lineLimit(1)
                }
            }
            .settingRow(.voiceMode)
        } header: {
            Text("Voice mode")
        } footer: {
            Text(settings.voiceEngine.live.map { $0 == .local
                    ? String(localized: "Voice mode is a local call: your iPhone hears you, your agent answers, and the reading voice below says it. Bots can have their own (Edit Bot → Voice).")
                    : String(localized: "Voice mode is a \($0.name) call: \($0.company)'s voice talks and listens at once, and hands anything real to your agent. Bots can have their own (Edit Bot → Voice).") }
                 ?? String(localized: "Your iPhone listens, your agent answers, and the reading voice below reads the answer out. Or make voice mode a live call with GPT-Live, Gemini Live, Grok Voice or ElevenLabs. Bots can have their own (Edit Bot → Voice)."))
        }
        // Next to voice mode, as answering one is a call with your agent (under Notifications
        // until 2026-11-15). A Mac has no CallKit.
        #if os(iOS)
        Section {
            NavigationLink { AgentCallsSettingsView() } label: {
                LabeledContent("Calls from Agents", value: settings.agentCalls ? String(localized: "On") : String(localized: "Off"))
            }
            .settingRow(.agentCalls)
        } footer: {
            Text(String(localized: "An agent you allow rings this device like a phone call when something shouldn't wait.", comment: "Footer under Calls from Agents, in Settings › Voice (an iPhone or an iPad)"))
        }
        #endif
        Section {
            Picker("Reading voice", selection: $settings.replyVoice) {
                Text("On-device").tag(Settings.ReplyVoice.onDevice)
                Text("Kokoro").tag(Settings.ReplyVoice.kokoro)
                Text("Hermes").tag(Settings.ReplyVoice.hermes)
                Text("ElevenLabs").tag(Settings.ReplyVoice.elevenLabs)
            }
            .adaptiveSegmented()
            .settingRow(.readingVoice)
            if settings.replyVoice == .hermes {
                HermesVoiceRows()
            }
            if settings.replyVoice == .elevenLabs {
                ElevenLabsVoiceRows()
            }
            if settings.useKokoro {
                TextField("http://your-tts-server:8880", text: $settings.kokoroURL)
                    .urlFieldStyle()
                LabeledContent {
                    TextField(Settings.defaultSpeechModel, text: $settings.speechModel)
                        .multilineTextAlignment(.trailing)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } label: {
                    Text("Model")
                }
                NavigationLink {
                    KokoroVoicesView()
                } label: {
                    LabeledContent("Voice") {
                        Text(settings.kokoroVoice).font(.callout.monospaced()).lineLimit(1)
                    }
                }
            }
            // Hermes's voice is the one it is set up with: no language to match, no speed to send.
            // ElevenLabs' voices speak whatever language the reply is in.
            if settings.replyVoice != .hermes {
                if settings.replyVoice != .elevenLabs {
                    Picker("Voice for replies", selection: $settings.matchReplyLanguage) {
                        Text("Match each reply").tag(true)
                        (settings.useKokoro ? Text("Always your Kokoro voice") : Text("Always \(listeningLanguageName)")).tag(false)
                    }
                    .pickerStyle(.menu)
                    .settingRow(.voiceForReplies)
                }
                // Applies to Kokoro and the built-in fallback voice alike.
                VStack(alignment: .leading, spacing: 2) {
                    LabeledContent("Voice speed") {
                        Text(settings.voiceSpeed.formatted(.number.precision(.fractionLength(2))) + "×").monospacedDigit()
                    }
                    Slider(value: $settings.voiceSpeed, in: 0.5...2.0, step: 0.05)
                        .accessibilityLabel("Voice speed")
                }
                .settingRow(.voiceSpeed)
            }
            Toggle("Earpiece when raised to your ear", isOn: $settings.earpieceAtEar)
                .settingRow(.earpiece)
        } header: {
            Text("Reading voice")
        } footer: {
            Text(voiceFooter + String(localized: "It reads replies aloud in voice mode (when that isn't a call), in group chats, in the car and with Read aloud, each bot in a voice of its own unless it has its own reading voice (Edit Bot → Voice). “Earpiece” plays replies through the earpiece when the phone is at your ear, like a call; turn it off for hands-free use with the phone face down."))
        }
        Section {
            NavigationLink {
                SpeechLanguageView()
            } label: {
                LabeledContent("Listening language") {
                    Text(settings.speechLanguage.isEmpty ? String(localized: "iPhone's language") : SpeechLanguageView.name(settings.speechLanguage))
                        .lineLimit(1)
                }
            }
            .settingRow(.listeningLanguage)
            NavigationLink {
                ReplyLanguageView()
            } label: {
                LabeledContent("Reply language") {
                    Text(settings.replyLanguage.isEmpty ? String(localized: "Automatic") : ReplyLanguage.displayName(settings.replyLanguage))
                        .lineLimit(1)
                }
            }
            .settingRow(.replyLanguage)
            NavigationLink {
                SpokenPrefixesView()
            } label: {
                LabeledContent("Spoken prefixes") {
                    (settings.spokenPrefixes.isEmpty ? Text("Off") : Text("\(settings.spokenPrefixes.count)"))
                        .lineLimit(1)
                }
            }
            .settingRow(.spokenPrefixes)
            NavigationLink {
                WakePhraseSettings()
            } label: {
                LabeledContent("Wake phrase") {
                    Text(wakeSummary).lineLimit(1)
                }
            }
            .settingRow(.wakePhrase)
        } header: {
            Text("Listening")
        } footer: {
            Text("A spoken prefix is a word you choose at the start of what you say: it adds a text prefix, switches model or goes to a bot (“Opus, review this diff”). With a wake phrase on, say “Hey” and an agent's name while Redde is open.")
        }
        Section {
            Toggle("Start voice mode in hands-free", isOn: $settings.handsFreeByDefault)
                .settingRow(.handsFree)
            Picker("Talk over replies", selection: $settings.talkOver) {
                Text("Off").tag(Settings.TalkOver.off)
                Text("With headphones").tag(Settings.TalkOver.headphones)
                Text("Headphones and speaker").tag(Settings.TalkOver.everywhere)
            }
            .pickerStyle(.menu)
            .settingRow(.talkOver)
            if settings.talkOver != .off {
                Picker("Interrupt with", selection: $settings.interruption) {
                    Text("Anything you say").tag(Settings.Interruption.speech)
                    Text("Only “stop”").tag(Settings.Interruption.stopWord)
                }
                .pickerStyle(.menu)
                .settingRow(.interruptWith)
            }
            NavigationLink {
                StopPhrasesView()
            } label: {
                LabeledContent("Stop phrases") {
                    (settings.stopPhrases.isEmpty ? Text("Built-in") : Text("+\(settings.stopPhrases.count)"))
                        .lineLimit(1)
                }
            }
            .settingRow(.stopPhrases)
            Picker("Thinking sound", selection: Binding(
                get: { settings.thinkingSound },
                set: { choice in
                    settings.thinkingSound = choice
                    // Heard as it is chosen, like a ringtone.
                    if choice != .off { ThinkingSoundPlayer.shared.preview() }
                })) {
                Text("Off").tag(Settings.ThinkingSound.off)
                Text("In the car").tag(Settings.ThinkingSound.car)
                Text("Always").tag(Settings.ThinkingSound.always)
            }
            .pickerStyle(.menu)
            .settingRow(.thinkingSound)
            Toggle("New conversation in voice mode", isOn: $settings.newConversationForVoice)
                .settingRow(.newVoiceConversation)
        } header: {
            Text("Talking")
        } footer: {
            Text("“Talk over replies” lets you interrupt a spoken reply by speaking: the reply stops and what you say is your next message. With headphones it costs nothing. On the phone's speaker Redde has to cancel its own echo for as long as it speaks, so replies play at call volume, quieter than usual; that is why the speaker is a separate choice. “Interrupt with” says what counts: anything you say, or only the word “stop”, for when other people are talking nearby. “Stop phrases” adds your own ways of ending a hands-free conversation to the built-in ones; with “Only “stop””, they end a reply as well. “New conversation in voice mode” starts a fresh conversation each time you come into voice mode from Siri, the Action button, a control or opening Redde; the Talk button in a chat carries that chat on.")
        }
        Section {
            Toggle("Answer requests by voice", isOn: $settings.answerRequestsByVoice)
                .settingRow(.answerByVoice)
            if settings.answerRequestsByVoice, HeadGestures.isAvailable {
                Toggle("Nod or shake to answer", isOn: Binding(
                    get: { settings.answerRequestsByNod },
                    set: { on in
                        settings.answerRequestsByNod = on
                        motionRefused = false
                        guard on else { return }
                        // iOS asks for Motion & Fitness here, not in the middle of a conversation.
                        Task {
                            guard await !HeadGestures.shared.askToSense() else { return }
                            settings.answerRequestsByNod = false
                            motionRefused = true
                        }
                    }))
                .settingRow(.nodToAnswer)
                if motionRefused {
                    Button("Allow Motion & Fitness for Redde…") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        } header: {
            Text("Requests by voice")
        } footer: {
            Text(String(localized: "In voice mode and in the car, Redde reads out a command that waits for your approval, or a question from your agent, and takes your spoken answer: “approve” or “deny”, or the answer to the question. Anyone in earshot can answer, and what the agent wants to run is said aloud, so it is off until you turn it on. Passwords and secrets are only ever asked for on the screen.")
                + (HeadGestures.isAvailable
                    ? " " + String(localized: "“Nod or shake to answer” adds your head, with AirPods that sense movement (AirPods Pro, AirPods Max, AirPods 3 or later): once the request has been read out, nod a couple of times to approve, or shake your head to deny. iOS asks for Motion & Fitness when you turn it on; the movement is read on this device and kept nowhere.")
                    : ""))
        }
        // How voice mode looks (on Settings → Appearance until 2026-11-15). The car's own
        // settings: Settings → CarPlay; where Redde opens: Settings → General.
        Section {
            VoiceOrbSettings()
                .settingRow(.voiceOrb)
        }
    }
}

/// Settings → General: where Redde opens (from Voice), Sync with iCloud, the lock, and erasing
/// everything, at the bottom (from the first screen, 2026-11-15).
struct GeneralSettings: View {
    /// Closes Settings after erasing (this page's own dismiss would only go back a page).
    let closeSettings: () -> Void
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            Picker("When Redde opens", selection: $settings.launchScreen) {
                Text("Last conversation").tag(Settings.LaunchScreen.conversation)
                // The iPad keeps the list beside the chat, so there's nothing extra to open.
                if UIDevice.current.userInterfaceIdiom != .pad || settings.launchScreen == .conversations {
                    Text("Conversations").tag(Settings.LaunchScreen.conversations)
                }
                Text("Voice").tag(Settings.LaunchScreen.voice)
            }
            .pickerStyle(.menu)
            .settingRow(.whenOpens)
            Toggle("Listen whenever Redde opens", isOn: $settings.listenOnOpen)
                .settingRow(.listenOnOpen)
        } header: {
            Text("When Redde opens")
        } footer: {
            Text("Where Redde starts: your last conversation, the conversation list, or voice mode. “Listen whenever Redde opens” starts the mic as well, so “Hey Siri, open Redde” goes straight to listening.")
        }
        if BotDirectory.available(settings) {
            Section {
                DefaultBotPicker()
                    .settingRow(.defaultBot)
            } footer: {
                Text("Redde opens in this bot's chat, and voice from Siri, the Action button, a control or the car goes to it. New Chat still starts a chat with the main agent.")
            }
        }
        ICloudSettings()
        LockSettings()
        ResetSettings(closeSettings: closeSettings)
    }
}

/// Settings → General → Default Bot (`DefaultBot`): None (where Redde was left), the main agent's
/// own Bot Chat, or one of the server's other bots. The roster as last read, read now when there is none; a pick no longer in it (gone from
/// the server, or not read yet) stays shown by its profile until another is picked.
struct DefaultBotPicker: View {
    @State private var settings = Settings.shared
    private var directory: BotDirectory { .shared }

    var body: some View {
        let bots = DefaultBot.choices(directory.bots(for: settings.connectionKey))
        let picked = settings.defaultBotHere
        Picker("Default bot", selection: Binding(get: { picked ?? "" }, set: { settings.defaultBotHere = $0 })) {
            Text("None").tag("")
            ForEach(bots, id: \.name) { bot in
                Text(bot.label(mainName: settings.headerTitle)).tag(bot.name)
            }
            if let picked, !bots.contains(where: { $0.name == picked }) {
                Text(picked).tag(picked)
            }
        }
        .pickerStyle(.menu)
        .task(id: settings.connectionKey) {
            guard directory.bots(for: settings.connectionKey).isEmpty else { return }
            if BotDirectory.apiOnly(settings) { await directory.refreshAPI(settings: settings) }
            else { _ = try? await directory.refresh(settings: settings) }
        }
    }
}

#if os(iOS)
/// Settings → CarPlay (2026-11-15), an iPhone's only: how the car's screens look (from
/// Appearance) and what Redde does in the car (from Voice).
struct CarPlaySettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            CarPlayCardSettings()
                .settingRow(.carPlayCards)
            CarPlayVoiceSettings()
                .settingRow(.carPlayVoice)
            // The Bots tab is there with Bots on the Dashboard (or the Hermes API through its login).
            if BotDirectory.available(settings) { CarPlayBotSettings().settingRow(.carPlayBots) }
        }
        Section {
            Toggle(isOn: $settings.stopAndSkipInCar) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stop and Skip in the car")
                    Text("While Redde speaks in the car, say “stop” to end the reply, or “skip” to jump to its end.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingRow(.stopAndSkip)
            Toggle("Short answers in the car", isOn: $settings.shortAnswersInCar)
                .settingRow(.shortAnswers)
        } header: {
            Text("In the car")
        } footer: {
            Text("“Stop and Skip in the car” listens for two words alone while Redde speaks: “stop”, which ends the reply as a stop phrase does, and “skip”, which jumps to its end (hands-free then listens for what's next). The car's speakers sit near its microphone, so it is off until you turn it on. “Short answers in the car”: a question asked by voice while your iPhone is connected to a car asks your agent for two or three sentences and to offer the rest; say “more” and it carries on. On the Hermes Dashboard connection the request is a line added to your message, which other apps on the same server will show.")
        }
    }
}
#endif

/// Settings → Notifications: what Redde tells you while you're elsewhere, and how. Under Voice
/// until 2026-10-26, when that page was split up ("there are a ton of voice settings now").
struct NotificationSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            Toggle("Alerts While Redde Is Open", isOn: Binding(
                get: { settings.notifyInBackground },
                set: { on in
                    if on { Task { settings.notifyInBackground = await Notifier.shared.requestAuthorization() } }
                    else { settings.notifyInBackground = false }
                }))
            .settingRow(.alertsWhileOpen)
            Toggle("Announce on AirPods", isOn: $settings.announceOnAirPods)
                .disabled(!settings.notifyInBackground)
                .settingRow(.announce)
            Toggle("Alert Sound", isOn: $settings.notificationSound)
                .settingRow(.alertSound)
        } header: {
            Text(String(localized: "Alerts", comment: "Section header in Settings › Notifications: notifications Redde and your Hermes send"))
        } footer: {
            Text("When an agent needs you or a reply finishes while you're in another app. Redde sends these itself, so they stop once it's closed. “Announce on AirPods” marks them time-sensitive, so Siri can read them aloud through AirPods (turn on Announce Notifications for Redde in the iPhone's Settings) and they reach you in a Focus. “Alert Sound” off makes every alert silent, your Hermes's too; they still appear.")
        }
        NotificationLevelsSection()
            .settingRow(.noteLevels)
        SummaryTimesSection()
            .settingRow(.summaryTimes)
        QuietHoursSection()
            .settingRow(.quietHours)
        Section {
            NavigationLink { PushSettingsView() } label: {
                LabeledContent("Alerts When Redde Is Closed", value: PushService.shared.pairings.contains(where: \.isPaired) ? String(localized: "On") : String(localized: "Off"))
            }
            .settingRow(.push)
        } footer: {
            Text(String(localized: "Your Hermes sends them instead once Redde is closed, to each iPhone, iPad and Mac you pair.", comment: "Footer under Alerts When Redde Is Closed, in Settings › Notifications"))
        }
        // Calls from Agents: Settings → Voice, beside voice mode (2026-11-15).
        // Two things on screen while a reply is worked on (2026-11-01: "a couple are very similar
        // wording"): Redde's Live Activity, and iOS's own "<agent> is working" card.
        Section {
            Toggle("Live Activities", isOn: $settings.showLiveActivity)
                .settingRow(.liveActivities)
            #if os(iOS)
            Toggle(String(localized: "“\(settings.headerTitle) Is Working” Card", comment: "Settings › Notifications: iOS's card while a reply streams in the background, with the agent's name"),
                   isOn: $settings.keepRepliesInBackground)
            .settingRow(.workingCard)
            #endif
        } header: {
            Text(String(localized: "While an Agent Works", comment: "Section header in Settings › Notifications: what shows on screen while a reply is worked on"))
        } footer: {
            #if os(iOS)
            Text(String(localized: "Live Activities show a reply being worked on on the Lock Screen and in the Dynamic Island. “\(settings.headerTitle) is working” is iOS's card that keeps a reply streaming while you're in another app; with it off, the reply finishes on your server and comes as an alert.", comment: "Footer under While an Agent Works, in Settings › Notifications (an iPhone or an iPad)"))
            #else
            Text("A reply being worked on shows on the Lock Screen and in the Dynamic Island.")
            #endif
        }
    }
}

/// Siri AI (iOS 27). Off by default because it is the one path where Apple's models, not
/// just your own servers, see what you ask. See README → "Siri AI".
@available(iOS 27.0, macOS 27.0, *)
struct SiriSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            Toggle("Let Siri use Redde", isOn: $settings.siriAIEnabled)
                .settingRow(.letSiri)
            if settings.siriAIEnabled {
                Toggle("Drafts in a new conversation", isOn: $settings.siriDraftsInNewConversation)
                    .settingRow(.siriDrafts)
            }
        } header: {
            Text("Siri")
        } footer: {
            Text(String(localized: "Lets Siri message \(settings.headerTitle) in your own words (“Hey Siri, ask \(settings.headerTitle) in Redde whether the backup ran”), read its replies, and find your conversations. Siri waits about 20 seconds and reads the reply; longer answers come back as a notification you can reply to by voice. Apple Intelligence processes what you say to Siri and can see Redde's recent conversations, so this is the one path where Apple, not only your own servers, handles your requests. Turning it off removes Redde from Spotlight. With App Lock on, only conversation titles are searchable. “Hey Siri, ask Redde” (open and listen) works either way.")
                 + (settings.siriAIEnabled
                    ? " " + String(localized: "A message Siri drafts for you waits in the message field of the conversation you have open, or, with “Drafts in a new conversation”, of a new one.")
                    : ""))
        }
    }
}

struct MetricsSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            LabeledContent("Context window") {
                TextField("131072", value: $settings.contextWindow, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            .settingRow(.contextWindow)
        } header: {
            Text("Metrics")
        } footer: {
            Text("Used for the “ctx %” figure when the backend can't report its window. A llama.cpp server reports it automatically.")
        }
    }
}

/// Sync with iCloud (`CloudSync`): this device's settings and servers, and the others'.
struct ICloudSettings: View {
    @State private var sync = CloudSync.shared

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { sync.phase == .on || sync.phase == .looking },
                set: { on in
                    if on { Task { await sync.turnOn() } } else { sync.turnOff() }
                })) {
                HStack {
                    Text("Sync with iCloud")
                    if sync.phase == .looking { ProgressView().controlSize(.small) }
                }
            }
            .disabled(sync.phase == .looking)
            .settingRow(.icloud)
            // The same look everywhere, or each device its own (asked 2026-11-25).
            if sync.phase == .on {
                Toggle(isOn: $sync.syncsLook) {
                    Text("Sync Appearance", comment: "Settings › iCloud: the switch that gives every device the same theme, colors and text size")
                }
                .accessibilityIdentifier("icloud-sync-appearance")
                .settingRow(.syncAppearance)
            }
        } header: {
            Text("iCloud")
        } footer: {
            switch sync.phase {
            case .noAccount:
                Text("Sign in to iCloud in the Settings app first, with iCloud Drive on.")
                    .foregroundStyle(.orange)
            case .looking:
                Text("Looking in iCloud for what your other devices put there…")
            default:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your servers with their keys and passwords, and your settings, on every iPhone, iPad and Mac signed in to your Apple Account. Keys and passwords go through iCloud Keychain, end-to-end encrypted. Which server and profile each device is on, App Lock, Siri, Phone tools, notifications and browser sign-ins stay on each device. Turn it on first where your settings are as you want them.")
                    if sync.phase == .on {
                        Text("With Sync Appearance off, this device keeps its own theme, colors, font and text size. Turned back on, it takes the look your other devices share.",
                             comment: "Settings › iCloud: under the Sync Appearance switch")
                    }
                }
            }
        }
        .id("icloud")
    }
}

struct LockSettings: View {
    @State private var settings = Settings.shared

    var body: some View {
        Section {
            Toggle("Require \(AppLock.biometryName)", isOn: Binding(
                get: { settings.requireBiometrics },
                set: { on in
                    if on { Task { settings.requireBiometrics = await AppLock.shared.enable() } }
                    else { settings.requireBiometrics = false }
                }))
            // The banner's Reply action follows the lock: registered again when it changes.
            .onChange(of: settings.requireBiometrics) { Notifier.shared.registerCategories() }
            .settingRow(.appLock)
            if settings.requireBiometrics {
                Picker("Lock after", selection: $settings.lockGraceSeconds) {
                    Text("Immediately").tag(0.0)
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("15 minutes").tag(900.0)
                    Text("1 hour").tag(3600.0)
                }
                .settingRow(.lockAfter)
            }
        } header: {
            Text("Lock")
        } footer: {
            settings.requireBiometrics
                ? Text("Redde locks when it's been in the background longer than this. The device passcode works as a fallback. Background Shortcuts runs aren't gated.")
                : Text("Gate the app behind \(AppLock.biometryName). The phone holds the Hermes API key and the dashboard password.")
        }
    }
}

struct AboutSettings: View {
    @State private var copiedVersion = false

    var body: some View {
        Section("Privacy invariant") {
            Text("On-device speech recognition and synthesis. No analytics. Every request goes only to the servers you configured. The exceptions are opt-in: with “Let Siri use Redde” on, Apple Intelligence handles what you say to Siri; with a Hermes paired under “Alerts When Redde Is Closed”, its notifications pass through Goosehouse's relay, encrypted; and with “Sync with iCloud” on, your settings and servers are kept in your own iCloud, their keys and passwords in iCloud Keychain, end-to-end encrypted.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        Section {
            // Tips are App Store purchases: the Mac copy downloaded from GitHub (built with the
            // DIRECT_DOWNLOAD compilation condition) has no App Store to buy them through.
            #if !DIRECT_DOWNLOAD
            NavigationLink { TipJarView() } label: { Label("Support Redde", systemImage: "heart") }
                .settingRow(.supportRedde)
            #endif
            Link(destination: URL(string: "https://apps.apple.com/app/id6810900557?action=write-review")!) {
                Label("Rate Redde on the App Store", systemImage: "star")
            }
            .settingRow(.rateRedde)
            if let release = WhatsNew.highlights(of: WhatsNew.currentVersion) {
                NavigationLink("What's New in Redde") { WhatsNewView(release: release) }
                    .settingRow(.whatsNew)
            }
            NavigationLink("Acknowledgements") { AcknowledgementsView() }
                .settingRow(.acknowledgements)
            NavigationLink { DiagnosticsView() } label: { Label("Report a Problem", systemImage: "ladybug") }
                .accessibilityIdentifier("about.report")
                .settingRow(.reportProblem)
            Button {
                UIPasteboard.general.string = SettingsView.versionLine
                copiedVersion = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copiedVersion = false }
            } label: {
                LabeledContent("Version") {
                    Text(copiedVersion ? String(localized: "Copied") : SettingsView.versionLine).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies the version for a bug report")
            .settingRow(.version)
        }
    }
}

/// Back to a fresh install: conversations, attachments, credentials, settings, widget data. At the
/// bottom of Settings → General; Settings closes once it's done.
struct ResetSettings: View {
    /// Closes Settings, from the page this is on.
    let closeSettings: () -> Void
    @Environment(Conversation.self) private var conversation
    @State private var confirming = false

    var body: some View {
        Section {
            Button("Erase everything…", role: .destructive) { confirming = true }
                .settingRow(.erase)
        } footer: {
            Text("Deletes every conversation and attachment on this device, forgets all servers, keys and passwords, and returns the settings to their defaults. Nothing on your servers is touched, and Sync with iCloud turns off first, so your other devices keep theirs.")
        }
        .confirmationDialog("Erase everything on this device?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { eraseEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Conversations, attachments, credentials and settings. This can't be undone.")
        }
    }

    private func eraseEverything() {
        // First, so what is in iCloud stays for the other devices: only this device's copies go.
        CloudSync.shared.turnOff()
        HermesServeClient.shared.disconnect()
        // Dashboard logins (every server's), which disconnect() leaves in the cookie store.
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        conversation.eraseAll()
        AttachmentFiles.deleteAll()
        WebBlockHeights.clear()
        LinkPreviews.shared.clear()
        ProductImages.shared.clear()
        // Every server's secrets and every profile key; only the push registration secret stays.
        for account in Keychain.allAccounts() where account != Keychain.Item.pushRegisterSecret.rawValue {
            Keychain.delete(account: account)
        }
        KnownHosts.forgetAll()
        TerminalAccount.forgetAll()
        WidgetSnapshot.clear()
        NeedsYou.clear()
        ChatBackground.shared.remove()
        ContextReading.clear()
        AgentBoard.clear()
        WidgetCenter.shared.reloadAllTimelines()
        Notifier.shared.clearDelivered()
        Settings.shared.reset()
        closeSettings()
    }
}

/// A tiny two-bubble preview of a theme's palette.
/// The label of a collapsed settings group: its name, and the current choice on the trailing side.
struct DisclosureSummary<Value: View>: View {
    let title: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.primary)
            Spacer()
            value.foregroundStyle(.secondary)
        }
    }
}

struct ThemeSwatch: View {
    let theme: ResolvedTheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(theme.pageColor)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(theme.surfaceColor).frame(width: 26, height: 8)
                Capsule().fill(theme.userBubble).frame(width: 20, height: 8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(7)
        }
        .frame(width: 52, height: 40)
    }
}

/// Settings → Notifications → How Notifications Come (`NoteLevels`, 2026-11-27: "so many infact that
/// I stopped reviewing them all"): a level for each kind, synced with iCloud.
struct NotificationLevelsSection: View {
    @State private var settings = Settings.shared

    private var levels: NoteLevels { NoteLevels(text: settings.noteLevels) }

    var body: some View {
        Section {
            ForEach(NoteGroup.allCases, id: \.self) { group in
                Picker(selection: Binding(get: { levels.level(group) }, set: { picked in
                    var changed = levels
                    changed.chosen[group.rawValue] = picked
                    settings.noteLevels = changed.text
                })) {
                    ForEach(group.levels, id: \.self) { level in
                        Text(level.name).tag(level)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name)
                        Text(group.about)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("level-\(group.rawValue)")
            }
        } header: {
            Text(String(localized: "How Notifications Come", comment: "Settings › Notifications: section header, a level for each kind of notification"))
        } footer: {
            Text(String(localized: "A watch makes a sound only for a find it marks urgent. What's In the Summary arrives without a sound or a banner, into the list, and is told of together at the summary times.",
                        comment: "Settings › Notifications › How Notifications Come: footer"))
        }
    }
}

/// Settings → Notifications → Summary Times (`NoteLevels.summaries`).
struct SummaryTimesSection: View {
    @State private var settings = Settings.shared

    private var levels: NoteLevels { NoteLevels(text: settings.noteLevels) }

    var body: some View {
        Section {
            ForEach(Array(levels.times.enumerated()), id: \.offset) { index, _ in
                DatePicker(String(localized: "Summary \(index + 1)", comment: "Settings › Notifications › Summary Times: one of the times, e.g. Summary 2"),
                           selection: time(index), displayedComponents: .hourAndMinute)
            }
            .onDelete { gone in
                var changed = levels
                var times = changed.times
                guard times.count > 1 else { return }
                times.remove(atOffsets: gone)
                changed.summaries = times
                settings.noteLevels = changed.text
            }
            if levels.times.count < NoteLevels.mostTimes {
                Button(String(localized: "Add a Summary Time", comment: "Settings › Notifications › Summary Times: a button")) {
                    var changed = levels
                    let last = changed.times.last ?? 12 * 60
                    changed.summaries = changed.times + [min(last + 3 * 60, 23 * 60)]
                    settings.noteLevels = changed.text
                }
            }
        } header: {
            Text(String(localized: "Summary Times", comment: "Settings › Notifications: section header, when the summary of what waited comes"))
        } footer: {
            Text(String(localized: "At each time, one notification says what waited for it, if anything did. One that falls in your quiet hours comes when they end. Swipe a time to take it away.",
                        comment: "Settings › Notifications › Summary Times: footer"))
        }
    }

    private func time(_ index: Int) -> Binding<Date> {
        Binding(get: {
            let minutes = levels.times.indices.contains(index) ? levels.times[index] : 12 * 60
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        }, set: { date in
            var changed = levels
            var times = changed.times
            guard times.indices.contains(index) else { return }
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            times[index] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            changed.summaries = times
            settings.noteLevels = changed.text
        })
    }
}

/// Settings → Notifications → Quiet Hours (`QuietHours`).
struct QuietHoursSection: View {
    @State private var quiet = QuietHours.load()

    var body: some View {
        Section {
            Toggle("Quiet Hours", isOn: Binding(get: { quiet.on }, set: { quiet.on = $0; quiet.save() }))
            if quiet.on {
                DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute)
                DatePicker("Until", selection: time(\.end), displayedComponents: .hourAndMinute)
            }
            Picker(selection: Binding(get: { quiet.perDay ?? 0 }, set: { quiet.perDay = $0 == 0 ? nil : $0; quiet.save() })) {
                Text("No Limit", comment: "Settings › Notifications › Quiet Hours › At Most a Day: no daily limit").tag(0)
                ForEach(QuietHours.limits, id: \.self) { n in
                    Text("\(n) a Day", comment: "Settings › Notifications › Quiet Hours › At Most a Day: a limit, e.g. 5 a Day").tag(n)
                }
            } label: {
                Text("At Most a Day", comment: "Settings › Notifications › Quiet Hours: how many notifications agents may send on their own each day")
            }
            .accessibilityIdentifier("quiet-per-day")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Between these times, what your agents send on their own (ideas, briefings and heads-ups, watches, scheduled answers) arrives without a sound or a banner, and one notification when the quiet ends says what came. Approvals, questions, replies you're waiting for and calls come through as always.")
                Text("Past the day's limit, the rest arrive quietly too, into the list.", comment: "Settings › Notifications › Quiet Hours: footer, what At Most a Day does")
            }
        }
    }

    private func time(_ part: WritableKeyPath<QuietHours, Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: quiet[keyPath: part] / 60, minute: quiet[keyPath: part] % 60, second: 0, of: .now) ?? .now
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            quiet[keyPath: part] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            quiet.save()
        })
    }
}

/// Settings › Replies & Writing: who may ask whom by @name, and whether the person says so first
/// (11-17, his ask: "control whether my hermes bots can talk to each other, then also if other
/// agents can"). Hermes Bots is Hermes's own setting too, written to each bot's profile.
struct AgentsTalkSection: View {
    @State private var settings = Settings.shared
    @State private var problem: String?
    @State private var saving = false

    @State private var waiting: String?

    /// The open Hermes's bots, when the Dashboard has them: Hermes Bots changes them too.
    private var hermesBots: [HermesBot] {
        guard settings.transport == .hermesServe, BotDirectory.available(settings) else { return [] }
        return BotDirectory.shared.bots(for: settings.connectionKey).filter { !$0.viaAPI }
    }

    var body: some View {
        Section {
            Toggle(String(localized: "Hermes Bots", comment: "Settings › Replies & Writing › Agents Talking to Each Other: a switch; your Hermes's bots may message each other"),
                   isOn: Binding(get: { settings.hermesBotsTalk }, set: { setHermesBots($0) }))
                .disabled(saving)
                .accessibilityIdentifier("hermes-bots-talk")
            Toggle(String(localized: "Other Agents", comment: "Settings › Replies & Writing › Agents Talking to Each Other: a switch; bridge agents and other servers' bots may ask and be asked by other agents"),
                   isOn: $settings.agentsAskEachOther)
                .accessibilityIdentifier("other-agents-talk")
            Toggle(String(localized: "Ask Me First", comment: "Settings › Replies & Writing › Agents Talking to Each Other: a switch; an agent's @mention of another waits for your OK"),
                   isOn: $settings.askBeforeAgentsAsk)
                .disabled(!settings.hermesBotsTalk && !settings.agentsAskEachOther)
                .accessibilityIdentifier("ask-before-agents-ask")
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.red)
            } else if let waiting {
                Text(waiting).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(String(localized: "Agents Talking to Each Other", comment: "Settings › Replies & Writing: section header"))
        } footer: {
            Text(String(localized: "Hermes Bots: your Hermes's bots messaging each other, in Hermes itself and by @name here. Other Agents: bridge agents like Claude Code and Codex, and other servers' bots. With Ask Me First, an agent that wants to ask another, by @name here or a Hermes bot handing it work, waits for you: Redde shows you what it would ask, and nothing is asked until you say so. For Hermes's bots this needs Redde's plugin 1.32 or later. Your own @mentions always ask.", comment: "Settings › Replies & Writing: footer under Agents Talking to Each Other"))
        }
        .task(id: settings.connectionKey) { await readHermes() }
    }

    /// Hermes's own setting, as its bots have it now: someone may have changed it on the server.
    private func readHermes() async {
        let profiles = hermesBots.map(\.name)
        guard !profiles.isEmpty, let on = await HermesServeClient.shared.botsMessageEachOther(profiles: profiles) else { return }
        if settings.hermesBotsTalk != on { settings.hermesBotsTalk = on }
    }

    private func setHermesBots(_ on: Bool) {
        let before = settings.hermesBotsTalk
        settings.hermesBotsTalk = on
        problem = nil
        waiting = nil
        let bots = hermesBots
        guard !bots.isEmpty else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let busy = try await HermesServeClient.shared.setBotsMessageEachOther(on, bots: bots)
                let names = busy.map { $0.label(mainName: settings.headerTitle) }
                if !names.isEmpty {
                    waiting = String(localized: "Changes after the reply they're writing: \(ListFormatter.localizedString(byJoining: names)).",
                                     comment: "Settings › Agents Talking to Each Other: bots in the middle of a reply when Hermes Bots changed, named")
                }
            } catch {
                settings.hermesBotsTalk = before
                problem = String(localized: "Hermes didn't take it: \(error.localizedDescription)", comment: "Settings › Agents Talking to Each Other: changing the Hermes bots' messaging failed")
            }
        }
    }
}
