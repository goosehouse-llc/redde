import SwiftUI

/// The drawer's Today, Lists and Goals pages (2026-12-06, option A; before, one Today page from
/// 2026-11-13 held them all, and a row of small tiles topped the classic list from 2026-11-06).
/// Today is only the day: its counts, the ideas line, what's left of it on the calendar (Up Next,
/// when on), the dated items due on every list, then the Inbox and the briefings not read yet as
/// tiles. Lists has every list as a tile (2026-11-09, `TodayLists`) and the pinned cards after;
/// Goals has every goal, those waiting on the person first. A tap opens what a tile is; a
/// briefing's hold menu has Done, Later and Stop These Notifications. The Inbox and briefings
/// follow Settings → Chat List. The tiles go in the order the person arranged them (2026-11-12:
/// Move Left / Right on a tile's hold menu, or Arrange Tiles…), one order kept for all three pages.
struct TodayStrip: View {
    /// Which page it draws.
    enum Shows: Hashable { case day, lists, goals }
    let openGoal: (GoalReport) -> Void
    /// A row just under the three counts, before the tiles: the agents' ideas as one line
    /// (asked 2026-11-30).
    var belowCounts: AnyView? = nil
    var shows: Shows = .day
    @State private var mail = MailCenter.shared
    @State private var goals = GoalsInbox.shared
    @State private var briefings = BriefingsInbox.shared
    @State private var lists = TodayLists.shared
    @State private var upNext = CalendarUpNext.shared
    @State private var tracked = FollowThroughDue.shared
    @State private var settings = Settings.shared
    @State private var arranging = false
    @Environment(\.openURL) private var openURL
    /// Today keeps Up Next (a calendar tile from 2026-11-13, the rest of the day's events from
    /// 2026-12-06) whether or not Settings' Up Next is on, until its menu hides it.
    @AppStorage(TodayStrip.calendarHiddenKey) private var calendarHiddenOnPage = false
    static let calendarHiddenKey = "today.page.calendarHidden"
    /// Calendar access given from Up Next, so it changes at once even with nothing coming up.
    @State private var calendarGranted = false
    /// New List's name box, and why the list couldn't be made.
    @State private var addingList = false
    @State private var newListTitle = ""
    @State private var listError: String?
    @State private var addingGoal = false
    /// A bill or return from Due Today, tapped: what Follow-Through keeps.
    @State private var showingFollowThrough = false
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
        let account = shows == .day && ChatListCard.inbox.isShown && mail.isSetUp ? mail.inbox : nil
        let deck = shows == .day && ChatListCard.briefings.isShown ? briefings.deck : []
        // Every goal on its own page, those waiting on the person first.
        let goalList = shows == .goals ? Self.needsYouFirst(goals.goals) : []
        let pageLists = shows == .lists ? lists.lists : []
        // The keys first, in the person's order, so each tile's menu knows where it stands.
        var natural: [String] = []
        if account != nil { natural.append("inbox") }
        natural += pageLists.map { "list:" + $0.id } + deck.map { "brief:" + $0.jobKey } + goalList.map { "goal:" + $0.id }
        let keys = Self.arranged(natural, order: settings.todayTileOrder)
        var entries: [Entry] = []
        if let account {
            entries.append(Entry(key: "inbox", name: String(localized: "Inbox", comment: "The chat list's row for email"),
                                 symbol: "envelope", view: AnyView(inboxTile(account, keys: keys))))
        }
        for list in pageLists {
            entries.append(Entry(key: "list:" + list.id, name: list.title, symbol: "checklist", view: AnyView(listTile(list, keys: keys))))
        }
        for briefing in deck {
            entries.append(Entry(key: "brief:" + briefing.jobKey, name: briefing.heading, symbol: briefing.symbol, view: AnyView(briefingTile(briefing, keys: keys))))
        }
        for goal in goalList {
            entries.append(Entry(key: "goal:" + goal.id, name: goal.title, symbol: "flag.checkered", view: AnyView(goalTile(goal, keys: keys))))
        }
        let byKey = Dictionary(entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        return page(keys.compactMap { byKey[$0] }, briefs: deck.count, goals: goalList)
    }

    /// Now, for what's left of the day (the day's videos: the story's clock).
    static var now: Date {
        #if DEBUG
        return DemoDay.clock()
        #else
        return .now
        #endif
    }

