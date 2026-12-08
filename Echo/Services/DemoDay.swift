#if DEBUG
import Foundation
import SwiftUI
import UserNotifications

/// "A day with Redde", the promo video for the release with briefings, ideas, @tags, triggers,
/// watches and routines (design/video, `make_day.py`): `-echo.demoDay [scene]`, with
/// `-echo.demoProjects -echo.demoBots -displayName Sol`. Everything in it is made up: the agents
/// are Sol (the main one), Home and Coder; the people, the dog and the places are nobody's.
///
/// With it on, the bots are those three, the chat list's chats an ordinary day's, a chat's and an
/// @tag's answers canned (`DemoDayTransport`: nothing goes to a server), and the screens that read
/// the server show sample data: Agent Activity, Plugin Updates (its updates "install"), a new
/// watch's agents and a routine's schedule. The scenes:
/// - `morning`: the Week Ahead waiting in Briefings; `-echo.demoDayAt` seconds in (five by
///   default) the dentist's heads-up comes, as a banner over the chat list and on top of the deck,
///   with its time, when to leave and its address (an event card and a map when it's opened).
/// - `week`: the Week Ahead on top of the deck (the heads-up read), its strip of days.
/// - `ideas`: three idea cards (and the briefings, read).
/// - `evening`: the Evening wrap-up waiting in Briefings.
/// - `home`: Home's answer to the arrive-home automation, as Redde's notification, that many
///   seconds in (Redde in the background by then, as the automation runs it).
/// - `dinner`, `packing`: an empty chat with Sol, whose answers come with a choice card (where to
///   eat) and a checklist card (the cabin's packing list).
/// - `routine`: a chat in which Sol planned the week's dinners, Make This a Routine open over it.
/// - `watch`: New Watch open, on the garage door.
/// - `plan`, `followthrough`, `films`: the proactive App Preview's (`make_27_proactive.py`): an empty
///   chat whose "We're driving to Montreal Friday" gets a real plan card and whose Do These gets the
///   "now" picks done; the Follow-Through cards on the ideas deck, worded as the plugin words them;
///   a watch list of made-up films (with `-echo.demoLists films -linkPreviews YES`).
/// - `security`, `drawer`: the 2.7–2.8 Reddit video's (`make_28_proactive.py`): Follow-Through's
///   "Was this you?" card for a made-up sign-in, first on the ideas deck, answered with a choice;
///   and the drawer's Today with made-up events in Up Next (as if the calendar were read), a
///   routine's briefing whose Edit Job… finds its job here and saves nothing, and the day's ideas.
/// The `morning` and `home` scenes ask to send notifications; a UI test taps Allow.
@MainActor
enum DemoDay {
    static var on: Bool { DevHooks.has("-echo.demoDay") }
    static var scene: String? { DevHooks.value("-echo.demoDay") }
    static var arrivesAfter: Double { DevHooks.value("-echo.demoDayAt").flatMap(Double.init) ?? 5 }

    /// The story's clock, for what reads the time (`EventCard`'s countdown, the calendar card's now
    /// line and what's over, the weather card's "Now"): the simulator's clock is the Mac's, and the
    /// status bar is set to the scene's time. `-echo.demoDayClock HH:MM` sets it for any scene.
    static var storyNow: Date? {
        guard on else { return nil }
        if let clock = DevHooks.value("-echo.demoDayClock")?.split(separator: ":").compactMap({ Int($0) }), clock.count == 2 {
            return today(clock[0], clock[1])
        }
        return switch scene {
        case "morning", "ideas": today(7, 0)
        case "today": today(7, 50)
        case "coffee": today(10, 15)
        case "rain": today(12, 10)
        case "approval": today(11, 30)
        case "afternoon": today(13, 30)
        case "watchask": today(10, 40)
        case "traffic": today(13, 45)
        case "leave": today(13, 50)
        case "email": today(15, 35)
        case "shipped": today(16, 20)
        case "packing": today(20, 0)
        case "evening": today(21, 0)
        case "plan", "followthrough", "films", "security", "drawer": today(9, 41)
        default: nil
        }
    }

    /// Now, for what reads the time: the story's clock in the day's videos, else the device's.
    static func clock(_ now: Date = .now) -> Date { storyNow ?? now }

    /// The 2.3 cut's day (`make_day23.py`): the dentist in the afternoon, 2:30, where the first
    /// cut's morning scenes (`morning`, `week`) have it at 7:30.
    static var afternoon: Bool { !["morning", "week"].contains(scene ?? "") }

    /// The made-up places' addresses (real streets, so the map has somewhere to put its pin).
    nonisolated static let dentistAddress = "214 Pine Street, Burlington, VT 05401"
    nonisolated static let lupaAddress = "36 Maple Street, Burlington, VT 05401"
    /// Where the person is in the coffee scene: by City Hall Park, Burlington.
    nonisolated static let here = (latitude: 44.47622, longitude: -73.21310)

    // MARK: The agents

    static var roster: BotRoster {
        BotRoster(bots: [
            HermesBot(name: "default", isDefault: true, isSetUp: true, lastActive: .now.addingTimeInterval(-900), preview: "Booked: tomorrow at 3:30."),
            HermesBot(name: "home", title: "Home", description: "Looks after the house", isSetUp: true, lastActive: .now.addingTimeInterval(-300),
                      preview: "Yep, it's shut. I closed it at 8:12."),
            HermesBot(name: "coder", title: "Coder", description: "Writes and fixes code", isSetUp: true, lastActive: .now.addingTimeInterval(-5_400),
                      preview: "The tests pass. Ready for your review."),
        ])
    }

