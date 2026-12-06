import SwiftUI

/// The drawer's Today page (2026-11-13; a row of small tiles at the top of the classic list from
/// 2026-11-06 until that list was retired): the Inbox, the briefings not read yet and the goals
/// as tiles two to a row, each showing what it is (the unread count, a list's items, a goal's
/// ring, the next event). A tap opens what a tile is; a briefing's hold menu has Done, Later and Stop These Notifications.
/// Each kind still follows Settings → Chat List. The person's lists (2026-11-09, `TodayLists`) come right after
/// the Inbox, one tile each, and stay until a list is deleted. Up Next (2026-11-12, when turned
/// on) is the next event on the calendar. The tiles go in the order the person arranged them
/// (2026-11-12: Move Left / Right on a tile's hold menu, or Arrange Tiles…).
struct TodayStrip: View {
    let openGoal: (GoalReport) -> Void
    /// A row just under the three counts, before the tiles: the agents' ideas as one line
    /// (asked 2026-11-30).
    var belowCounts: AnyView? = nil
    @State private var mail = MailCenter.shared
    @State private var goals = GoalsInbox.shared
    @State private var briefings = BriefingsInbox.shared
    @State private var lists = TodayLists.shared
    @State private var upNext = CalendarUpNext.shared
    @State private var settings = Settings.shared
    @State private var arranging = false
    @Environment(\.openURL) private var openURL
    /// The page keeps a calendar tile beside the inbox (asked 2026-11-13) whether or not Up Next
    /// is on, until its hold menu hides it.
    @AppStorage(TodayStrip.calendarHiddenKey) private var calendarHiddenOnPage = false
    static let calendarHiddenKey = "today.page.calendarHidden"
    /// Calendar access given from the tile, so it changes at once even with nothing coming up.
    @State private var calendarGranted = false
    /// Once, when the calendar tile first comes to the page: forget where Up Next was placed in
    /// the strip, so the tile starts beside the inbox (`besideInbox`).
    @AppStorage("today.page.calendarBesideInbox") private var calendarMovedBesideInbox = false
    /// A briefing whose job's time is being changed (asked 2026-11-11).
    @State private var retiming: AgentBriefing?
    /// A briefing whose job is being changed: its time, what it asks, paused, or gone (asked 2026-12-05).
    @State private var editingJob: AgentBriefing?
    @Environment(\.theme) private var theme

    /// A tile, by its key (`TodayTile.key`), with what Arrange Tiles… calls it.
    private struct Entry: Identifiable {
        let key: String
        let name: String
        let symbol: String
        let view: AnyView
        var id: String { key }
    }

