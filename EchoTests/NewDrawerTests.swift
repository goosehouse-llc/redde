import SwiftUI
import Testing
import UIKit
@testable import Echo

/// The drawer laid out from scratch (2026-11-13): the bots' waits, the hello, and its colours.
@MainActor
struct NewDrawerTests {
    @Test func coderStepsAreReadFromEitherNote() {
        #expect(ConversationsList.drawerSteps("Server steps: systemctl restart x; rm -f /tmp/y")
                == ["systemctl restart x", "rm -f /tmp/y"])
        #expect(ConversationsList.drawerSteps("Card 12: Claude wants to run on the server: make deploy")
                == ["make deploy"])
        #expect(ConversationsList.drawerSteps("Claude's change is ready to put in.") == nil)
        #expect(ConversationsList.drawerSteps("Server steps: ") == nil)
    }

    /// The bots' waits come from the server (plugin 1.28), so every device shows the same.
    @Test func botWaitsAreTheServersList() throws {
        let output = #"redde-push waiting {"waiting": [{"id": "change/c1/0123", "title": "Waiting on your approval", "#
            + #""detail": "Claude's change is ready to put in.\nSay \"put it in\" to see the card.", "word": "put it in", "#
            + #""at": 1794600000, "profile": "claude"}, {"id": "card/t_1/ab", "title": "Coder needs your OK", "#
            + #""at": 1794590000, "profile": "claude"}]}"#
        let waits = try #require(NewDrawer.BotWait.parse(output))
        #expect(waits.map(\.id) == ["change/c1/0123", "card/t_1/ab"])
        #expect(waits[0].word == "put it in")
        #expect(waits[0].detail.hasPrefix("Claude's change is ready"))
        #expect(waits[0].at == Date(timeIntervalSince1970: 1_794_600_000))
        // Left out by the plugin: no detail, and "go".
        #expect(waits[1].word == "go" && waits[1].detail.isEmpty)
        #expect(NewDrawer.BotWait.parse(#"redde-push waiting {"waiting": []}"#) == [])
        // An older plugin's answer to a command it doesn't know.
        #expect(NewDrawer.BotWait.parse("redde-push: unknown command waiting") == nil)
        #expect(NewDrawer.BotWait.parse("redde-push waiting {not json") == nil)
    }

    /// Everything the server's conversations wait on (plugin 1.60, issue 89): one a conversation.
    @Test func asksAreTheServersListOneAConversation() throws {
        let output = #"redde-push waiting {"waiting": [], "asks": ["#
            + #"{"id": "r1", "kind": "approval", "session": "s1", "platform": "desktop", "title": "Clean up", "text": "rm -rf build", "at": 1794600000, "until": 1794600300, "profile": "default"}, "#
            + #"{"id": "r2", "kind": "question", "session": "s2", "title": "", "text": "Lisbon or Porto?", "at": 1794600100, "until": 1794600190, "profile": "writer"}, "#
            + #"{"id": "r3", "kind": "approval", "session": "s1", "text": "rm -rf dist", "at": 1794600200, "until": 1794600500, "profile": "default"}, "#
            + #"{"id": "r4", "kind": "elicitation", "session": "s4", "text": "?", "at": 1794600200, "until": 1794600500}, "#
            + #"{"id": "r5", "kind": "secret", "session": "s5", "text": "OPENAI_API_KEY", "at": 1794600250, "until": 1794600550, "profile": "default"}]}"#
        let asks = try #require(NewDrawer.asks(output))
        #expect(asks.map(\.id) == ["s2", "s1", "s5"])
        #expect(asks[1].text == "rm -rf dist", "the newest ask of a conversation")
        #expect(asks[0].title == nil && asks[0].kind == .question && asks[0].profile == "writer")
        #expect(asks[0].until.timeIntervalSince(asks[0].since) == 90)
        #expect(asks[2].kind == .secret)
        // A server that can't say: nil, and nothing is taken away.
        #expect(NewDrawer.asks(#"redde-push waiting {"waiting": []}"#) == nil)
        #expect(NewDrawer.asks(#"redde-push waiting {"waiting": [], "asks": []}"#) == [])
    }

    @Test func theDrawerSaysHowLongSomethingHasWaited() {
        let now = Date(timeIntervalSince1970: 1_794_600_000)
        let said = NewDrawer.age(now.addingTimeInterval(-240), now: now)
        #expect(said.contains("4"), "\(said)")
    }

    @Test func theHelloFollowsTheClock() throws {
        let cal = Calendar.current
        let day = cal.startOfDay(for: .now)
        func hello(_ hour: Int) throws -> String {
            ConversationsList.drawerHello(at: try #require(cal.date(byAdding: .hour, value: hour, to: day)))
        }
        #expect(try hello(8) == String(localized: "Good morning", comment: "The drawer's hello, before noon"))
        #expect(try hello(13) == String(localized: "Good afternoon", comment: "The drawer's hello, noon to five"))
        #expect(try hello(19) == String(localized: "Good evening", comment: "The drawer's hello, five to ten"))
        #expect(try hello(2) == String(localized: "Hello, night owl", comment: "The drawer's hello, late at night"))
    }

    /// Today's Up Next (2026-12-06): what's left of the day, under way first; ended ones and
    /// tomorrow's are left out.
    @Test func upNextIsTheRestOfTheDay() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(bySettingHour: 14, minute: 0, second: 0, of: .now))
        func event(_ id: String, _ from: Double, _ to: Double) -> CalendarUpNext.Event {
            CalendarUpNext.Event(id: id, title: id, start: now.addingTimeInterval(from * 3600), end: now.addingTimeInterval(to * 3600), location: nil, color: nil)
        }
        let events = [event("tomorrow", 20, 21), event("later", 3, 4), event("ended", -2, -1), event("workday", -5, 3), event("soon", 1, 2)]
        #expect(CalendarUpNext.restOfDay(events, now: now).map(\.id) == ["workday", "soon", "later"])
    }

    /// Up Next shows what's on and what's next, not the whole day (12-11, near 1 am on the iPad:
    /// "displayed all of the calendar"): the rest waits behind "N more".
    @Test func upNextIsWhatsOnAndNext() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(bySettingHour: 14, minute: 0, second: 0, of: .now))
        func event(_ id: String, _ from: Double, _ to: Double) -> CalendarUpNext.Event {
            CalendarUpNext.Event(id: id, title: id, start: now.addingTimeInterval(from * 3600), end: now.addingTimeInterval(to * 3600), location: nil, color: nil)
        }
        let call = event("call", -0.25, 0.25), workday = event("workday", -5, 3)
        let soon = event("soon", 1, 2), later = event("later", 3, 4), tomorrow = event("tomorrow", 20, 21)

        let day = CalendarUpNext.upNext([tomorrow, later, workday, soon, call], now: now)
        #expect(day.shown.map(\.id) == ["call", "soon"], "what's on, then the next to start")
        #expect(day.later.map(\.id) == ["workday", "later"], "the workday is the day's background: folded with the rest")

        let quiet = CalendarUpNext.upNext([workday, tomorrow], now: now)
        #expect(quiet.shown.map(\.id) == ["workday"], "the background is shown when it's all there is")
        #expect(quiet.later.isEmpty)

        #expect(CalendarUpNext.upNext([tomorrow], now: now).shown.isEmpty, "nothing today: the tile shows the next one this week itself")
    }

    /// Due Today (2026-12-06): the open dated items on every list but a watch list, due today or
    /// before, overdue first.
    @Test func dueTodayGathersEveryListsDatedItems() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(bySettingHour: 10, minute: 0, second: 0, of: .now))
        func item(_ id: String, days: Double?, done: Bool = false) -> TodayList.Item {
            TodayList.Item(id: id, text: id, done: done, when: days.map { now.addingTimeInterval($0 * 86_400) })
        }
        let todo = TodayList(id: "todo", title: "To Do",
                             items: [item("today", days: 0.1), item("lastWeek", days: -7), item("tomorrow", days: 1), item("anytime", days: nil),
                                     item("doneToday", days: 0, done: true)], kind: .todo)
        let bills = TodayList(id: "bills", title: "Bills", items: [item("water", days: -1)])
        let films = TodayList(id: "films", title: "Films", items: [item("Elf", days: 0)], kind: .watch)
        let due = DueItem.gathered(from: [todo, bills, films], now: now)
        #expect(due.map(\.item.id) == ["lastWeek", "water", "today"])
        #expect(due.map(\.overdue) == [true, true, false])
        #expect(due.last?.list.id == "todo")
    }

    /// Follow-Through on Today (plugin 1.62): a bill not on autopay from its pay-by day until it's
    /// paid; a return, a trial or an expiry on its day only; nothing else it keeps.
    @Test func followThroughsDueAreBillsReturnsRenewalsAndExpiries() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(bySettingHour: 10, minute: 0, second: 0, of: .now))
        let today = cal.startOfDay(for: now)
        func day(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: today) }
        let items: [FollowThrough.Item] = [
            .init(id: "late", kind: "bill", shop: "City Electric", day: day(-2)),
            .init(id: "payBy", kind: "bill", shop: "Gas", day: day(2), payBy: day(0)),
            .init(id: "auto", kind: "bill", shop: "Water", day: day(0), autopay: true),
            .init(id: "soon", kind: "bill", shop: "Phone", day: day(3)),
            .init(id: "return", kind: "return", what: "a lamp", day: day(0)),
            .init(id: "missedReturn", kind: "return", what: "a chair", day: day(-1)),
            .init(id: "trial", kind: "trial", shop: "StreamBox", day: day(0)),
            .init(id: "expiry", kind: "expiry", day: day(0), thing: "passport"),
            .init(id: "delivery", kind: "delivery", shop: "Shop", day: day(0)),
            .init(id: "owed", kind: "owed", name: "Ana"),
        ]
        let due = FollowThroughDue.due(items, now: now)
        #expect(due.map(\.item.id) == ["late", "payBy", "return", "trial", "expiry"])
        #expect(due.map(\.overdue) == [true, false, false, false, false])
        // With the lists' own, soonest first.
        let list = TodayList(id: "todo", title: "To Do", items: [.init(id: "call", text: "Call the dentist", done: false, when: now)], kind: .todo)
        let rows = TodayDueRow.gathered(lists: [list], tracked: items, now: now)
        #expect(rows.first?.id == "follow/late")
        #expect(rows.last?.id == "list/todo/call")
        #expect(rows.count == 6)
    }

    /// Goals (2026-12-06): those waiting on a step of the person's first, each kind as it came.
    @Test func goalsWaitingOnThePersonComeFirst() {
        func goal(_ id: String, yours: Bool) -> GoalReport {
            GoalReport(id: id, title: id, agent: "Sol", done: 0, total: 1, headline: "", at: .now, failed: false,
                       steps: [.init(title: "step", done: false, who: yours ? "you" : "agent")])
        }
        let goals = [goal("a", yours: false), goal("b", yours: true), goal("c", yours: false), goal("d", yours: true)]
        #expect(TodayStrip.needsYouFirst(goals).map(\.id) == ["b", "d", "a", "c"])
    }

    @Test func theCalendarPillSaysHowLongUntil() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(bySettingHour: 9, minute: 0, second: 0, of: .now))
        func event(_ minutes: Double, for length: Double = 30) -> CalendarUpNext.Event {
            let start = now.addingTimeInterval(minutes * 60)
            return CalendarUpNext.Event(id: "e", title: "Lunch", start: start, end: start.addingTimeInterval(length * 60), location: nil, color: nil)
        }
        #expect(CalendarUpNext.pill(event(25), now: now) == CalendarUpNext.when(event(25), now: now))
        #expect(CalendarUpNext.pill(event(-10), now: now) == CalendarUpNext.when(event(-10), now: now))
        let threeHours = CalendarUpNext.pill(event(200), now: now)
        #expect(threeHours.contains("3"))
        #expect(CalendarUpNext.pill(event(24 * 60), now: now) == String(localized: "Tomorrow", comment: "An agenda card's day"))
    }

    // MARK: Colours

    private func rgb(_ color: Color, _ scheme: ColorScheme) -> (Double, Double, Double) {
        var env = EnvironmentValues()
        env.colorScheme = scheme
        let ui = UIColor(cgColor: color.resolve(in: env).cgColor)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }

    private func contrast(_ x: Color, _ y: Color, _ scheme: ColorScheme) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func lum(_ c: (Double, Double, Double)) -> Double { 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2) }
        let (a, b) = (lum(rgb(x, scheme)), lum(rgb(y, scheme)))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The button's words and the place buttons' symbols are drawn in the page colour on the warm
    /// and place fills; in light mode the first cut put white on pale tan.
    @Test(arguments: Theme.allCases)
    func wordsOnTheFillsRead(_ theme: Theme) {
        let tone = DrawerTone(theme.resolved(with: nil))
        for scheme in [ColorScheme.light, .dark] {
            let name = "\(theme.rawValue) \(scheme == .dark ? "dark" : "light")"
            #expect(contrast(tone.page, tone.warm, scheme) >= 3, "\(name): the button's words")
            // Page-coloured words on the places' hues (the board's columns).
            for (i, fill) in tone.places.enumerated() {
                #expect(contrast(tone.page, fill, scheme) >= 2.2, "\(name): place \(i)'s symbol")
            }
            // The place circles' glyphs (Code's pastels take ink).
            for (i, fill) in tone.fills.enumerated() {
                #expect(contrast(tone.glyph, fill, scheme) >= 2.2, "\(name): place circle \(i)'s glyph")
            }
        }
    }

    @Test func arcadeGetsTheNeonAndCodeGitHubsHues() {
        let tone = DrawerTone(Theme.arcade.resolved(with: nil))
        for scheme in [ColorScheme.light, .dark] {
            #expect(rgb(tone.warm, scheme) == rgb(Theme.arcadeHues[1], scheme))
            #expect(rgb(tone.places[0], scheme) == rgb(Theme.arcadeHues[0], scheme))
        }
        let code = DrawerTone(Theme.claudeCode.resolved(with: nil))
        for scheme in [ColorScheme.light, .dark] {
            for i in 0..<4 {
                #expect(rgb(code.places[i], scheme) == rgb(Theme.codeHues[i], scheme))
                #expect(rgb(code.fills[i], scheme) == rgb(Theme.codePastels[i], scheme))
            }
        }
        #expect(DrawerTone(Theme.paper.resolved(with: nil)).design == .serif)
        #expect(DrawerTone(Theme.standard.resolved(with: nil)).design == .rounded)
    }

    /// The ideas line under what waits (2026-11-28): a face per agent, in the order their ideas
    /// came, three at most, and the first idea by whose it is.
    @Test func theIdeasLineNamesTheFirstIdeaAndEachAgentOnce() {
        func idea(_ n: Int, _ profile: String, _ agent: String) -> AgentIdea {
            AgentIdea(id: "i/\(n)", profile: profile, agent: agent, title: "Idea \(n)", why: nil, request: "Do \(n)", at: .now)
        }
        let ideas = [idea(0, "default", "Sol"), idea(1, "ops", "Home"), idea(2, "default", "Sol"),
                     idea(3, "writer", "Quill"), idea(4, "scout", "Scout")]
        #expect(ConversationsList.ideaFaces(ideas).map(\.name) == ["Sol", "Home", "Quill"])
        #expect(ConversationsList.ideaFaces([ideas[0], ideas[2]]).count == 1)
        #expect(ConversationsList.ideaLine(ideas) == "Sol: Idea 0")
        #expect(ConversationsList.ideaLine([idea(5, "default", "")]) == "Idea 5", "no agent's name: the title alone")
        #expect(ConversationsList.ideaLine([]).isEmpty)
    }
}