    /// Today at a time of the story's (the simulator's clock is the Mac's).
    static func today(_ hour: Int, _ minute: Int, daysAgo: Int = 0) -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    /// The chat list's chats: an ordinary week's, from yesterday back, so no time on them
    /// disagrees with the story's.
    static var chats: [HermesSessionsAPI.SessionSummary] {
        let now = Int(today(21, 30, daysAgo: 1).timeIntervalSince1970)
        let rows: [(String, String, String, Int)] = [
            ("day-1", "Dinner plan for the week", "Five dinners, and the shopping is on your list.", 0),
            ("day-2", "Milo's birthday ideas", "A dinosaur cake, or the planetarium?", 9_000),
            ("day-3", "Fix the bike's back brake", "Tighten the cable a quarter turn first.", 30_000),
            ("day-4", "Weekend weather", "Sunny Saturday, rain on Sunday afternoon.", 90_000),
        ]
        let json = "[" + rows.map { id, title, preview, ago in
            #"{"id":"\#(id)","title":"\#(title)","preview":"\#(preview)","source":"api_server","started_at":\#(now - ago - 600),"last_active":\#(now - ago),"message_count":6}"#
        }.joined(separator: ",") + "]"
        return (try? JSONDecoder().decode([HermesSessionsAPI.SessionSummary].self, from: Data(json.utf8))) ?? []
    }

    // MARK: Ideas and briefings

    /// The first is put away (Not Now), the second taken (Do It).
    static let ideas = [
        AgentIdea(id: "day/0", profile: "default", agent: "Sol", title: "Learn the bagpipes",
                  why: "You said you were bored on Tuesday", request: "Find me a bagpipe teacher nearby", at: .now),
        AgentIdea(id: "day/1", profile: "default", agent: "Sol", title: "Book the vet for Pickles",
                  why: "His jab is due soon, and tomorrow afternoon is free", request: "Book Pickles in at the vet tomorrow afternoon", at: .now),
        AgentIdea(id: "day/2", profile: "home", agent: "Home", title: "Turn the heating down while you're out",
                  why: "Nobody's home until six", request: "Set the heating to 16° until 6 pm", at: .now),
    ]

    /// What Follow-Through brings back, in the plugin's own words for each kind (`followthrough.py`
    /// `step_card` and `meeting_card`, `habits.py`), about made-up bills, people and trips.
    static let followThrough = [
        AgentIdea(id: "follow/bill", profile: "default", agent: "Sol", title: "Pay City Electric $84.20 by Thursday",
                  why: "November electric bill", request: "Help me pay my City Electric bill $84.20, due Thursday", at: .now),
        AgentIdea(id: "follow/passport", profile: "default", agent: "Sol", title: "Passport expires February 20",
                  why: "Milo's passport", request: "Milo's passport expires on February 20. Find what I need to renew it", at: .now),
        AgentIdea(id: "follow/meeting", profile: "default", agent: "Sol", title: "Before Budget review at 2 PM",
                  why: "you promised Ana \"the signed copy by Friday\"", request: "Before my meeting Budget review at 2 PM with Ana, brief me", at: .now),
        AgentIdea(id: "follow/trip", profile: "default", agent: "Sol", title: "Get ready for Lisbon",
                  why: "You leave December 4", request: "Show me a plan card of what you could do for my trip to Lisbon", at: .now),
        AgentIdea(id: "follow/milk", profile: "default", agent: "Sol", title: "Milk again?",
                  why: "You get it about every 6 days; last Tuesday", request: "Add Milk to my Groceries list.", at: .now),
    ]

    /// A security notice from the mail, its card as the plugin's `mailwatch.card` words one (1.55) and
    /// its ask cut short for the video, for a made-up service: first on the deck in the `security` scene, the rest of Follow-Through after it.
    static let securityNotice = AgentIdea(
        id: "follow/security", profile: "default", agent: "Sol", title: "Was this you? Cloudbox sign-in",
        why: "Cloudbox sign-in on Chrome on Windows near Denver, Colorado at 9:14 AM",
        request: "A security notice in my email: a Cloudbox sign-in. Ask me if it was me.",
        at: .now)

    /// The ideas each scene starts with.
    static var sceneIdeas: [AgentIdea] {
        switch scene {
        case "ideas": ideas
        case "followthrough": followThrough
        case "security": [securityNotice] + followThrough.prefix(3)
        case "drawer": [ideas[1], ideas[2], ideas[0]]
        default: []
        }
    }