    var body: some View {
        let account = ChatListCard.inbox.isShown && mail.isSetUp ? mail.inbox : nil
        let deck = ChatListCard.briefings.isShown ? briefings.deck : []
        let goalList = ChatListCard.goals.isShown ? goals.onList : []
        let todayLists = ChatListCard.lists.isShown ? lists.lists : []
        let calendarTile = settings.todayUpNext || !calendarHiddenOnPage
        // The tile shows with nothing coming up too (and asks for the calendars).
        let event = calendarTile ? upNext.next : nil
        // The keys first, in the person's order, so each tile's menu knows where it stands.
        var natural: [String] = []
        if account != nil { natural.append("inbox") }
        if calendarTile { natural.append("upnext") }
        natural += todayLists.map { "list:" + $0.id } + deck.map { "brief:" + $0.jobKey } + goalList.map { "goal:" + $0.id }
        let keys = Self.besideInbox(Self.arranged(natural, order: settings.todayTileOrder), order: settings.todayTileOrder)
        var entries: [Entry] = []
        if calendarTile {
            entries.append(Entry(key: "upnext", name: String(localized: "Up Next", comment: "Today strip: the tile with the next event on the calendar"),
                                 symbol: "calendar", view: AnyView(calendarPageTile(event, keys: keys))))
        }
        if let account {
            entries.append(Entry(key: "inbox", name: String(localized: "Inbox", comment: "The chat list's row for email"),
                                 symbol: "envelope", view: AnyView(inboxTile(account, keys: keys))))
        }
        for list in todayLists {
            entries.append(Entry(key: "list:" + list.id, name: list.title, symbol: "checklist", view: AnyView(listTile(list, keys: keys))))
        }
        for briefing in deck {
            entries.append(Entry(key: "brief:" + briefing.jobKey, name: briefing.heading, symbol: briefing.symbol, view: AnyView(briefingTile(briefing, keys: keys))))
        }
        for goal in goalList {
            entries.append(Entry(key: "goal:" + goal.id, name: goal.title, symbol: "flag.checkered", view: AnyView(goalTile(goal, keys: keys))))
        }
        let byKey = Dictionary(entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = keys.compactMap { byKey[$0] }
        let todo = todayLists.reduce(0) { $0 + $1.open.count }
        return page(shown, todo: todo, unread: account?.unread ?? 0, briefs: deck.count)
    }

    /// The Today page: the day in its colour with three counts, the ideas line, then the tiles two
    /// to a row, the calendar's beside the inbox. Nothing scrolls sideways.
    @ViewBuilder
    private func page(_ shown: [Entry], todo: Int, unread: Int, briefs: Int) -> some View {
        let tone = DrawerTone(theme)
        Section {
            TodayPageHero(tone: tone, todo: todo, unread: unread, briefs: briefs)
                .todayPageRow(top: 4, bottom: 12)
                // On the one row, not the section: on the section every row brought its own copy.
                .sheet(item: $retiming) { BriefingTimeSheet(briefing: $0) }
                .sheet(item: $editingJob) { BriefingEditSheet(briefing: $0) }
                .sheet(isPresented: $arranging) {
                    ArrangeTilesSheet(tiles: shown.map { ($0.key, $0.name, $0.symbol) })
                }
                // The calendar tile's next event as the page opens; the chat list keeps it to
                // the minute from there.
                .task(id: calendarHiddenOnPage) {
                    guard !calendarHiddenOnPage else { return }
                    if !calendarMovedBesideInbox {
                        calendarMovedBesideInbox = true
                        settings.todayTileOrder.removeAll { $0 == "upnext" }
                    }
                    upNext.refresh()
                }
                // The Inbox tile's counts from the server, not as this device last saw them.
                .task { await mail.refreshStatusIfStale() }
            if let belowCounts { belowCounts }
            if !shown.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(shown, id: \.key) { $0.view }
                }
                .sensoryFeedback(.selection, trigger: settings.todayTileOrder)
                .todayPageRow(top: 0, bottom: 14)
            } else {
                TodayPageEmpty(tone: tone).todayPageRow(top: 0, bottom: 14)
            }
        }
    }

    /// Pull to refresh on the Today page: each tile's source asked again at once, the inbox's
    /// counts and the lists from the server, the calendar and the kept briefings and goals here.
    static func refresh() async {
        CalendarUpNext.shared.refresh()
        BriefingsInbox.shared.reload()
        async let goals = Goals.refresh()
        async let lists: Void = TodayLists.shared.refresh()
        if MailCenter.shared.isSetUp { await MailCenter.shared.refreshStatus() }
        _ = await goals
        await lists
    }

    @MainActor private static var lastForward: Date?

    /// Back in front: the goals and the inbox's counts as the server has them now, for what another
    /// device changed meanwhile (asked 2026-11-23: the iPad still showed a goal ended on the iPhone,
    /// and other mail counts). Before, both waited for the Goals or Mail page, or a pull here. (The
    /// lists are asked again by the chat list itself.) At most once a minute.
    static func cameForward() async {
        if let last = lastForward, last.timeIntervalSinceNow > -60 { return }
        lastForward = .now
        async let goals = Goals.refresh()
        if MailCenter.shared.isSetUp { await MailCenter.shared.refreshStatus() }
        _ = await goals
    }

    /// `keys` in the person's order: those they placed as they placed them, then the rest as the
    /// strip has them.
    static func arranged(_ keys: [String], order: [String]) -> [String] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let placed = keys.filter { rank[$0] != nil }.sorted { rank[$0]! < rank[$1]! }
        return placed + keys.filter { rank[$0] == nil }
    }

    /// The calendar tile right after the inbox until the person places it themselves (with the
    /// inbox placed, it would otherwise fall in after every placed tile).
    static func besideInbox(_ keys: [String], order: [String]) -> [String] {
        guard !order.contains("upnext"), let at = keys.firstIndex(of: "upnext"), keys.contains("inbox") else { return keys }
        var keys = keys
        keys.remove(at: at)
        keys.insert("upnext", at: keys.firstIndex(of: "inbox")! + 1)
        return keys
    }

    /// The order after a tile moves one place: what's shown, then what was kept for tiles that
    /// aren't (a briefing read today comes back where it was).
    static func moving(_ key: String, by step: Int, in keys: [String], order: [String]) -> [String] {
        var keys = keys
        guard let at = keys.firstIndex(of: key), keys.indices.contains(at + step) else { return order }
        keys.swapAt(at, at + step)
        return keys + order.filter { !keys.contains($0) }
    }

    // MARK: Tiles

    private func inboxTile(_ account: MailAccount, keys: [String]) -> some View {
        let important = account.count(.important), reply = account.count(.needsReply)
        let line = important == 0 && reply == 0
            ? String(localized: "Nothing needs you", comment: "The chat list's Inbox row: nothing important")
            : [important > 0 ? String(localized: "\(important) important", comment: "The chat list's Inbox row") : nil,
               reply > 0 ? String(localized: "\(reply) to answer", comment: "The chat list's Inbox row") : nil]
                .compactMap(\.self).joined(separator: " · ")
        let title = account.unread > 0 ? String(localized: "\(account.unread) new", comment: "Today strip: unread emails") : String(localized: "All read", comment: "Today strip: no unread email")
        var tile = TodayTile(key: "inbox", kind: Text("Inbox", comment: "The chat list's row for email"), symbol: "envelope.fill", tint: theme.accent, wash: theme.accent,
                             title: "", detail: line)
        tile.watermark = "envelope.fill"
        tile.feature = AnyView(TodayBigNumber(count: account.unread, label: account.unread > 0 ? String(localized: "Unread", comment: "A conversation not yet read; also the swipe action that marks it so") : title,
                                              tint: theme.accent, design: DrawerTone(theme).design))
        return tileButton(tile, keys: keys, open: { mail.showingInbox = true }) { TileColorMenu(key: tile.key) }
        .accessibilityHint(Text("Opens your email", comment: "VoiceOver hint: the chat list's Inbox row"))
    }

    private func listTile(_ list: TodayList, keys: [String]) -> some View {
        let open = list.open
        let kind = list.items.isEmpty ? Text("List", comment: "Today strip: a to-do list's tile, with nothing on it yet")
            : open.isEmpty ? Text("All done", comment: "Today strip: a to-do list with every item checked off")
            : list.kind == .watch ? Text("\(open.count) to watch", comment: "Today strip: how many films or series on a watch list aren't watched yet")
            : Text("\(open.count) to do", comment: "Today strip: how many items on a to-do list aren't checked off")
        let detail = open.isEmpty
            ? (list.items.isEmpty ? String(localized: "Nothing on it yet", comment: "Today strip: an empty to-do list") : "")
            : open.prefix(4).map(\.text).formatted(.list(type: .and, width: .narrow))
        // Its look (plugin 1.37): its colour, and its emoji before its name.
        let symbol = open.isEmpty && !list.items.isEmpty ? "checkmark.circle.fill" : (list.kind?.symbol ?? "checklist")
        var tile = TodayTile(key: "list:" + list.id, kind: kind, symbol: symbol, tint: list.color, wash: list.color,
                             title: [list.emoji, list.title].compactMap { $0 }.joined(separator: " "), detail: open.isEmpty ? detail : "")
        tile.watermark = list.kind?.symbol ?? "checklist"
        if !list.items.isEmpty { tile.feature = AnyView(TodayListItems(list: list)) }
        return tileButton(tile, keys: keys, open: { lists.shownID = list.id }) {
            if !list.finished.isEmpty {
                Button { lists.clearDone(in: list) } label: {
                    Label { Text("Clear Done", comment: "A to-do list: remove the items checked off") } icon: { Image(systemName: "checkmark.circle.badge.xmark") }
                }
            }
            Button(role: .destructive) { lists.delete(list) } label: {
                Label { Text("Delete List", comment: "A to-do list: delete the whole list") } icon: { Image(systemName: "trash") }
            }
            TileColorMenu(key: tile.key)
        }
        .accessibilityHint(Text("Opens the list", comment: "VoiceOver hint: a to-do list's tile on the chat list"))
    }

    private func briefingTile(_ briefing: AgentBriefing, keys: [String]) -> some View {
        let when = briefing.at.formatted(date: .omitted, time: .shortened)
        let detail: String = {
            if let day = briefing.dayBrief {
                return String(localized: "\(day.rows.count) events", comment: "Today strip: a daily brief's tile, how many events")
            }
            return briefing.plainText.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        }()
        var tile = TodayTile(key: "brief:" + briefing.jobKey, kind: Text(verbatim: when), symbol: briefing.failed ? "exclamationmark.triangle.fill" : briefing.symbol,
                             tint: briefing.failed ? .red : .yellow, wash: briefing.failed ? .red : .yellow, title: briefing.heading, detail: detail,
                             forecast: briefing.forecastPlace)
        tile.watermark = briefing.symbol
        if briefing.forecastPlace == nil, briefing.dayBrief == nil {
            // The briefing's opening lines.
            tile.detail = ""
            tile.feature = AnyView(Text(briefing.plainText.split(whereSeparator: \.isNewline).prefix(3).joined(separator: " "))
                .chatFont(.caption).foregroundStyle(.secondary).lineLimit(4))
        }
        return tileButton(tile, keys: keys, open: { briefings.show(briefing) }) {
            Button { briefings.markJobRead(briefing) } label: {
                Label { Text("Done") } icon: { Image(systemName: "checkmark") }
            }
            Button { briefings.later(briefing, until: Later.soon()) } label: {
                Label { Text("Later") } icon: { Image(systemName: "clock") }
            }
            if briefings.briefings.count > 1 {
                Button { briefings.showingAll = true } label: {
                    Label { Text("All Briefings") } icon: { Image(systemName: "list.bullet") }
                }
            }
            if briefing.job != nil {
                Button { retiming = briefing } label: {
                    Label { Text("Change Time…", comment: "A briefing's menu: pick when its job runs") } icon: { Image(systemName: "clock.arrow.circlepath") }
                }
                Button { editingJob = briefing } label: {
                    Label { Text("Edit Job…", comment: "A briefing's menu: change its scheduled job (when it runs, what it asks, pause it, delete it)") } icon: { Image(systemName: "slider.horizontal.3") }
                }
            }
            // As the deck's Don't Show (asked 2026-11-19): the job's runs stop coming, here and as
            // notifications; All Briefings › Hidden Jobs shows it again.
            Button(role: .destructive) { briefings.setNotice(.hidden, for: briefing) } label: {
                Label { Text("Stop These Notifications", comment: "A briefing's tile on Today, its hold menu: this job's runs stop coming (All Briefings › Hidden Jobs brings them back)") } icon: { Image(systemName: "bell.slash") }
            }
            TileColorMenu(key: tile.key)
        }
    }

    /// A tile that opens on a tap and holds up its own menu on a press. A menu button, not a
    /// context menu: the tiles are one row of the list, and a row keeps one context menu, so a
    /// press on any tile lifted the whole row (2026-11-11) and then, with a menu on each tile,
    /// brought up the first tile's menu whichever was pressed.
    private func tileButton<Items: View>(_ tile: TodayTile, keys: [String], open: @escaping () -> Void,
                                         @ViewBuilder menu: () -> Items) -> some View {
        Menu {
            menu()
            Section { arrangeItems(tile.key, keys: keys) }
        } label: { tile } primaryAction: { open() }
            .menuStyle(.button)
            .buttonStyle(.plain)
    }

    /// Moving a tile: a place left or right, or the whole row in a sheet.
    @ViewBuilder
    private func arrangeItems(_ key: String, keys: [String]) -> some View {
        if keys.count > 1 {
            if keys.first != key {
                Button { move(key, by: -1, in: keys) } label: {
                    Label { Text("Move Left", comment: "A Today tile's hold menu: swap it with the tile before it") } icon: { Image(systemName: "arrow.left") }
                }
            }
            if keys.last != key {
                Button { move(key, by: 1, in: keys) } label: {
                    Label { Text("Move Right", comment: "A Today tile's hold menu: swap it with the tile after it") } icon: { Image(systemName: "arrow.right") }
                }
            }
            Button { arranging = true } label: {
                Label { Text("Arrange Tiles…", comment: "A Today tile's hold menu: put the tiles in order in a list") } icon: { Image(systemName: "arrow.left.arrow.right") }
            }
        }
    }

    private func move(_ key: String, by step: Int, in keys: [String]) {
        withAnimation(.snappy) { settings.todayTileOrder = Self.moving(key, by: step, in: keys, order: settings.todayTileOrder) }
    }

    /// The Today page's calendar tile (asked 2026-11-13): the next event, its time large and how
    /// long until it; a tap opens Calendar there. Before Redde may read the calendars, a tap asks
    /// (or, once refused, opens Redde's settings).
    private func calendarPageTile(_ event: CalendarUpNext.Event?, keys: [String]) -> some View {
        TimelineView(.everyMinute) { context in
            let tile = calendarPageModel(event, now: context.date)
            tileButton(tile, keys: keys, open: { openCalendar(at: event) }) {
                Button {
                    settings.todayUpNext = false
                    calendarHiddenOnPage = true
                } label: {
                    Label { Text("Hide Up Next", comment: "The Up Next tile's hold menu: turn the tile off (Settings › Chat List turns it back on)") } icon: { Image(systemName: "eye.slash") }
                }
                TileColorMenu(key: tile.key)
            }
            .accessibilityHint(Text("Opens Calendar", comment: "VoiceOver hint: the Up Next tile on the chat list"))
        }
    }

    private func calendarPageModel(_ event: CalendarUpNext.Event?, now: Date) -> TodayTile {
        let tone = DrawerTone(theme)
        let color = event?.color ?? .red
        let on = event?.isOn(at: now) == true
        var tile = TodayTile(key: "upnext",
                             kind: event == nil ? Text("Calendar", comment: "An agenda card's title")
                                 : on ? Text("Now", comment: "A weather card's reading, and its first hour: now")
                                 : Text("Up Next", comment: "Today strip: the tile with the next event on the calendar"),
                             symbol: "calendar", tint: color, wash: color, title: "", detail: "")
        tile.watermark = "calendar"
        if let event {
            let place = event.location?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            tile.feature = AnyView(TodayCalendarFeature(event: event, place: place, now: now, tone: tone))
        } else {
            tile.feature = AnyView(TodayCalendarNothing(reads: calendarGranted || upNext.canRead, tone: tone))
        }
        return tile
    }

    private func openCalendar(at event: CalendarUpNext.Event?) {
        if let event {
            AgendaCard.calendarURL(at: event.start).map { openURL($0) }
        } else if upNext.canRead {
            AgendaCard.calendarURL(at: .now).map { openURL($0) }
        } else {
            Task {
                if await upNext.ask() {
                    calendarGranted = true
                    upNext.refresh()
                } else {
                    #if os(iOS)
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    #endif
                }
            }
        }
    }

    private func goalTile(_ goal: GoalReport, keys: [String]) -> some View {
        let face = DeckCard.face(profile: goal.profile)
        let color = BotAvatar.colors(of: face, theme: theme).deep
        var tile = TodayTile(key: "goal:" + goal.id, kind: goal.total > 0 ? Text("\(goal.done) of \(goal.total) steps", comment: "Today strip: a goal's progress")
                                           : Text("Goal", comment: "Today strip: a goal's tile"),
                      ring: (goal.done, goal.total, color), wash: color,
                      title: goal.title,
                      detail: (goal.nextForYou?.step.title ?? goal.next).map { String(localized: "Next: \($0)", comment: "Today strip: a goal's next step") }
                          ?? GoalReport.plain(goal.headline))
        tile.watermark = "flag.checkered"
        if goal.total > 0 {
            // The ring beside the next step, so the title keeps its two lines.
            tile.feature = AnyView(HStack(alignment: .center, spacing: 10) {
                GoalRing(done: goal.done, total: goal.total, color: color, size: 40)
                Text(tile.detail).chatFont(.caption).foregroundStyle(.secondary).lineLimit(3)
            })
            tile.detail = ""
        }
        return tileButton(tile, keys: keys, open: { openGoal(goal) }) {
            // The person's next step, ticked from here too (2026-11-22).
            if let next = goal.nextForYou {
                Button { Task { _ = await Goals.tick(goal, step: next.index, done: true) } } label: {
                    Label { Text("Done: \(next.step.title)", comment: "A goal's Today tile, held: ticks off the person's next step") } icon: { Image(systemName: "checkmark.circle") }
                }
            }
            TileColorMenu(key: tile.key)
        }
        .overlay(alignment: .bottomTrailing) {
            // Beside its next step: done, without opening the goal.
            if let next = goal.nextForYou {
                Button { Task { _ = await Goals.tick(goal, step: next.index, done: true) } } label: {
                    Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(color)
                        .padding(12).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Done: \(next.step.title)", comment: "A goal's Today tile, held: ticks off the person's next step"))
                .accessibilityIdentifier("goal-tile-done")
            }
        }
    }
}