    /// The goals waiting on a step of the person's first, then the rest, each as it came.
    static func needsYouFirst(_ goals: [GoalReport]) -> [GoalReport] {
        goals.filter { $0.nextForYou != nil } + goals.filter { $0.nextForYou == nil }
    }

    /// The Up Next list shows: on unless its menu hid it here and Settings › Chat List hasn't
    /// turned it back on.
    private var showsEvents: Bool { settings.todayUpNext || !calendarHiddenOnPage }

    /// A page: its counts (on Today, the day in its colour above them), then on Today the ideas
    /// line, what's left of the day on the calendar and what's due on the lists; then the tiles two
    /// to a row. Nothing scrolls sideways.
    @ViewBuilder
    private func page(_ shown: [Entry], briefs: Int, goals goalList: [GoalReport]) -> some View {
        let tone = DrawerTone(theme)
        let due = shows == .day ? TodayDueRow.gathered(lists: lists.lists, tracked: tracked.items) : []
        let events = shows == .day && showsEvents ? CalendarUpNext.restOfDay(upNext.soon, now: Self.now) : []
        Section {
            hero(tone, due: due.count, events: events.count, briefs: briefs, goals: goalList)
                .todayPageRow(top: 4, bottom: 12)
                // On the one row, not the section: on the section every row brought its own copy.
                .sheet(item: $retiming) { BriefingTimeSheet(briefing: $0) }
                .sheet(item: $editingJob) { BriefingEditSheet(briefing: $0) }
                .sheet(isPresented: $arranging) {
                    ArrangeTilesSheet(tiles: shown.map { ($0.key, $0.name, $0.symbol) })
                }
                .sheet(isPresented: $addingGoal) { NewGoalSheet() }
                .sheet(isPresented: $showingFollowThrough) {
                    NavigationStack {
                        FollowThroughView()
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingFollowThrough = false } } }
                    }
                }
                .alert(Text("New List", comment: "Add to a List: the choice that makes a new list"), isPresented: $addingList) {
                    TextField(text: $newListTitle) { Text("Name", comment: "A to-do list: the rename box's field") }
                    Button("Cancel", role: .cancel) { newListTitle = "" }
                    Button("Add") { makeList() }
                }
                .alert(Text("New List", comment: "Add to a List: the choice that makes a new list"),
                       isPresented: Binding(get: { listError != nil }, set: { if !$0 { listError = nil } })) {
                    Button("OK") { listError = nil }
                } message: { Text(listError ?? "") }
                .task(id: shows) {
                    switch shows {
                    case .day:
                        // The inbox's counts from the server, not as this device last saw them,
                        // and the bills and returns due (`FollowThroughDue`).
                        async let bills: Void = tracked.refresh()
                        await mail.refreshStatusIfStale()
                        await bills
                    case .goals:
                        _ = await Goals.refresh()
                    case .lists:
                        break
                    }
                }
                // The calendar as the page opens; the chat list keeps it to the minute from there.
                .task(id: shows == .day && showsEvents) {
                    if shows == .day, showsEvents { upNext.refresh() }
                }
            if let belowCounts { belowCounts }
            if shows == .day, showsEvents {
                heading(String(localized: "Up Next", comment: "Today strip: the tile with the next event on the calendar"), tone: tone) {
                    Menu {
                        Button { openCalendar(at: nil) } label: {
                            Label { Text("Open Calendar", comment: "The Today page's Up Next menu: opens the Calendar app at today") } icon: { Image(systemName: "calendar") }
                        }
                        Button {
                            settings.todayUpNext = false
                            calendarHiddenOnPage = true
                        } label: {
                            Label { Text("Hide Up Next", comment: "The Up Next tile's hold menu: turn the tile off (Settings › Chat List turns it back on)") } icon: { Image(systemName: "eye.slash") }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.body).foregroundStyle(tone.accent).padding(.vertical, 4).contentShape(.rect)
                    }
                    .accessibilityIdentifier("today.upnext.menu")
                }
                TodayUpNext(soon: upNext.soon, reads: calendarGranted || upNext.canRead, tone: tone, open: openCalendar(at:))
                    .todayPageRow(top: 0, bottom: 14)
            }
            if !due.isEmpty {
                heading(String(localized: "Due Today", comment: "The Today page: the heading over the dated items on every list that are due today or overdue"), tone: tone) { EmptyView() }
                TodayDueCard(due: due, tone: tone,
                             tick: { row in
                                 withAnimation(.snappy) {
                                     switch row.source {
                                     case .list(let entry): lists.toggle(entry.item, in: entry.list)
                                     case .tracked(let item): tracked.done(item)
                                     }
                                 }
                             },
                             open: { row in
                                 switch row.source {
                                 case .list(let entry): lists.shownID = entry.list.id
                                 case .tracked: showingFollowThrough = true
                                 }
                             })
                    .todayPageRow(top: 0, bottom: 14)
            }
            if !shown.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(shown, id: \.key) { $0.view }
                }
                .sensoryFeedback(.selection, trigger: settings.todayTileOrder)
                .todayPageRow(top: 0, bottom: 14)
            } else if !(shows == .day && (showsEvents || !due.isEmpty)) {
                empty(tone).todayPageRow(top: 0, bottom: 14)
            }
            switch shows {
            case .lists:
                newButton(String(localized: "New List", comment: "Add to a List: the choice that makes a new list"), tone: tone, id: "lists.new") { addingList = true }
                    .todayPageRow(top: 0, bottom: 14)
            case .goals:
                newButton(String(localized: "New Goal", comment: "Button: opens the sheet to set a new goal"), tone: tone, id: "goals.new") { addingGoal = true }
                    .todayPageRow(top: 0, bottom: 14)
            case .day:
                EmptyView()
            }
        }
    }

    /// The counts at the head of a page: on Today the day too.
    @ViewBuilder
    private func hero(_ tone: DrawerTone, due: Int, events: Int, briefs: Int, goals goalList: [GoalReport]) -> some View {
        switch shows {
        case .day:
            TodayPageHero(tone: tone, due: due, events: events, briefs: briefs)
        case .lists:
            let open = lists.lists.filter { $0.kind != .watch }.reduce(0) { $0 + $1.open.count }
            HStack(spacing: 8) {
                DrawerStatChip(count: lists.lists.count, label: String(localized: "Lists", comment: "The chat list's tiles of the person's to-do lists"),
                               color: tone.places[1], tone: tone)
                DrawerStatChip(count: open, label: String(localized: "To Do", comment: "The Today page: a count of the open items on your lists (shown in capitals)"),
                               color: tone.places[2], tone: tone)
                if ChatListCard.pinned.isShown {
                    DrawerStatChip(count: PinnedCards.shared.pins.count, label: String(localized: "Pinned", comment: "Model picker: the models the person pinned, at the top"),
                                   color: tone.places[3], tone: tone)
                }
            }
        case .goals:
            HStack(spacing: 8) {
                DrawerStatChip(count: goalList.count, label: String(localized: "Goals", comment: "The chat list's section of the person's goals, and its page in Settings"),
                               color: tone.places[2], tone: tone)
                DrawerStatChip(count: goalList.filter { $0.nextForYou != nil }.count,
                               label: String(localized: "Needs You", comment: "A goal's page: the steps waiting on the person"),
                               color: tone.warm, tone: tone)
            }
        }
    }

    /// A heading over a part of the page, the drawer's look (Team), with anything to its right.
    private func heading<Trailing: View>(_ title: String, tone: DrawerTone, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(verbatim: title.localizedUppercase)
                .font(.system(size: 12, weight: .heavy, design: tone.design))
                .tracking(1.2)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .todayPageRow(top: 2, bottom: 6)
    }

    /// New List or New Goal, under the tiles, as a place for one more.
    private func newButton(_ title: String, tone: DrawerTone, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: "plus") }
                .font(.system(.subheadline, design: tone.design, weight: .semibold))
                .foregroundStyle(tone.accent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .foregroundStyle(tone.accent.opacity(0.4))
                }
                .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func empty(_ tone: DrawerTone) -> some View {
        switch shows {
        case .day:
            TodayPageEmpty(tone: tone, symbol: "sun.horizon.fill", color: tone.places[0],
                           title: String(localized: "Nothing for Today Yet", comment: "The Today page with no tiles"),
                           detail: String(localized: "Your events, what's due on your lists, briefings and your inbox show here as they come.",
                                          comment: "The Today page with nothing on it: what shows there"))
        case .lists:
            TodayPageEmpty(tone: tone, symbol: "checklist", color: tone.places[1],
                           title: String(localized: "No Lists Yet", comment: "The Lists page with no list"),
                           detail: String(localized: "To-do lists and the like, once you ask an agent for one.", comment: "Settings › Chat List: under Lists"))
        case .goals:
            TodayPageEmpty(tone: tone, symbol: "flag.checkered", color: tone.places[2],
                           title: String(localized: "Goals", comment: "The chat list's section of the person's goals, and its page in Settings"),
                           detail: String(localized: "Name something you want to get done, and your agent turns it into a plan, checks in on a schedule and keeps track of how far along you are. Say it in any chat, or tap New Goal.",
                                          comment: "Goals: the page before any goal is set"))
        }
    }

    /// New List's name, made on the Hermes, then the list opened.
    private func makeList() {
        let title = newListTitle
        newListTitle = ""
        Task {
            switch await lists.make(title, items: []) {
            case .made(let name), .added(let name):
                if let made = lists.lists.first(where: { $0.title == name }) { lists.shownID = made.id }
            case .failed(let why):
                listError = why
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
        async let bills: Void = FollowThroughDue.shared.refresh(force: true)
        if MailCenter.shared.isSetUp { await MailCenter.shared.refreshStatus() }
        _ = await goals
        await lists
        await bills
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
                    // This page's tiles only: the other pages keep the order given them.
                    let keys = Set(tiles.map(\.key))
                    Button(String(localized: "Original Order", comment: "Arrange Tiles: forget the order and go back to the strip's own")) {
                        settings.todayTileOrder.removeAll { keys.contains($0) }
                        dismiss()
                    }
                    .disabled(!settings.todayTileOrder.contains { keys.contains($0) })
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
/// counts in chips like the drawer's: what's due on the lists, the events left today, briefings.
private struct TodayPageHero: View {
    let tone: DrawerTone
    let due: Int
    let events: Int
    let briefs: Int

    var body: some View {
        let now = Date.now
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(tone.glyph)
                    .symbolEffect(.bounce, value: due)
                    .frame(width: 58, height: 58)
                    .background(tone.fills[0], in: .rect(cornerRadius: 18, style: .continuous))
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
                DrawerStatChip(count: due, label: String(localized: "Due", comment: "The Today page: a count of the dated items on your lists due today or overdue (shown in capitals)"),
                               color: tone.warm, tone: tone)
                DrawerStatChip(count: events, label: String(localized: "Events", comment: "The Today page: a count of the calendar events left today (shown in capitals)"),
                               color: tone.places[1], tone: tone)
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

/// Up Next on Today (2026-12-06; one tile with the next event from 2026-11-13): what's on now
/// and the next to start, each saying how long until it, and the rest of the day folded under
/// "3 more" (12-11: the whole day was too much to be "next"). Nothing left today: the next one
/// this week, with its day. Before Redde may read the calendars, a tap asks (or, once refused,
/// opens Redde's settings). A tap on an event opens Calendar there.
private struct TodayUpNext: View {
    let soon: [CalendarUpNext.Event]
    let reads: Bool
    let tone: DrawerTone
    let open: (CalendarUpNext.Event?) -> Void
    @State private var unfolded = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            #if DEBUG
            let now = DemoDay.clock(context.date)
            #else
            let now = context.date
            #endif
            let today = CalendarUpNext.upNext(soon, now: now)
            let isToday = !today.shown.isEmpty
            let rows = isToday ? today.shown : Array(soon.filter { $0.end > now }.prefix(1))
            VStack(spacing: 0) {
                if !reads || rows.isEmpty {
                    Button { open(nil) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: reads ? "calendar.badge.checkmark" : "calendar.badge.plus")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.red)
                            Text(reads ? String(localized: "Nothing in the next 7 days", comment: "The Today page's calendar tile: no event coming up this week")
                                       : String(localized: "Tap to show your next event", comment: "The Today page's calendar tile before Redde may read the calendars"))
                                .font(.system(.subheadline, design: tone.design, weight: .semibold))
                                .foregroundStyle(reads ? Color.secondary : tone.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 14)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider().padding(.leading, 30) }
                        row(event, pill: true, today: isToday, now: now)
                    }
                    if unfolded {
                        ForEach(today.later) { event in
                            Divider().padding(.leading, 30)
                            row(event, pill: false, today: true, now: now)
                        }
                    }
                    if !today.later.isEmpty { fold(today.later.count) }
                }
            }
            .background(tone.surface, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
        }
    }

    /// "3 more", and "Show Less" once they're shown.
    private func fold(_ count: Int) -> some View {
        VStack(spacing: 0) {
            Divider().padding(.leading, 30)
            Button { withAnimation(.snappy) { unfolded.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(unfolded ? String(localized: "Show Less", comment: "Watches: folds a watch's report back to a few lines")
                                  : String(localized: "\(count) more", comment: "A tile after the bots shown: how many more there are"))
                    Image(systemName: unfolded ? "chevron.up" : "chevron.down").imageScale(.small)
                    Spacer(minLength: 0)
                }
                .font(.system(.subheadline, design: tone.design, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 30).padding(.trailing, 14).padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today.upnext.more")
        }
    }

    private func row(_ event: CalendarUpNext.Event, pill: Bool, today: Bool, now: Date) -> some View {
        let color = event.color ?? .red
        let place = event.location?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return Button { open(event) } label: {
            HStack(spacing: 12) {
                Capsule().fill(color).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(.system(.body, design: tone.design, weight: .semibold))
                        .foregroundStyle(tone.ink)
                        .lineLimit(1)
                    Text(verbatim: [today ? event.start.formatted(date: .omitted, time: .shortened) : CalendarUpNext.when(event, now: now), place]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .chatFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if pill, today {
                    Text(CalendarUpNext.pill(event, now: now))
                        .font(.system(.caption, design: tone.design, weight: .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(color.opacity(0.16), in: .capsule)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Opens Calendar", comment: "VoiceOver hint: the Up Next tile on the chat list"))
    }
}

/// Due Today (2026-12-06): the dated items on every list due today or before, and the bills,
/// returns, renewals and expiries Follow-Through keeps (plugin 1.62), overdue first. A tick
/// checks one off where it is; a tap opens its list, or Follow-Through.
private struct TodayDueCard: View {
    let due: [TodayDueRow]
    let tone: DrawerTone
    let tick: (TodayDueRow) -> Void
    let open: (TodayDueRow) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(due.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider().padding(.leading, 48) }
                HStack(spacing: 12) {
                    Button { tick(row) } label: {
                        Image(systemName: "circle")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(row.overdue ? AnyShapeStyle(tone.warm) : AnyShapeStyle(.secondary))
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Done: \(row.title)", comment: "A goal's Today tile, held: ticks off the person's next step"))
                    .accessibilityIdentifier("today.due.tick." + row.id)
                    Button { open(row) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                    .font(.system(.body, design: tone.design))
                                    .foregroundStyle(tone.ink)
                                    .lineLimit(2)
                                if case .tracked(let item) = row.source, !item.detail.isEmpty {
                                    HStack(spacing: 4) {
                                        Image(systemName: item.symbol).imageScale(.small)
                                        Text(item.detail).lineLimit(1)
                                    }
                                    .chatFont(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .layoutPriority(1)
                            Spacer(minLength: 8)
                            Group {
                                if row.overdue {
                                    Text("Overdue", comment: "A to-do list: the group of items whose day has passed").foregroundStyle(tone.warm)
                                } else if case .list(let entry) = row.source {
                                    Text(verbatim: [entry.list.emoji, entry.list.title].compactMap { $0 }.joined(separator: " ")).foregroundStyle(.secondary)
                                }
                            }
                            .font(.system(.caption, design: tone.design, weight: .semibold))
                            .lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(row.isList ? Text("Opens the list", comment: "VoiceOver hint: a to-do list's tile on the chat list") : Text(verbatim: ""))
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
            }
        }
        .background(tone.surface, in: .rect(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
        .animation(.snappy, value: due.map(\.id))
    }
}

/// Nothing on the page yet: what comes here, in the page's own colour.
private struct TodayPageEmpty: View {
    let tone: DrawerTone
    let symbol: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(color)
            Text(verbatim: title)
                .font(.system(.headline, design: tone.design, weight: .bold))
            Text(verbatim: detail)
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