    /// A watch list of made-up films (the posters are `ProductImages.demoPoster`'s), the first
    /// planned with Robin.
    static var filmLists: [TodayList] {
        let films: [(String, Int, Bool)] = [
            ("Paper Moons", 2019, false), ("Northbound", 2021, false), ("The Lantern Keeper", 2016, false),
            ("The Quiet Floor", 2022, true), ("Snow on Maple Street", 1958, true), ("Hollow Pines", 2011, true),
            ("Salt and Cedar", 2024, true), ("Midnight Orchard", 2008, true),
        ]
        let thursday = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 19, minute: 30, weekday: 5), matchingPolicy: .nextTime)
        return [TodayList(id: "films", title: "Movie Nights", items: films.enumerated().map { n, film in
            .init(id: "f\(n)", text: film.0, done: film.2,
                  poster: "https://demo.example/posters/\(film.0.lowercased().filter { $0.isLetter || $0 == " " }.replacingOccurrences(of: " ", with: "-")).jpg",
                  year: film.1, when: n == 0 ? thursday : nil, company: n == 0 ? "Robin" : nil)
        }, kind: .watch, emoji: "🍿", hue: .indigo)]
    }

    /// The dentist's, as Redde's plugin (1.9) sends one: when the event starts and where, and when
    /// to leave (worked out on the phone from the travel time, here set).
    static var headsUp: AgentBriefing {
        let text = afternoon ? "Dentist at 2:30, in an hour. Bring your insurance card! Parking is round the back."
            : "Dentist at 7:30, in 30 minutes. Bring your insurance card! Parking is round the back."
        var briefing = AgentBriefing(id: "day/heads-up", title: AgentBriefing.headsUpPrefix + "Dentist", agent: "Sol",
                                     text: text, at: afternoon ? today(13, 30) : today(7, 0), failed: false)
        briefing.eventAt = afternoon ? today(14, 30) : today(7, 30)
        briefing.place = dentistAddress
        briefing.leaveAt = afternoon ? today(14, 5) : today(7, 10)
        briefing.profile = "default"
        return briefing
    }

    /// The Week Ahead, from tomorrow, in the layout its job asks for (`WeekAhead.prompt`), so it
    /// draws as a calendar: dated from the day it is shown, so the days and dates agree.
    static var weekAhead: AgentBriefing {
        let days: [[String]] = [
            ["9:00 AM Team planning", "12:30 PM Lunch with the book club", "5:30 PM Pick Milo up from soccer"],
            ["> A slow morning", "10:00 AM Milo's soccer game", "7:00 PM Movie night"],
            ["11:00 AM Brunch with the neighbors", "5:00 PM Plan the week's dinners"],
            ["8:30 AM Car service", "2:00 PM Quarterly review"],
            ["6:00 PM Milo's swim lesson"],
            ["7:00 PM Parents' evening at school"],
            ["Bins out"],
        ]
        let format = Date.FormatStyle(locale: Locale(identifier: "en_US")).weekday(.wide).month(.abbreviated).day()
        var text = "A busy Friday, then an easy weekend."
        for (n, items) in days.enumerated() {
            let day = Calendar.current.date(byAdding: .day, value: n + 1, to: today(12, 0)) ?? .now
            text += "\n\n## " + day.formatted(format) + "\n" + items.map { $0.hasPrefix(">") ? $0 : "- " + $0 }.joined(separator: "\n")
        }
        text += "\n\nGet ready: shin pads and snacks for the soccer game"
        var briefing = AgentBriefing(id: "day/week", title: WeekAhead.title, agent: "Sol", text: text, at: today(6, 0), failed: false)
        briefing.profile = "default"
        return briefing
    }

    static var wrapUp: AgentBriefing {
        AgentBriefing(id: "day/wrap-up", title: EveningWrapUp.title, agent: "Sol", text: """
            ### Done
            - The dentist, on time: you left at 1:55, ahead of the traffic 🦷
            - Pickles booked at the vet, tomorrow at 3:30
            - The bike part shipped: here Thursday 📦
            - Ana knew you'd be late for pickup

            ### Waiting on you
            - Two things to pack for the cabin

            ### Tomorrow
            - The plumber: I'll check back with you at 9
            - Pickles at the vet at 3:30. Leave by 3:10
            """, at: today(21, 0), failed: false)
    }

    /// A routine of the person's own, as a briefing: its job is `dinnerJob`, whose words may be
    /// changed (Edit Job…).
    static var dinnerPlan: AgentBriefing {
        var briefing = AgentBriefing(id: "day/dinners", title: "Plan the week's dinners", agent: "Sol", text: """
            Five dinners this week, quick ones on the busy nights:

            - **Mon** Lemon chicken traybake
            - **Tue** Veggie tacos 🌮
            - **Wed** Pasta with peas and bacon

            The shopping is on your Groceries list.
            """, at: today(8, 0), failed: false)
        briefing.profile = "default"
        briefing.job = dinnerJob
        return briefing
    }

    static let dinnerJob = "d1nn3rs7"
    static let weekJob = "w33k4h3d"

    /// The jobs behind the `drawer` scene's briefings, as Hermes lists them: Edit Job… finds them here.
    static var briefingJobs: [CronJob] {
        let iso = ISO8601DateFormatter()
        let sunday = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 17, weekday: 1), matchingPolicy: .nextTime) ?? .now
        let rows: [JSONValue] = [
            .object(["id": .string(dinnerJob), "name": .string("Plan the week's dinners"), "schedule": .string("0 17 * * 0"),
                     "prompt": .string("Plan five dinners for the week, quick ones on busy nights, and put the shopping on my Groceries list."),
                     "enabled": .bool(true), "next_run_at": .string(iso.string(from: sunday))]),
        ]
        return rows.compactMap(CronJob.init)
    }

    /// What's on the calendar today, as Up Next reads it (`CalendarUpNext`), at the story's times.
    static var upNext: [CalendarUpNext.Event] {
        func at(_ hour: Int, _ minute: Int) -> Date { today(hour, minute) }
        return [
            .init(id: "up-1", title: "Team standup", start: at(10, 0), end: at(10, 15), location: nil, color: .blue),
            .init(id: "up-2", title: "Lunch with Dana", start: at(12, 30), end: at(13, 15), location: "Maple Table", color: .orange),
            .init(id: "up-3", title: "Pick Milo up from soccer", start: at(15, 45), end: at(16, 15), location: nil, color: .green),
        ]
    }

    /// What the chat list's Briefings start with, by scene.
    static var briefings: [AgentBriefing] {
        switch scene {
        case "plan", "followthrough", "films", "security": []
        case "drawer":
            [dinnerPlan, {
                var week = weekAhead
                week.job = weekJob
                return week
            }()]
        case "morning": [weekAhead]
        case "week": [weekAhead, read(headsUp)]
        case "ideas", "today", "coffee", "rain", "approval", "afternoon": [read(weekAhead)]
        case "evening": [wrapUp, read(headsUp), read(weekAhead)]
        default: [read(headsUp), read(weekAhead)]
        }
    }

    private static func read(_ briefing: AgentBriefing) -> AgentBriefing {
        var briefing = briefing
        briefing.read = true
        return briefing
    }

    // MARK: At launch

    static func applyAtLaunch(conversation: Conversation, settings: Settings) {
        guard on else { return }
        switch scene {
        case "leave":
            Task {
                _ = await allowNotifications()
                try? await Task.sleep(for: .seconds(arrivesAfter))
                postLeaveBy()
            }
        case "traffic":
            Task {
                _ = await allowNotifications()
                try? await Task.sleep(for: .seconds(arrivesAfter))
                postTrafficCheck()
            }
        case "shipped":
            Task {
                _ = await allowNotifications()
                try? await Task.sleep(for: .seconds(arrivesAfter))
                postShipped()
            }
        case "coffee":
            PlaceLookup.shared.pretend(latitude: here.latitude, longitude: here.longitude)
        case "approval":
            conversation.replaceForDemo(id: UUID(uuidString: "DE300000-0000-4000-8000-0000000000D2")!, messages: [
                Message(role: .user, text: "Clear out last year's build folders, and keep an archive folder for new ones."),
                Message(role: .assistant, text: "On it. That's one command; it needs your OK first."),
            ], bot: BotRef(profile: "coder", name: "Coder"))
            conversation.setInterruptForDemo(.approval(ApprovalRequest(
                id: "demo", command: "rm -rf ~/builds/2025-* && mkdir -p ~/builds/archive", description: "recursive delete",
                choices: ["once", "session", "always", "deny"])))
        case "morning", "afternoon":
            Task {
                _ = await allowNotifications()
                try? await Task.sleep(for: .seconds(arrivesAfter))
                let briefing = headsUp
                BriefingsInbox.shared.arriveForDemo(briefing)
                // As the plugin's note fills it (`PushNote.fill`): Redde in front shows it as a banner.
                let json = #"{"v":1,"k":"routine","t":"\#(briefing.title)","d":"Sol","p":"default","x":"brief","b":"\#(briefing.text)"}"#
                if let note = try? JSONDecoder().decode(PushNote.self, from: Data(json.utf8)) { post(note) }
            }
        case "home":
            Task {
                _ = await allowNotifications()
                // As `BotTrigger.post` makes it, when the automation ran with Redde in the background.
                let content = UNMutableNotificationContent()
                content.title = "Home"
                content.body = "Welcome home! Warming the house to 21°, and the hall light is on."
                content.threadIdentifier = "redde.trigger.home"
                content.userInfo = [PushNote.botKey: "home"]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, arrivesAfter), repeats: false)
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "redde.demo.day.home", content: content, trigger: trigger))
            }
        case "routine":
            conversation.replaceForDemo(id: UUID(uuidString: "DE300000-0000-4000-8000-0000000000D1")!, messages: [
                Message(role: .user, text: "Plan this week's dinners"),
                Message(role: .assistant, text: """
                    Here's the week:

                    - **Mon** Lemon chicken traybake
                    - **Tue** Veggie tacos 🌮
                    - **Wed** Pasta with peas and bacon
                    - **Thu** Salmon, rice and greens
                    - **Fri** Pizza night 🍕

                    The shopping is on your list: 14 things, sorted by aisle.
                    """),
            ])
        case "followthrough":
            // The iPad shows a chat beside the Today page: the drive, its "now" picks done.
            var done = Message(role: .assistant, text: DemoDayTransport.planDoneAnswer)
            let args = try? JSONValue.parse(Data(DemoDayTransport.planDoneCards.utf8))
            done.tools = [ToolActivity(name: ReplyCards.tool, preview: "cards", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
            done.cards = ReplyCards.parse(args)
            conversation.replaceForDemo(id: UUID(uuidString: "DE300000-0000-4000-8000-0000000000D3")!, messages: [
                Message(role: .user, text: "We're driving to Montreal Friday"), done,
            ])
        case "watch":
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                WatchDraft.shared.start("The garage door. If it's still open after 10 pm, that's a change.")
            }
        default: break
        }
    }

    /// What Coder says once its approval is answered (`-echo.demoDay approval`).
    static func approved(_ choice: String) -> String {
        choice == "deny" ? "Okay, I've left them as they are."
            : "Done 🧹 Deleted 14 old build folders (3.2 GB back), and `~/builds/archive` is ready for new ones."
    }

    private static func allowNotifications() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// The dentist's Leave-By Alert, as `LeaveByAlerts` sets one (its words, its Maps button, its
    /// id, which Redde in front shows as a banner): 25 minutes by car, leave by 2:05.
    /// The 2.3 cut's: the alert as the 1:45 re-check moved it, leave by 1:55, 35 minutes by car.
    private static func postLeaveBy() {
        let start = today(14, 30), leave = today(13, 55)
        let content = LeaveTime.content(event: "Dentist", startsAt: start, leave: leave, travel: 35 * 60, mode: .driving,
                                        worked: today(13, 45), saying: .distantPast)
        content.categoryIdentifier = LeaveBy.mapsCategory
        content.userInfo[LeaveBy.latitudeKey] = 44.46970
        content.userInfo[LeaveBy.longitudeKey] = -73.21470
        content.userInfo[LeaveBy.modeKey] = LeaveTime.Mode.driving.rawValue
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: LeaveBy.alertID(event: "Dentist", start: start),
                                                                     content: content, trigger: nil))
    }

    /// The traffic re-check twenty minutes before the leaving time (`LeaveCheck`, as the
    /// notification extension shows it): heavier, so leave by 1:55 instead of 2:05, 35 minutes by
    /// car. Its id is the alert's, which Redde in front shows as a banner.
    private static func postTrafficCheck() {
        let start = today(14, 30)
        let content = LeaveCheck.content(.heavier, title: "Dentist", leave: today(13, 55), travel: 35 * 60, mode: .driving, sound: true)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: LeaveBy.alertID(event: "Dentist", start: start),
                                                                     content: content, trigger: nil))
    }

    /// The bike part's watch saw it ship: the note as Redde's plugin sends a watch's (`watches.py`),
    /// kept for the Watches list as the notification extension keeps it.
    private static func postShipped() {
        let json = #"{"v":1,"k":"watch","t":"The bike part order","d":"Sol","p":"default","i":"\#(bikeWatch)","b":"It shipped! 📦 Arriving Thursday by 8 PM."}"#
        guard let note = try? JSONDecoder().decode(PushNote.self, from: Data(json.utf8)) else { return }
        post(note)
        // Kept once it shows (the simulator takes a few seconds to), so the row changes with the banner.
        Task {
            for _ in 0 ..< 40 {
                try? await Task.sleep(for: .seconds(0.25))
                if await !UNUserNotificationCenter.current().deliveredNotifications().isEmpty { break }
            }
            WatchReport.take(note)
        }
    }

    /// The watch and the follow-up the person asked for in words (`watchask`), as Hermes lists
    /// their jobs, for Watches & Follow-ups (`-echo.screen watches`).
    static let bikeWatch = "b1ke0rdr"
    static var watchJobs: [CronJob] {
        let iso = ISO8601DateFormatter()
        let rows: [JSONValue] = [
            .object(["id": .string("w1"), "name": .string("[redde-watch:\(bikeWatch)] The bike part order"), "schedule": .string("0 * * * *"),
                     "last_run_at": .string(iso.string(from: today(16, 0)))]),
            .object(["id": .string("w2"), "name": .string("[redde-watch:p4ck4ge1] The price of the trail shoes"), "schedule": .string("0 8 * * *"),
                     "last_run_at": .string(iso.string(from: today(8, 0)))]),
            .object(["id": .string("f1"), "name": .string("[redde-followup:pl8mber1] Call the plumber"), "schedule": .string("once"),
                     "next_run_at": .string(iso.string(from: today(9, 0, daysAgo: -1)))]),
        ]
        return rows.compactMap(CronJob.init)
    }

    private static func post(_ note: PushNote) {
        let content = UNMutableNotificationContent()
        guard note.fill(content) else { return }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "redde.demo.day.\(UUID().uuidString)", content: content, trigger: nil))
    }

    // MARK: Screens that read the server

    /// Agent Activity, the day so far.
    static var activity: [ActivityEntry] {
        func at(_ hour: Int, _ minute: Int, daysAgo: Int = 0) -> Date { today(hour, minute, daysAgo: daysAgo) }
        return [
            ActivityEntry(id: "a1", source: .brief, profile: "default", title: EveningWrapUp.title,
                          detail: "Done: the dentist, Pickles booked at the vet, the house warm. Waiting on you: one approval from Coder.", at: at(21, 0)),
            ActivityEntry(id: "a2", source: .watch, profile: "home", title: "The garage door",
                          detail: String(localized: "Looked \(34) times: nothing new"), at: at(20, 58)),
            ActivityEntry(id: "a3", source: .finished, profile: "coder", title: "Fix the photo upload",
                          detail: "Big photos upload again. The change is ready for your review.", at: at(16, 42)),
            ActivityEntry(id: "a4", source: .ideas, profile: "default", title: "Ideas for you",
                          detail: "Book the vet for Pickles · Learn the bagpipes · Turn the heating down", at: at(7, 5)),
            ActivityEntry(id: "a5", source: .brief, profile: "default", title: "Heads-up: Dentist",
                          detail: headsUp.text, at: headsUp.at),
            ActivityEntry(id: "a6", source: .job, profile: "default", title: "Heads-ups", detail: "", at: at(6, 30)),
            ActivityEntry(id: "a7", source: .brief, profile: "default", title: EveningWrapUp.title,
                          detail: "Done: the bike's brake, the birthday cake ordered. Tomorrow: the dentist at 7:30.", at: at(21, 0, daysAgo: 1)),
        ]
    }

    static let pluginAgents: [(profile: String?, owner: String)] = [(nil, "Sol"), ("home", "Home"), ("coder", "Coder")]

    /// Plugin Updates: three with something newer, one up to date.
    static var pluginChecks: [PluginUpdateCheck] {
        func plugin(_ name: String, _ version: String) -> InstalledPlugin? {
            InstalledPlugin(.object(["name": .string(name), "version": .string(version), "status": .string("enabled")]))
        }
        let rows: [(String?, String, String, String, PluginUpdateState)] = [
            (nil, "Sol", "weather-tools", "2.0.1", .catalog("2.1.0")),
            ("home", "Home", "smart-home", "0.8.2", .commits(3)),
            (nil, "Sol", "calendar-sync", "1.4.0", .feed("1.5.0")),
            ("coder", "Coder", "web-search", "3.2.0", .current),
        ]
        return rows.compactMap { profile, owner, name, version, state in
            plugin(name, version).map { PluginUpdateCheck(profile: profile, owner: owner, plugin: $0, state: state) }
        }
    }
}