/// One tile of the Today strip: what it is (a symbol or a goal's ring, and a word), a line in bold
/// and a line under it, on the theme's surface, in the colour Settings → Appearance → Today Tiles
/// gives it (`wash` its kind's own).
private struct TodayTile: View {
    /// Which tile it is, for its own colour (`Settings.todayTileColors`).
    let key: String
    let kind: Text
    var symbol: String?
    var tint: Color = .accentColor
    var ring: (done: Int, total: Int, color: Color)?
    var wash: Color = .accentColor
    var title: String
    var detail: String
    /// A weather briefing's place: its reading now, in a line over the words.
    var forecast: String?
    /// What the tile is about, drawn big under the title; its symbol large and faint in the corner.
    var feature: AnyView?
    var watermark: String?
    var height: CGFloat = 188
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let choice = Settings.shared.todayColor(forTile: key)
        let solid: (color: Color, scheme: ColorScheme)? = if case let .color(card) = choice, let drawn = card.solid, let color = card.color(in: theme) {
            (color, drawn)
        } else { nil }
        let tinted: Color? = switch choice {
        case .plain: nil
        case .byKind: wash
        case let .color(card): solid == nil ? card.color(in: theme) : nil
        }
        let radius: CGFloat = 22
        content
            .environment(\.colorScheme, solid?.scheme ?? scheme)
            .environment(\.todayTileSolid, solid != nil)
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                if let solid {
                    shape.fill(solid.color)
                } else {
                    shape.fill(theme.surfaceColor)
                    if let tinted { shape.fill(tinted.opacity(scheme == .dark ? 0.3 : 0.2)) }
                }
            }
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
            .contentShape(.rect(cornerRadius: radius))
            .accessibilityElement(children: .combine)
    }

    private var content: some View {
        let design = DrawerTone(theme).design
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let ring, feature == nil {
                    GoalRing(done: ring.done, total: ring.total, color: ring.color, size: 16, showsCount: false)
                } else if let symbol {
                    Image(systemName: symbol).tileAccent(tint)
                }
                kind.lineLimit(1)
            }
            .font(.system(.caption, design: design, weight: .bold))
            .foregroundStyle(.secondary)
            if !title.isEmpty {
                Text(title).font(.system(.headline, design: design, weight: .bold)).lineLimit(2)
            }
            if let forecast { BriefingForecast(place: forecast, line: true).chatFont(.subheadline, weight: .semibold) }
            if let feature { feature }
            Spacer(minLength: 0)
            if !detail.isEmpty {
                Text(detail).chatFont(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            if let watermark {
                Image(systemName: watermark)
                    .font(.system(size: 58, weight: .bold))
                    .foregroundStyle(tint.opacity(0.08))
                    .offset(x: 14, y: 14)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }
}

/// A Today tile's own colour, on its hold menu (asked 2026-11-11): like the others (Settings →
/// Appearance → Today Tiles), plain, or one of the colours.
private struct TileColorMenu: View {
    let key: String
    @State private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        Picker(selection: Binding(get: { settings.todayTileColors[key] ?? "" },
                                  set: { settings.todayTileColors[key] = $0.isEmpty ? nil : $0 })) {
            Text("Like the Other Tiles", comment: "A Today tile's colour menu: follow Settings → Appearance → Today Tiles").tag("")
            ForEach(Settings.TodayColor.allCases.filter { $0 != .byKind }) { choice in
                if case let .color(card) = choice, let color = card.color(in: theme) {
                    Label { Text(choice.label) } icon: { Image(systemName: "circle.fill").foregroundStyle(color) }.tag(choice.rawValue)
                } else {
                    Text(choice.label).tag(choice.rawValue)
                }
            }
        } label: {
            Label { Text("Tile Color", comment: "A Today tile's hold menu: the colour of this one tile") } icon: { Image(systemName: "paintpalette") }
        }
        .pickerStyle(.menu)
    }
}

