import SwiftUI

/// What Follow-Through keeps that is due today (2026-12-06, plugin 1.62; "should we include bills
/// etc on the due today?" then "Yes"): a bill to pay, and one past its day until it's paid or
/// ticked; a return's last day; a trial or subscription charging; something expiring. Not a
/// delivery (nothing to do) or a reply owed (no day; those come as idea cards). Asked of the Hermes
/// as Today opens, at most every five minutes (at once when pulled down); `follow done` ticks one
/// off, so no "did you pay?" check comes after.
@MainActor @Observable
final class FollowThroughDue {
    static let shared = FollowThroughDue()

    private(set) var items: [FollowThrough.Item] = []
    @ObservationIgnored private var asked: (at: Date, server: String)?

    func refresh(force: Bool = false) async {
        #if DEBUG
        // `-echo.demoTracked`: a made-up bill, return, trial and autopay bill (screenshots, tests).
        if DevHooks.has("-echo.demoTracked") {
            if asked == nil { items = Self.demo(); asked = (.now, "demo") }
            return
        }
        #endif
        let server = Settings.shared.connectionKey
        if asked?.server != server { items = [] }
        if !force, let asked, asked.server == server, asked.at.timeIntervalSinceNow > -300 { return }
        asked = (.now, server)
        guard let got = await FollowThrough.run("follow list"), Settings.shared.connectionKey == server else { return }
        if got.items != items { items = got.items }
    }

    /// Ticked off on Today: gone here at once, then closed on the Hermes. A plugin before 1.62
    /// has no `done`: there it's dropped instead.
    func done(_ item: FollowThrough.Item) {
        items.removeAll { $0.id == item.id }
        #if DEBUG
        if DevHooks.has("-echo.demoTracked") { return }
        #endif
        Task {
            var got = await FollowThrough.run("follow done \(item.id)")
            if got == nil { got = await FollowThrough.run("follow drop \(item.id)") }
            if let got { items = got.items }
        }
    }

    struct Due: Equatable {
        let item: FollowThrough.Item
        let when: Date
        let overdue: Bool
    }

    /// Of `items`, what's due by today: a bill not on autopay on its day to pay by (or due) or
    /// after it; a return, a trial or an expiry on its day only (after it, nothing's left to do).
    static func due(_ items: [FollowThrough.Item], now: Date = .now, calendar: Calendar = .current) -> [Due] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return items.compactMap { item in
            switch item.kind {
            case "bill":
                guard item.autopay != true, let when = item.payBy ?? item.day, when < tomorrow else { return nil }
                return Due(item: item, when: when, overdue: when < today)
            case "return", "trial", "expiry":
                guard let when = item.day, calendar.isDate(when, inSameDayAs: now) else { return nil }
                return Due(item: item, when: when, overdue: false)
            default:
                return nil
            }
        }
    }

    #if DEBUG
    static func demo(now: Date = .now) -> [FollowThrough.Item] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: today) }
        return [
            .init(id: "bill-electric", kind: "bill", shop: "City Electric", day: day(-1), amount: "$84.20"),
            .init(id: "return-lamp", kind: "return", shop: "Lumen & Co", what: "a lamp", day: day(0)),
            .init(id: "trial-stream", kind: "trial", shop: "StreamBox", day: day(3), price: "$14.99/month"),
            .init(id: "bill-water", kind: "bill", shop: "Water Works", day: day(0), amount: "$31.00", autopay: true),
        ]
    }
    #endif
}

/// A row of Today's Due Today: a dated item on a list, or what Follow-Through keeps.
struct TodayDueRow: Identifiable, Equatable {
    enum Source: Equatable {
        case list(DueItem)
        case tracked(FollowThrough.Item)
    }

    let source: Source
    let when: Date
    let overdue: Bool

    var id: String {
        switch source {
        case .list(let due): "list/" + due.id
        case .tracked(let item): "follow/" + item.id
        }
    }

    var isList: Bool { if case .list = source { true } else { false } }

    var title: String {
        switch source {
        case .list(let due): due.item.text
        case .tracked(let item): item.title
        }
    }

    /// Both together, soonest first (overdue first), the same order each time.
    static func gathered(lists: [TodayList], tracked: [FollowThrough.Item], now: Date = .now, calendar: Calendar = .current) -> [TodayDueRow] {
        let fromLists = DueItem.gathered(from: lists, now: now, calendar: calendar)
            .map { TodayDueRow(source: .list($0), when: $0.item.when ?? now, overdue: $0.overdue) }
        let fromMail = FollowThroughDue.due(tracked, now: now, calendar: calendar)
            .map { TodayDueRow(source: .tracked($0.item), when: $0.when, overdue: $0.overdue) }
        return (fromLists + fromMail).sorted { ($0.when, $0.id) < ($1.when, $1.id) }
    }
}