/// A chat's and an @tag's answers in the day's video, canned by what was asked, with a moment's
/// thought first: nothing goes to a server. Dinner comes as a choice card and the packing list as
/// a checklist card, each shown by a `redde_show` call (`ReplyCards`) as a live turn's are.
nonisolated struct DemoDayTransport: HermesTransport {
    /// The cards the dinner and packing answers show.
    static let dinnerCard = #"""
        {"cards": [{"type": "choice", "title": "Dinner tonight", "options": [
          {"title": "Lupa Trattoria", "detail": "Italian · ★ 4.6 · 0.4 mi · $$"},
          {"title": "Sushi Ko", "detail": "Japanese · ★ 4.7 · 0.9 mi · $$$"},
          {"title": "Big Pickle Deli", "detail": "Sandwiches · ★ 4.4 · 0.2 mi · $"}]}]}
        """#
    static let packingCard = #"""
        {"cards": [{"type": "checklist", "title": "Cabin weekend", "emoji": "🏕️", "subtitle": "Sat – Sun · Lake cabin", "verb": "packed", "groups": [
          {"name": "Clothes", "items": [{"text": "Swimsuits", "note": "×3", "done": true}, {"text": "Hoodies for the evenings", "note": "48° at night", "done": true}, "Rain jackets"]},
          {"name": "Food", "items": [{"text": "Coffee", "done": true}, "S'mores supplies", {"text": "Cooler and ice", "done": true}]},
          {"name": "Fun", "items": [{"text": "Board games", "done": true}, {"text": "Fishing rods", "note": "×2"}]}]}]}
        """#

    /// The 2.3 cut's cards (`make_day23.py`), dated today, at the story's times.
    nonisolated static func day(_ offset: Int = 0) -> String {
        let calendar = Calendar.current
        let p = calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: offset, to: .now) ?? .now)
        return String(format: "%04d-%02d-%02d", p.year ?? 2026, p.month ?? 1, p.day ?? 1)
    }

    /// What's on today, asked at 7:30: the walk is over, a free stretch before lunch, the dentist at 2:30.
    static var todayCard: String {
        let d = day()
        return """
        {"cards": [{"type": "agenda", "title": "Today", "date": "\(d)", "events": [
          {"title": "Walk Pickles", "start": "\(d)T07:00:00", "end": "\(d)T07:20:00", "calendar": "Family"},
          {"title": "School drop-off", "start": "\(d)T08:15:00", "end": "\(d)T08:40:00", "calendar": "Family"},
          {"title": "Team planning", "start": "\(d)T09:00:00", "end": "\(d)T10:00:00", "calendar": "Work"},
          {"title": "Lunch with Dana", "start": "\(d)T12:30:00", "end": "\(d)T13:15:00", "calendar": "Personal", "location": "Maple Table"},
          {"title": "Dentist", "start": "\(d)T14:30:00", "end": "\(d)T15:30:00", "calendar": "Family", "location": "\(DemoDay.dentistAddress)",
           "notes": "Bring the insurance card."},
          {"title": "Pick Milo up from soccer", "start": "\(d)T15:45:00", "end": "\(d)T16:15:00", "calendar": "Family"}]}]}
        """
    }

    /// Coffee near where the person is (made-up cafés on real streets of Burlington, VT).
    static let coffeeCard = #"""
        {"cards": [{"type": "places", "title": "Coffee near you", "places": [
          {"name": "Northbound Coffee", "category": "Coffee", "price": "$$", "rating": 4.7, "hours": "Open until 6 PM", "pick": true,
           "address": "96 Church Street, Burlington, VT", "latitude": 44.47845, "longitude": -73.21262},
          {"name": "Little Kettle Café", "category": "Café", "price": "$", "rating": 4.5, "closes": "3 PM",
           "address": "112 College Street, Burlington, VT", "latitude": 44.47716, "longitude": -73.21110},
          {"name": "Old Mill Roasters", "category": "Coffee and bakery", "price": "$$", "rating": "4.8", "open_until": "5 PM",
           "address": "205 Main Street, Burlington, VT", "latitude": 44.47575, "longitude": -73.21180}]}]}
        """#

    /// The afternoon's forecast, from 12 on (asked at 12:10): storms 2 to 5, worst at 3.
    static var rainCard: String {
        let d = day()
        let skies = ["partly_cloudy", "cloudy", "thunderstorm", "thunderstorm", "rain", "cloudy", "partly_cloudy", "partly_cloudy", "clear", "clear", "clear", "clear"]
        let temperatures = [61, 63, 62, 58, 57, 58, 59, 57, 55, 53, 52, 51], chances = [10, 30, 70, 80, 60, 25, 10, 5, 0, 0, 0, 0]
        let gusts = [8, 10, 22, 30, 24, 14, 10, 8, 6, 6, 5, 5]
        let hours = (0 ..< 12).map { i in
            #"{"time": "\#(d)T\#(String(format: "%02d", 12 + i)):00", "temperature": \#(temperatures[i]), "condition": "\#(skies[i])", "#
                + #""precipitation": \#(chances[i]), "gusts": \#(gusts[i])\#(12 + i >= 18 ? ", \"night\": true" : "")}"#
        }.joined(separator: ", ")
        let updated = ISO8601DateFormatter()
        updated.timeZone = .current
        let calendar = Calendar.current
        let stamp = updated.string(from: calendar.date(bySettingHour: 12, minute: 10, second: 0, of: .now) ?? .now)
        return """
        {"cards": [{"type": "weather", "place": "Burlington", "units": "F", "source": "From the forecast the agent looked up", "updated": "\(stamp)",
         "now": {"temperature": 61, "condition": "partly_cloudy", "high": 64, "low": 49, "feels_like": 60, "wind": "8 mph S", "humidity": 70, "precipitation": 10},
         "hours": [\(hours)],
         "days": [{"date": "\(d)", "high": 64, "low": 49, "condition": "thunderstorm", "precipitation": 80},
                  {"date": "\(day(1))", "high": 66, "low": 48, "condition": "clear"},
                  {"date": "\(day(2))", "high": 63, "low": 47, "condition": "partly_cloudy", "precipitation": 10},
                  {"date": "\(day(3))", "high": 58, "low": 45, "condition": "rain", "precipitation": 70}]}]}
        """
    }

    /// The email to the soccer coach, for the person to send.
    static let emailCard = #"""
        {"cards": [{"type": "review", "kind": "email", "title": "Email to send", "subtitle": "From your Gmail · as you", "action": "Send",
          "note": "Pickup is at 3:45 PM", "fields": [{"label": "To", "value": "Ana Okafor"},
          {"label": "Subject", "value": "Running late for pickup"},
          {"label": "Body", "value": "Hi Ana,\n\nThe dentist ran long, so I'll be about 15 minutes late for pickup. Could Milo wait with you?\n\nThanks so much!"}]}]}
        """#

    // MARK: Was this you? (`make_28_proactive.py`)

    static let securityAnswer = "Someone signed in to your **Cloudbox** account from Chrome on Windows, near Denver, at 9:14 this morning. Was that you?"
    static let securityCard = #"""
        {"cards": [{"type": "choice", "title": "Cloudbox sign-in", "options": [
          {"title": "Yes, that was me", "detail": "Sign-ins from that computer go quiet"},
          {"title": "No, it wasn't me", "detail": "Lock the account down in the Cloudbox app"}]}]}
        """#

    // MARK: Plan For It (`make_27_proactive.py`)

    private static var nextFriday: Date {
        Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 7, weekday: 6), matchingPolicy: .nextTime) ?? .now
    }

    /// The plan card, as the agent shows one: two picked to start, some for now, some for Friday.
    static var planCard: String {
        let at = ISO8601DateFormatter.string(from: nextFriday, timeZone: .current, formatOptions: [.withInternetDateTime])
        return #"""
        {"cards": [{"type": "plan", "title": "Driving to Montreal · Friday", "actions": [
          {"title": "Check the border and your car insurance", "why": "Crossing into Canada", "when": "now", "request": "Check what I need to drive into Canada, and whether my car insurance covers it", "picked": true},
          {"title": "Weather on the route", "why": "I-87 and A-15", "when": "now", "request": "Look up the weather on the drive to Montreal on Friday", "picked": true},
          {"title": "Packing list", "why": "Two nights, cold", "when": "now", "request": "Make me a packing list in Redde for two cold nights in Montreal"},
          {"title": "Leave-By alert", "why": "Traffic out of the city", "when": "\#(at)", "request": "Tell me when to leave for Montreal, with traffic"},
          {"title": "Tell Robin when you leave", "why": "A text drafted", "when": "\#(at)", "request": "Draft a text to Robin that we've left for Montreal"}]}]}
        """#
    }

    /// What the "now" picks come back as: Friday's weather on the way, and the packing list.
    static var planDoneCards: String {
        let friday = Calendar.current.startOfDay(for: nextFriday)
        let offset = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: friday).day ?? 4
        let d = day(offset)
        let skies = ["cloudy", "cloudy", "snow", "snow", "cloudy", "partly_cloudy", "partly_cloudy", "clear", "clear", "clear"]
        let temperatures = [29, 30, 31, 32, 34, 35, 36, 35, 33, 31], chances = [10, 20, 60, 50, 20, 10, 5, 0, 0, 0]
        let hours = (0 ..< 10).map { i in
            #"{"time": "\#(d)T\#(String(format: "%02d", 7 + i)):00", "temperature": \#(temperatures[i]), "condition": "\#(skies[i])", "precipitation": \#(chances[i])}"#
        }.joined(separator: ", ")
        return """
        {"cards": [{"type": "weather", "place": "Montreal", "units": "F", "source": "From the forecast the agent looked up",
         "hours": [\(hours)],
         "days": [{"date": "\(d)", "high": 36, "low": 24, "condition": "snow", "precipitation": 60},
                  {"date": "\(day(offset + 1))", "high": 33, "low": 21, "condition": "partly_cloudy", "precipitation": 10},
                  {"date": "\(day(offset + 2))", "high": 35, "low": 23, "condition": "clear"}]},
         {"type": "checklist", "title": "Montreal, two nights", "emoji": "🧳", "subtitle": "Fri – Sun · Cold", "verb": "packed", "groups": [
          {"name": "Papers", "items": [{"text": "Passports", "note": "×3"}, "Insurance card"]},
          {"name": "Warm things", "items": ["Winter coats", "Boots", "Hats and gloves"]},
          {"name": "The car", "items": ["Snow brush", "Snacks for the drive"]}]}]}
        """
    }

    /// What the "now" picks come back saying.
    static let planDoneAnswer = "**Border:** bring passports. Your car insurance covers Canada; keep the card handy.\n\n"
        + "**Route:** snow near the border mid-morning, clear by afternoon.\n\nI'll be back **Friday at 7** with when to leave."

    /// The tools Do These's "now" picks run, as steps.
    static func steps(for asked: String) -> [(name: String, preview: String)] {
        guard asked.contains("do these") else { return [] }
        return [("web_search", "what you need to drive into Canada"), ("web_search", "US car insurance in Canada"),
                ("web_search", "forecast I-87 and A-15, Friday")]
    }

    /// The card to show, if any, and the words.
    static func reply(to asked: String) -> (card: String?, answer: String) {
        // The Reddit video's "Was this you?" (`make_28_proactive.py`): the answer first, as the
        // notice's own words ask "if it was me".
        if asked.contains("yes, that was me") {
            return (nil, "Thanks! 👍 I'll stay quiet about sign-ins from that computer.")
        }
        if asked.contains("a security notice in my email") { return (securityCard, securityAnswer) }
        // The proactive App Preview's: Do These first (its note repeats the plan's words).
        if asked.contains("do these") {
            return (planDoneCards, planDoneAnswer)
        }
        if asked.contains("montreal") { return (planCard, "Here's what I can do for the drive. Tick what you want.") }
        // Follow-Through's cards, taken with Do It.
        if asked.contains("city electric") { return (nil, "City Electric, $84.20, due Thursday. Want a reminder Wednesday morning?") }
        if asked.contains("passport") { return (nil, "Milo's passport runs out February 20. Renewing takes a few weeks, so it's worth starting now.") }
        if asked.contains("budget review") { return (nil, "You promised Ana the signed copy by Friday, and it's still open. That's the one to bring up at 2.") }
        // The 2.3 cut's.
        if asked.contains("bike part") {
            return (nil, "Watching the order 👀 I'll look every hour and tell you when it ships. And I'll check back about the plumber tomorrow at 9.")
        }
        if asked.contains("tapped \"send\"") { return (nil, "Sent ✉️ I'll tell you when Ana writes back.") }
        if asked.contains("my day") { return (todayCard, "A full morning, a free stretch before lunch, and the dentist at 2:30. I'll tell you when to leave.") }
        if asked.contains("coffee") {
            return (coffeeCard, "**Northbound Coffee** is the pick: a few minutes' walk from you, by City Hall Park, and open till 6.")
        }
        if asked.contains("rain") { return (rainCard, "Yes: storms from about 2 to 5, worst around 3. Take the umbrella to the dentist. ☔️") }
        if asked.contains("ana") && asked.contains("late") { return (emailCard, "Here's the email. Nothing goes until you tap Send.") }
        if asked.contains("lupa") {
            return (nil, "Great pick! 🍝 Table for four at **Lupa Trattoria**, 7:00, at \(DemoDay.lupaAddress). I'll tell you when it's time to leave.")
        }
        if asked.contains("dinner") && !asked.contains("routine") { return (dinnerCard, "Three close by, all open now:") }
        if asked.contains("packing") { return (packingCard, "Here's the list for the cabin. Most of it is packed already!") }
        if asked.contains("garage") { return (nil, "Yep, it's shut. 🔒 I closed it at 8:12, after you drove off.") }
        if asked.contains("vet") {
            return (nil, "Done! 🐶 Pickles is booked in at the vet **tomorrow at 3:30**. It's on your calendar, and I'll remind you at 3.")
        }
        if asked.contains("routine") {
            return (nil, "Saved as a routine. I'll plan the week's dinners every Sunday at 5 and put the shopping on your list.")
        }
        return (nil, "On it!")
    }

    func stream(_ request: TurnRequest) -> AsyncThrowingStream<TurnEvent, Error> {
        let (card, answer) = Self.reply(to: request.userText.lowercased())
        return AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: .seconds(1.1))
                for step in Self.steps(for: request.userText.lowercased()) {
                    continuation.yield(.toolStarted(name: step.name, preview: step.preview, args: nil))
                    try? await Task.sleep(for: .milliseconds(500))
                    continuation.yield(.toolFinished(name: step.name, failed: false, output: nil))
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if let card {
                    continuation.yield(.toolStarted(name: ReplyCards.tool, preview: "cards", args: card))
                    try? await Task.sleep(for: .milliseconds(250))
                    continuation.yield(.toolFinished(name: ReplyCards.tool, failed: false, output: nil))
                }
                var rest = Substring(answer)
                while !rest.isEmpty, !Task.isCancelled {
                    let end = rest.firstIndex(of: " ").map { rest.index(after: $0) } ?? rest.endIndex
                    continuation.yield(.textDelta(String(rest[..<end])))
                    rest = rest[end...]
                    try? await Task.sleep(for: .milliseconds(70))
                }
                continuation.yield(.textFinal(answer))
                continuation.yield(.done)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