/// Arrange Tiles… (asked 2026-11-12): the Today tiles as a list to drag into order. The order is
/// kept by tile key (`Settings.todayTileOrder`), synced like the tiles' colours.
private struct ArrangeTilesSheet: View {
    @State var tiles: [(key: String, name: String, symbol: String)]
    @State private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss

    init(tiles: [(String, String, String)]) {
        _tiles = State(initialValue: tiles.map { (key: $0.0, name: $0.1, symbol: $0.2) })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tiles, id: \.key) { tile in
                        Label { Text(tile.name).lineLimit(1) } icon: { Image(systemName: tile.symbol) }
                    }
                    .onMove { from, to in
                        tiles.move(fromOffsets: from, toOffset: to)
                        let keys = tiles.map(\.key)
                        settings.todayTileOrder = keys + settings.todayTileOrder.filter { !keys.contains($0) }
                    }
                } footer: {
                    Text("Drag the tiles into the order you want them in the Today row.", comment: "Arrange Tiles: under the list of Today tiles")
                }
            }
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
            .navigationTitle(Text("Arrange Tiles", comment: "Title of the sheet that puts the Today tiles in order"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(String(localized: "Original Order", comment: "Arrange Tiles: forget the order and go back to the strip's own")) {
                        settings.todayTileOrder = []
                        dismiss()
                    }
                    .disabled(settings.todayTileOrder.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension EnvironmentValues {
    /// A Today tile filled with a solid colour of its own (Tile Color), where a kind's colour can
    /// be the fill's: on 11-13 the Inbox's count was drawn in the very blue it sat on.
    @Entry var todayTileSolid = false
}

/// A tile's accent (its symbol, a count, a time): the kind's colour, or the words' own colour on
/// a solid fill.
private struct TileAccent: ViewModifier {
    let tint: Color
    @Environment(\.todayTileSolid) private var solid

    func body(content: Content) -> some View {
        content.foregroundStyle(solid ? AnyShapeStyle(.primary) : AnyShapeStyle(tint))
    }
}

private extension View {
    func tileAccent(_ tint: Color) -> some View { modifier(TileAccent(tint: tint)) }
}

// MARK: - The Today page (2026-11-13)

/// The Today page's head: the day, large, beside its sun in the drawer's Today colour, and three
/// counts (to do on the lists, unread mail, briefings) in chips like the drawer's.
private struct TodayPageHero: View {
    let tone: DrawerTone
    let todo: Int
    let unread: Int
    let briefs: Int

    var body: some View {
        let now = Date.now
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(tone.page)
                    .symbolEffect(.bounce, value: todo)
                    .frame(width: 58, height: 58)
                    .background(tone.places[0], in: .rect(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.formatted(.dateTime.weekday(.wide)))
                        .font(.system(.title, design: tone.design, weight: .heavy))
                        .foregroundStyle(tone.ink)
                    Text(now.formatted(.dateTime.month(.wide).day()))
                        .font(.system(.subheadline, design: tone.design, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                DrawerStatChip(count: todo, label: String(localized: "To Do", comment: "The Today page: a count of the open items on your lists (shown in capitals)"),
                               color: tone.places[2], tone: tone)
                DrawerStatChip(count: unread, label: String(localized: "Unread", comment: "A conversation not yet read; also the swipe action that marks it so"),
                               color: tone.accent, tone: tone)
                DrawerStatChip(count: briefs, label: String(localized: "Briefings", comment: "The chat list's deck of briefings"),
                               color: tone.places[0], tone: tone)
            }
        }
    }
}

/// A count and its label in a chip, the drawer's look: the number in its colour when there is one.
struct DrawerStatChip: View {
    let count: Int
    let label: String
    let color: Color
    let tone: DrawerTone

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(count)")
                .font(.system(size: 24, weight: .heavy, design: tone.design))
                .monospacedDigit()
                .foregroundStyle(count > 0 ? color : Color.secondary)
                .contentTransition(.numericText())
            Text(verbatim: label.localizedUppercase)
                .font(.system(size: 10, weight: .bold, design: tone.design))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // "BRIEFINGAR" whole in the iPad's narrow sidebar, not "BRIEFING…" (0.8 wasn't enough).
                .allowsTightening(true)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(tone.surface, in: shape)
        .overlay { shape.strokeBorder(color.opacity(count > 0 ? 0.35 : 0.1), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// A count drawn big with a word beside it: the Inbox tile's unread mail.
private struct TodayBigNumber: View {
    let count: Int
    let label: String
    let tint: Color
    let design: Font.Design

    var body: some View {
        // The word beside the count when both fit, under it when not (107 and "Unread" in a narrow
        // tile); the count itself never breaks, shrinking a little before it would.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) { number; word }
            VStack(alignment: .leading, spacing: 0) { number; word }
        }
    }

    @ViewBuilder private var number: some View {
        if count > 0 {
            Text(verbatim: "\(count)")
                .font(.system(size: 44, weight: .heavy, design: design))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .tileAccent(tint)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 34, weight: .bold))
                .tileAccent(tint)
        }
    }

    private var word: some View {
        Text(label).font(.system(.subheadline, design: design, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// A list's open items, three of them, under a bar of how much of it is done; a watch list's, a
/// row of their posters.
private struct TodayListItems: View {
    let list: TodayList
    @Environment(\.todayTileSolid) private var solid

    var body: some View {
        let open = list.open
        VStack(alignment: .leading, spacing: 5) {
            ProgressView(value: Double(list.finished.count), total: Double(max(1, list.items.count)))
                .tint(solid ? .primary : list.color)
                .accessibilityHidden(true)
            if list.kind == .watch, open.contains(where: { $0.poster != nil }) {
                HStack(spacing: -12) {
                    ForEach(Array(open.prefix(4).enumerated()), id: \.element.id) { n, item in
                        CardPicture(url: item.poster.flatMap(URL.init(string:)), symbol: "film", width: 40, height: 60, fill: true, corner: 6, pixels: 180)
                            .shadow(color: .black.opacity(0.25), radius: 3, x: 2)
                            .zIndex(Double(4 - n))
                    }
                }
                .padding(.top, 2)
                .accessibilityHidden(true)
            }
            ForEach(open.prefix(list.kind == .watch && open.contains(where: { $0.poster != nil }) ? 1 : 3)) { item in
                HStack(spacing: 6) {
                    Image(systemName: "circle").font(.system(size: 9, weight: .bold)).tileAccent(list.color)
                    Text(item.text).chatFont(.caption).lineLimit(1)
                }
            }
            if open.count > 3 {
                Text(verbatim: "+\(open.count - 3)").chatFont(.caption2, weight: .semibold).foregroundStyle(.secondary)
            }
        }
    }
}

/// The calendar tile's next event: its time large in the calendar's colour, what and where, and
/// how long until it (or until when it runs) in a pill at the foot.
struct TodayCalendarFeature: View {
    let event: CalendarUpNext.Event
    let place: String
    let now: Date
    let tone: DrawerTone

    var body: some View {
        let color = event.color ?? .red
        VStack(alignment: .leading, spacing: 3) {
            Text(event.start.formatted(date: .omitted, time: .shortened))
                .font(.system(.title2, design: tone.design, weight: .heavy))
                .monospacedDigit()
                .tileAccent(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(event.title)
                .font(.system(.headline, design: tone.design, weight: .bold))
                .lineLimit(2)
            if !place.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "mappin")
                    Text(place).lineLimit(1)
                }
                .chatFont(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(Self.pill(event, now: now))
                .font(.system(.caption, design: tone.design, weight: .bold))
                .tileAccent(color)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(color.opacity(0.16), in: .capsule)
                .lineLimit(1)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// How long until it: "until 3:00 PM" while it's on, "in 25 min" or "in 3 hr" today, else
    /// "Tomorrow" or the weekday (the time is already above it).
    static func pill(_ event: CalendarUpNext.Event, now: Date) -> String {
        let calendar = Calendar.current
        if event.isOn(at: now) || event.start.timeIntervalSince(now) < 3600 { return CalendarUpNext.when(event, now: now) }
        if calendar.isDate(event.start, inSameDayAs: now) {
            let span = Duration.seconds(event.start.timeIntervalSince(now))
                .formatted(.units(allowed: [.hours], width: .abbreviated, fractionalPart: .hide(rounded: .down)))
            return String(localized: "in \(span)", comment: "An event card: it starts in this long")
        }
        if calendar.isDateInTomorrow(event.start) { return String(localized: "Tomorrow", comment: "An agenda card's day") }
        return event.start.formatted(.dateTime.weekday(.wide))
    }
}

/// The calendar tile with no event to show: nothing in the coming week, or a tap to let Redde
/// read the calendars.
private struct TodayCalendarNothing: View {
    let reads: Bool
    let tone: DrawerTone

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: reads ? "calendar.badge.checkmark" : "calendar.badge.plus")
                .font(.system(size: 30, weight: .semibold))
                .tileAccent(.red)
            Text(reads ? String(localized: "Nothing in the next 7 days", comment: "The Today page's calendar tile: no event coming up this week")
                       : String(localized: "Tap to show your next event", comment: "The Today page's calendar tile before Redde may read the calendars"))
                .font(.system(.subheadline, design: tone.design, weight: .semibold))
                .foregroundStyle(reads ? Color.secondary : tone.ink)
                .lineLimit(3)
        }
    }
}

/// Nothing on the page yet: what comes here, in the page's own colour.
private struct TodayPageEmpty: View {
    let tone: DrawerTone

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sun.horizon.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(tone.places[0])
            Text("Nothing for Today Yet", comment: "The Today page with no tiles")
                .font(.system(.headline, design: tone.design, weight: .bold))
            Text("Your inbox, to-do lists, briefings, goals and the next event on your calendar show here as they come. Settings › Chat List picks which.",
                 comment: "The Today page with no tiles: what shows there")
                .chatFont(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(tone.surface, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

private extension View {
    /// A row of the Today page that draws its own look.
    func todayPageRow(top: CGFloat, bottom: CGFloat) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .selectionDisabled()
    }
}

/// A tile being dragged over another: it takes that tile's place as it passes.

