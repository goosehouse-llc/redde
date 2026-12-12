#if DEBUG
#if canImport(AlarmKit)
import AlarmKit
#endif
import EventKit
import Foundation
import os
import UserNotifications
import WidgetKit

/// Debug-only launch hooks for screenshots, demos and live tests; none of this exists in release
/// builds. Every flag the app reads is listed here, and only here.
///
/// Launch arguments (`xcrun simctl launch <device> com.goosehouse.echo <flags>`):
/// - `-echo.demo`: seed the demo conversation. `-echo.demoShort` keeps its first exchange,
///   `-echo.demoTwo` its first two (ending on the checklist and table), `-echo.demoLong` seeds a
///   transcript many screens long, `-echo.demoLongTurn` a reply of 32 tool calls, `-echo.demoLibrary` adds a few local conversations
///   (`-echo.demoSaved`: the same as copies of conversations on the active Hermes server).
///   `-echo.demoStream [seconds]` plays the first exchange live, thinking and all (the promo
///   video); with a number, from an empty conversation, the question sent after that long.
/// - `-echo.demoHeavy [turns]`: a thread of long replies (32 turns of about 10,000 characters by
///   default), for measuring; with `-echo.fromReply`, opened as a reply's notification opens it. `-echo.pageBudget <characters>` overrides how much of a thread the
///   transcript lays out (`TranscriptPage`); 0 lifts the limit.
/// - `-echo.hitches`: log every frame the main thread made late (`FrameMonitor`). With `-echo.tour device`
///   the tour sends nothing, changes no setting and deletes the conversations the launch seeded. With
///   `-echo.autoScroll [seconds]`, the transcript (or list) scrolls up and back by itself, to measure;
///   with `-echo.autoOpen [times]`, the conversation and the shortest other one are opened in turn;
///   with `-echo.autoType "text"`, the text is typed into the composer a letter at a time; with
///   `-echo.tour`, the app goes through what people do in it by itself, each step measured;
///   `-echo.tour calendar` measures the start screen and Keep a Copy with the phone's calendar
///   (`-echo.demoCalendarEvents n` puts n events on the simulator's).
/// - `-echo.demoProjects`: fill the conversation list's Projects from a fixture (Dashboard connection).
///   Add `-echo.demoMarks` for rows marked working, needing you and unread (`ChatActivity`), and
///   `-echo.demoBots` for the Bots section, with a bot's chat open (Quill's) (`-echo.demoBotCount n`
///   for n bots, up to 12, where they fold, or 1 for the main profile alone; `-echo.demoPicture` gives Scout a picture from Hermes Desktop); with
///   `-echo.openGroup` its group chat is open, and `-echo.demoDraft` plays a bot's reply there as
///   it is written, and `-echo.groupVoice [bot]` the voice screen on the room (with that bot's reply being read; with
///   `-echo.demoDraft`, the sample reply read as it is written; with `-echo.demoRound`, a question
///   and the three bots answering it in turn).
/// - `-echo.defaultBot NAME`: Settings → General → Default Bot set to that bot's profile (`none` clears it).
/// - `-echo.demoAgents [profile]`: the agents video (`DemoAgents`): with `-echo.demoProjects -echo.demoBots
///   -displayName Sol`, each sample bot's chat opens from the Team row, answers are canned, and a hand-off to
///   Quill is played under Sol's reply. `-echo.spareAgent NAME`: Redde's demo agent saved as a server beside it.
/// - `-echo.demoCoders`: stand-ins for Claude Code and Codex saved as servers (`AcpDemoAgent.personas`).
///   `-echo.showTouches`: a ring where the screen is touched (`DemoTouches`), for the videos.
/// - `-echo.demoHosts`: replace any real endpoints with example hosts.
/// - `-echo.spareServer NAME`: a saved server of that name, not switched to, if there isn't one (UI tests
///   remove it from Servers).
/// - `-echo.demoLinkPreview`: link previews from made-up pages, with no network (`LinkPreviews.demo`).
/// - `-echo.flipLayout [seconds]`: the layout swapped under the chat, as opening or closing an iPhone
///   Duo swaps it, on the Darwin notification `LayoutFlip.notification` and every so many seconds.
/// - `-echo.demoKanban`: a sample Kanban board instead of the server's.
/// - `-echo.demoMade`: the Made page on sample pictures, pages, documents and files on the server
///   (`MadeItem.demo`), made by the sample bots (with `-echo.demoBots`), instead of the replies kept here;
///   `-echo.madeKind picture|page|document|serverFile` shows that kind alone.
/// - `-echo.demoGateway`: Settings → Gateway on sample data, with no server (and the row unlocked).
/// - `-echo.demoFiles`: Settings → Files on sample folders, with no server (and the row unlocked).
/// - `-echo.demoPlugin missing|old|off|there [restart]`: the notifications screen's plugin line on a
///   made-up server, with no Dashboard. Installing leaves it running; with `restart`, waiting for one.
/// - `-echo.demoChatControls`: the model menu's "This conversation" switches on sample data.
/// - `-echo.demoModels`: the model picker lists sample models, OpenRouter's among them, so its
///   search reaches OpenRouter's full list (read from openrouter.ai); `-echo.modelSearch <words>`
///   types them in the search box.
/// - `-echo.demoTodos`: a conversation in which the agent keeps a task list (the checklist under a reply).
/// - `-echo.demoPhoneShot`: a short conversation in which the agent has used the phone four
///   times (the Phone tools store screenshot).
/// - `-echo.demoPhone [settings]`: Phone tools switched on, each area set (in these settings
///   only: nothing of iOS's is asked for), and the agent using the phone played live: the
///   calendar, a reminder that Phone tools asks about for real, a photo found by what it
///   shows. With `reach`, a call and a message instead, the message in the real Messages
///   sheet. With `settings`, only the switches are set, to look at Settings → Phone tools.
/// - `-echo.demoFun <scene>`: a scene of the second Phone tools video, a day with the agent:
///   `morning` (the calendar, and a reminder asked about for real), `timer` (a real nine-minute
///   timer; Alarms has to be allowed already), `widget` (writes on the real widget), `photo`,
///   `look` (plays once voice mode's made-up camera has been opened: add `-echo.voiceView
///   -echo.voiceLook`), `reach` (a call and a message). Switches set as with `-echo.demoPhone`.
/// - `-echo.demoAudio`: a reply that came with a sound file (the player in the conversation).
/// - `-echo.demoDocument`: a reply that came with a Markdown file (a tile that opens in QuickLook),
///   then one that names its files by path (links that open them).
/// - `-echo.demoPage`: a reply with a page the agent made, live in the chat, with buttons that talk back.
/// - `-echo.demoCards`: a reply with a map (a walk), three places and the weather, then the time in Tokyo (`ReplyCards`).
///   `-echo.demoCards weather` (or `places`): that card alone. `-echo.demoCards purchase`: headphones to buy, as a purchase
///   card (`PurchaseCard`); its pictures are drawn on the phone, and show with `-linkPreviews YES`; `pricecheck`: one vacuum at six stores. `home`, `reminder`,
///   `compare`, `score`: the house downstairs (`HomeCard`), a timer, a reminder and a weekly message (`ReminderCard`), two
///   comparisons (`CompareCard`), games over, to come and being played (`ScoreCard`). `recipe`, `delivery`, `flight`,
///   `show`, `conversion`, `stock`: a pasta for four (`RecipeCard`), a package coming and one delivered (`DeliveryCard`),
///   a delayed flight and a trip of two (`FlightCard`), three titles to watch (`ShowCard`), miles, dollars and an oven
///   (`ConversionCard`), a share and three more (`StockCard`); all made up, the recipe's picture and the posters drawn
///   on the phone (shown with `-linkPreviews YES`).
/// - `-echo.demoAgenda`: what's on the calendar tomorrow, then the rest of the week with a free day, as agenda cards (`AgendaCard`); `-echo.demoAgenda tomorrow` the first alone.
///   `-agendaCalendars "(Family, Home)"` shows those calendars only; `-echo.screen calendars` opens Settings → Agent → Calendars.
/// - `-echo.demoBriefings`: the Week Ahead, a heads-up and a wrap-up in Briefings; `-echo.demoBriefings day`
///   a made-up daily meeting brief ahead of them (`DayBrief`: its calendar card from its own rows,
///   never the phone's calendar). `weather` puts a weather run first. `-echo.openBriefing` opens the first one a moment after launch.
/// - `-echo.demoApprovalCard <ask|coder|command|push|script|skill>`: an approval waiting, in words (`ApprovalSummary`);
///   `skill` is Coder's change put in place by the main agent, under the chat that asked for it (the store screenshot).
/// - `-echo.demoAsks`: cards answered with a tap: a review of a message, a choice of restaurants;
///   with `-echo.demoAsksMore`, a packing checklist and a booking form instead (`-echo.demoAsksListOnly`:
///   the list alone).
///   `-echo.demoAsksReviewOnly`: the email alone; `-echo.demoAsksBooking`: a text's review, then a booking's (rows).
/// - `-echo.demoPhotos [n]`: messages with two photos, one, and n (five by default), to look at
///   how pictures are set out together and at the full-screen viewer.
/// - `-echo.demoWidgets [leaving|day]`: fill the Home Screen widgets with sample data
///   (`DevHooks+Widgets.swift`: a question with choices and a command, a context about two thirds
///   full, the day, lists, goals, agents). `-echo.demoWidgets clear` empties Needs You and Context.
/// - `-echo.screen settings|sessions|setup|profiles|servers|model|tips|push|gateway|files`: open that
///   screen at launch (the last two want `-echo.demoGateway` and `-echo.demoFiles` without a server).
/// - `-echo.screen comingUp`: Agent Activity on its Coming Up tab (2.4); with `-echo.demoComingUp`,
///   a made-up day around now instead of the server's jobs (`ComingUpDemo`).
/// - `-echo.pushLink <link>`: open a pairing link for notifications, as the Camera would.
///   `-push.relay <url>` points the app at another push relay (the lab's, on this Mac).
/// - `-echo.demoNotify [seconds]`: ask to send notifications, then post one that many seconds
///   later (twelve by default), for the test that closes the app and taps it.
/// - `-echo.demoLeaveBy [seconds]`: a Leave-By Alert for a made-up dentist's appointment (leave in five
///   minutes, 25 minutes by car), posted that many seconds after launch (three by default), as a banner
///   over the screen (App Store screenshots; notifications must be allowed already).
/// - `-echo.leaveByTest`: on the simulator only, two test events in its calendar (one at a street
///   address 90 minutes from now, one in a room), Leave-By Alerts on by car, one run, and the
///   alerts pending in the log (category leaveby). `-echo.leaveByClean` deletes the test events,
///   logs what is pending once the calendar's change has been followed, and turns the switch off.
///   `-echo.screen location` opens Settings → Your Day → Location, with Leave-By Alerts; `-echo.screen headsUps`
///   the Heads-Ups page, where they are too.
/// - `-echo.demoPlanned`: Planned (and Coming Up) with a made-up week, phone alarms and reminders included.
///   With `-echo.plannedEnd`, the page opens at its end (what is paused, All Scheduled Jobs).
/// - `-echo.settingsAnchor [icloud|plugin|day|<page>]`: open Settings on Agent's context and memory files,
///   General's Sync with iCloud, the Redde Plugin row, or any page by its `SettingsPage` name
///   (`connection`, `general`, `chatList`, `carPlay`…). `-echo.screen dailyJobs|location|chatListCards`
///   open the 2.4 tidy's pages on their own.
/// - `-echo.expandAppIcons`: open Settings' app icon grid.
/// - `-echo.expandChatBackground`: open Settings › Appearance › Chat background (with `-echo.settingsAnchor appearance`).
/// - `-echo.draft "text"`: type a question into a focused composer (keyboard screenshots).
///   `-echo.clearDrafts` forgets every conversation's unsent draft first (UI tests).
///   `-echo.forget "title"` deletes the saved conversations whose title starts so (a UI test's
///   own, which the list can't always reach: a message still waiting to go closes it).
/// - `-echo.ask "text"`: send a question at launch (the lab, screenshots of a live reply).
///   `-echo.fresh` starts on a new conversation first.
/// - `-echo.share "text"`: the text arrives as from the share sheet; `-echo.shareNew "text"` with
///   its "New conversation" on. `-echo.siriDraft "text"`: as Siri's "draft a message" (in a new
///   conversation with `-siriDraftsInNewConversation YES`).
/// - `-echo.voiceView`: open voice mode without listening. `-echo.voiceDemo ["<words>"]` poses it mid-listen;
///   with `-echo.voiceDemoPhase speaking`, mid-reply instead (the words are the reply's), for screenshots;
///   `-echo.autoVoice` opens it and starts listening (`-echo.handsFree` with it: hands-free, so a
///   live call stays up after its first answer, to measure; `-echo.demoCallBar` alone: the bar with
///   no call under it, for pictures and `CallBarUITests`). More poses for the promo video:
///   `-echo.voiceDemoPhase thinking`; `-echo.voiceDemoPhase follow` (the pose follows the conversation
///   played into it, as `-echo.demoCall` does); `-echo.voiceDemoCall` (on a call: "On a call" while
///   listening); `-echo.voiceDemoSaid "<words>"` (speaking, the call's voice's words as its caption);
///   `-echo.voiceDemoReveal <seconds a word>` (the words come in a word at a time).
/// - `-echo.demoCall story [seconds]`: on a live call, a bedtime story asked for after that many
///   seconds and its answer written a word at a time (`Conversation.streamCallDemo`), for voice mode
///   posed with `-echo.voiceDemoPhase follow`.
/// - `-echo.demoDay [morning|week|ideas|evening|home|dinner|packing|routine|watch|today|coffee|rain|approval|afternoon|leave|email|watchask|traffic|shipped]`: the "A day with Redde" video
///   (`DemoDay`), with `-echo.demoProjects -echo.demoBots -displayName Sol`: the agents Sol, Home and
///   Coder, a day's chats, canned answers to chats and @tags, sample Agent Activity and Plugin
///   Updates, and the scene's briefings, ideas, notification or sheet. `-echo.demoDayAt <seconds>`:
///   when the morning's heads-up or Home's notification comes. With it, `-echo.screen
///   activity|pluginUpdates|triggers` opens Agent Activity, Plugin Updates or Triggers from Your
///   iPhone in a sheet.
/// - `-echo.demoBoard [clear]`: write on the agent's widget as its phone tool does (a day's plan
///   now, and a line that takes over in a minute), to look at it on the Home Screen.
/// - `-echo.demoAlarm [seconds]`: set a timer as the phone tool does (thirty seconds by default;
///   Alarms has to be allowed already), to look at its countdown and at what rings.
///   `-echo.demoAlarm clear` cancels every alarm and timer iOS holds for Redde.
/// - `-echo.liveEndpoint <url>`: GPT-Live calls go to a stand-in for OpenAI's sessions at that
///   address (scripts/live-standin.py), with no key, instead of to OpenAI. `-echo.liveMeasure`:
///   how long each step of setting a call up took, and every ten seconds what the call costs the
///   phone (CPU, memory), in Library/Caches/live-measure.log.
/// - `-echo.voiceLook`: give voice mode a made-up camera (`DemoEye`), since the simulator has
///   none: the camera button shows, and a question asked with it on goes with a drawn picture.
/// - `-echo.dictation`: listen with the transcriber an iPhone 11 or SE 2 gets (`Transcriber`),
///   on a device that has the newer one too.
/// - Any `-echo.` flag keeps this version's "What's New" sheet from showing.
/// - `-echo.screen aheadOfYourDay`: Ahead of Your Day's sheet (`AheadOfYourDay`).
/// - `-echo.switchProfile <name>`: switch profile five seconds after launch.
/// - `-echo.ringMe <profile> <seconds>`: that agent calls ("default" the main one) that many seconds
///   after launch, as if its push had come (`AgentCalls.ring`): CallKit without the relay. Calls
///   must be on (Settings → Notifications → Calls from Agents).
/// - `-echo.askProfile <name>`: what Siri's "Ask <name> in Redde" does, at launch: the name is
///   made known, then voice mode is asked for on that profile ("default" is the main one).
/// - `-echo.dropHint`: show the outline a drag over the chat brings up, without a drag.
/// - `-echo.demoTasks [n|run]`: a Live Activity for a job with a six-task list, `n` of them done
///   (or one more every few seconds with `run`), to look at the progress on the Lock Screen.
/// - `-echo.demoApproval`: a Live Activity with a command waiting for a yes or no, to look at
///   its buttons on the Lock Screen; the activity then shows which one was pressed.
/// - `-echo.slowMotion <factor>`: stretch a conversation opening out of its row or card
///   (`OpeningCover`) by that much, to look at it a frame at a time.
/// - `-echo.setupCode <setup link, either form>`: open that setup link at launch, as if it had been
///   scanned (the simulator has no camera).
/// - `-echo.testServer <name> <Dashboard URL> <username>`: add a server with that name if there's
///   none (its password from `ECHO_TEST_SERVER_PASSWORD`). `-echo.switchServer <name>` switches to
///   a server by name five seconds after launch.
///
/// Environment (`SIMCTL_CHILD_<NAME>=value`, so secrets stay out of arguments and logs; an empty
/// value deletes): `ECHO_TEST_SERVE_PASSWORD`, `ECHO_TEST_GATEWAY_KEY`, `ECHO_TEST_ACP_TOKEN` (the agent bridge's), `ECHO_TEST_PROFILE_KEY`
/// (the selected profile's Hermes API key). `ECHO_TEST_SERVE_SIGNIN`, empty, forgets a browser
/// sign-in to the Dashboard (there is nothing to set it to: signing in takes the browser).
/// `ECHO_TEST_API_BOT`, "<profile>:<its API key>", adds a bot for the Hermes API alone.
///
/// Settings can also be set for one launch with their UserDefaults keys, e.g. `-transport hermesServe`.
///
/// The watch app has a few of its own (`-echo.connection`, `-echo.ask`, `-echo.preview`), described
/// where they are read, in `Watch/EchoWatchApp.swift`.
enum DevHooks {
    private static let args = CommandLine.arguments

    static func has(_ flag: String) -> Bool { args.contains(flag) }

    /// The argument after `flag`, if there is one.
    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Any demo or screen flag: an App Store capture or a test, which the "What's New" sheet
    /// must not cover.
    static var screenshotRun: Bool { args.contains { $0.hasPrefix("-echo.") } }

    static var demoKanban: Bool { has("-echo.demoKanban") }
    static var demoProjects: Bool { has("-echo.demoProjects") }
    static var demoMarks: Bool { has("-echo.demoMarks") }
    static var demoBots: Bool { has("-echo.demoBots") }
    static var demoGateway: Bool { has("-echo.demoGateway") }
    static var demoChatControls: Bool { has("-echo.demoChatControls") }
    static var demoModels: Bool { has("-echo.demoModels") }
    static var demoFiles: Bool { has("-echo.demoFiles") }
    static var expandAppIcons: Bool { has("-echo.expandAppIcons") }
    static var expandChatBackground: Bool { has("-echo.expandChatBackground") }
    static var voiceDemo: Bool { has("-echo.voiceDemo") }
    /// `-echo.voiceDemoPhase speaking`: the voice demo posed speaking rather than listening.
    static var voiceDemoSpeaking: Bool { value("-echo.voiceDemoPhase") == "speaking" }
    static var settingsAnchor: Bool { has("-echo.settingsAnchor") }

    /// The conversations there were before any hook seeded one: what `-echo.tour device` leaves.
    @MainActor static var conversationsAtLaunch: Set<UUID> = []

    /// The launch-time hooks that don't touch a view's own state: demo content, example hosts,
    /// test credentials and the delayed profile switch.
    @MainActor
    static func applyAtLaunch(conversation: Conversation, settings: Settings) {
        conversationsAtLaunch = Set(conversation.storeForContext.summaries.map(\.id))
        if has("-echo.demo") { conversation.seedDemo() }
        if has("-echo.demoShort") { conversation.keepFirstMessages(2) }
        if has("-echo.demoTwo") { conversation.keepFirstMessages(4) }
        // What the first reply wrote between its tool calls (`WorkingNote`), for the chat to show.
        if has("-echo.demoNotes") { conversation.seedWorkingNoteDemo() }
        // A message quoting the first reply, the last one quoted in the composer, and suggested replies.
        if has("-echo.demoQuote") { conversation.seedQuoteDemo(far: has("-echo.demoQuoteFar")) }
        if has("-echo.demoLibrary") { conversation.seedDemoLibrary() }
        // A reply with a connection's details in a table (ReplyActionsUITests).
        if has("-echo.demoTable") { conversation.seedTableDemo() }
        // Replies with React components to draw (ReactArtifactUITests); `-echo.demoReactFresh`
        // starts the counter's saved count over.
        if has("-echo.demoReactFresh") { _ = ArtifactStorage.shared.answer(["op": "delete", "space": "name-TapCounterDemo", "key": "count"]) }
        if has("-echo.demoReact") { conversation.seedReactDemo() }
        // Pages loading their charts from a CDN, drawn from the app's copies (ChartPagesUITests).
        if has("-echo.demoCharts") { conversation.seedChartsDemo() }
        // A reply that called an MCP tool with a screen of its own (McpAppUITests).
        if has("-echo.demoMcpApp") { conversation.seedMcpAppDemo() }
        // A trip on a map, from a ```geojson block and from a map card with stops (MapTripUITests).
        if has("-echo.demoMaps") { conversation.seedMapsDemo() }
        // A packing list pinned at the top of the chat list (PinnedCardUITests: Unpin without a swipe).
        if has("-echo.demoPin"),
           case let .checklist(list)? = ReplyCards.parse(try? JSONValue.parse(Data(#"{"cards": [{"type": "checklist", "title": "Beach packing", "emoji": "🏕️", "items": [{"text": "Sunscreen"}, {"text": "Towels"}, {"text": "Snacks"}]}]}"#.utf8))).first {
            PinnedCards.shared.pin(.checklist(list), title: list.title, conversation: nil, agent: nil)
        }
        #if os(iOS)
        if has("-echo.demoWidgets") { seedWidgets() }
        #endif
        if has("-echo.demoSaved") { conversation.seedDemoLibrary(savedFrom: settings.activeServerID) }
        if has("-echo.clearDrafts") { Drafts.shared.removeAll() }
        if let prefix = value("-echo.forget") {
            Task {
                // After the last conversation has loaded: a load still under way would bring it back.
                await conversation.initialLoad?.value
                for record in conversation.storeForContext.summaries where record.title.hasPrefix(prefix) {
                    conversation.delete(id: record.id)
                }
            }
        }
        // The Projects section only shows on the Dashboard connection.
        if demoProjects { settings.transport = .hermesServe }
        // Settings → General → Default Bot set to that bot's profile ("none" for the main agent).
        if let name = value("-echo.defaultBot") { settings.defaultBotHere = name == "none" ? nil : name }
        if demoBots {
            if !DemoDay.on, !DemoAgents.on { conversation.seedBotDemo() }   // (the day's and agents' videos open their own)
            BotDirectory.shared.set(ConversationsList.demoBots, key: settings.connectionKey)
            #if canImport(UIKit)
            if has("-echo.demoPicture") { BotPictures.shared.seed("scout", BotPictures.demoPicture) }
            #endif
        }
        // `-echo.demoAwayBots`: the app on a bridge, a Hermes server "Home" saved beside it whose
        // bots the list keeps with All Servers on (`ConversationsList.awayBots`).
        if has("-echo.demoAwayBots") {
            let home = settings.demoHomeServer()
            BotDirectory.shared.set(ConversationsList.demoBots, key: "\(home.uuidString)|")
        }
        if has("-echo.demoLong") { conversation.seedLongDemo() }
        if has("-echo.demoLongTurn") { conversation.seedLongTurnDemo() }
        if has("-echo.demoTodos") { conversation.seedTodoDemo() }
        if has("-echo.demoPhoneShot") { conversation.seedPhoneShotDemo() }
        if has("-echo.demoPhone") {
            var tools = PhoneToolsSettings()
            tools.on = true
            for (area, access) in [(DeviceArea.calendar, PhoneToolsSettings.Access.allow), (.reminders, .ask), (.contacts, .ask), (.photos, .allow), (.files, .ask),
                                   (.alarms, .ask), (.widget, .allow), (.people, .allow), (.health, .allow), (.home, .allow)] {
                tools.set(area, access)
            }
            for kind in [HealthKind.steps, .distance, .activeEnergy, .exerciseMinutes, .restingHeartRate, .heartRateVariability, .sleep, .workouts] {
                tools.share(kind, true)
            }
            settings.phoneTools = tools
            if value("-echo.demoPhone") != "settings" { conversation.streamPhoneDemo(reach: value("-echo.demoPhone") == "reach") }
        }
        if let scene = value("-echo.demoFun") {
            var tools = PhoneToolsSettings()
            tools.on = true
            for area in DeviceArea.allCases { tools.set(area, area == .reminders ? .ask : .allow) }
            settings.phoneTools = tools
            conversation.streamFunDemo(scene)
        }
        if value("-echo.demoCall") == "story" {
            let at = args.firstIndex(of: "-echo.demoCall").map { $0 + 2 }
            let delay = at.flatMap { $0 < args.count ? Double(args[$0]) : nil } ?? 3
            conversation.streamCallDemo(after: delay)
        }
        DemoDay.applyAtLaunch(conversation: conversation, settings: settings)
        DemoAgents.applyAtLaunch(conversation: conversation, settings: settings)
        #if os(iOS)
        DemoTouches.install()
        #endif
        if has("-echo.demoAudio") { conversation.seedAudioDemo() }
        if has("-echo.demoDocument") { conversation.seedDocumentDemo() }
        if has("-echo.demoPage") { conversation.seedPageDemo() }
        if has("-echo.demoDesign") { conversation.seedDesignDemo() }
        if has("-echo.demoCards") { conversation.seedCardsDemo(only: value("-echo.demoCards")) }
        // `-echo.demoUpNext`: the Up Next tile on, with "Lunch with Ana" 25 minutes from now put on
        // the simulator's calendar (grant access first: simctl privacy <sim> grant calendar <bundle>).
        if has("-echo.demoUpNext") {
            settings.todayUpNext = true
            let store = EKEventStore()
            if EKEventStore.authorizationStatus(for: .event) == .fullAccess, let calendar = store.defaultCalendarForNewEvents {
                let start = Date.now.addingTimeInterval(25 * 60)
                let found = store.events(matching: store.predicateForEvents(withStart: start.addingTimeInterval(-3600), end: start.addingTimeInterval(3600), calendars: nil))
                if !found.contains(where: { $0.title == "Lunch with Ana" }) {
                    let event = EKEvent(eventStore: store)
                    event.title = "Lunch with Ana"
                    event.location = "Rossio Roasters"
                    event.startDate = start
                    event.endDate = start.addingTimeInterval(3600)
                    event.calendar = calendar
                    try? store.save(event, span: .thisEvent)
                }
            }
            CalendarUpNext.shared.refresh()
        }
        // `-echo.demoCalendarEvents n`: n events on the simulator's calendar over the past week and
        // the coming two months (titles "Perf seed: …"), for `-echo.tour calendar`; made once, and
        // taken away again with 0.
        if let count = value("-echo.demoCalendarEvents").flatMap(Int.init) { seedCalendarEvents(count) }
        if has("-echo.demoAgenda") { conversation.seedAgendaDemo(tomorrowOnly: value("-echo.demoAgenda") == "tomorrow") }
        if has("-echo.demoAsks") { conversation.seedAsksDemo(more: has("-echo.demoAsksMore")) }
        if let kind = value("-echo.demoApprovalCard") { conversation.seedApprovalDemo(kind) }
        if has("-echo.demoPhotos") { conversation.seedPhotoDemo(count: value("-echo.demoPhotos").flatMap(Int.init) ?? 5) }
        if has("-echo.demoWidgets") {
            ContextReading.clear()
            if value("-echo.demoWidgets") == "clear" {
                NeedsYou.clear()
            } else {
                // (Needs You's requests are `seedWidgets`'.)
                StatusWidgets.reading(ContextReading(used: 84_600, window: 128_000, title: "Move the blog to the new site", date: .now))
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        if has("-echo.demoHeavy") { conversation.seedHeavyDemo(turns: value("-echo.demoHeavy").flatMap(Int.init) ?? 32) }
        // As a tap on the newest reply's notification opens it: from the reply's first line.
        if has("-echo.fromReply") { conversation.readFromReply = conversation.id.uuidString }
        if has("-echo.demoBoard") {
            AgentBoard.clear()
            if value("-echo.demoBoard") != "clear" {
                AgentBoard.put(AgentBoard(title: "Today", text: "9:30 standup\n12:15 lunch with Dana\nLeave by 4:40 for the vet", from: .now))
                AgentBoard.put(AgentBoard(title: "Leave now", text: "The vet is 20 minutes away and it is raining.",
                                          from: .now.addingTimeInterval(60), until: .now.addingTimeInterval(180)))
            }
            WidgetCenter.shared.reloadTimelines(ofKind: AgentBoard.widgetKind)
        }
        #if os(iOS)
        if has("-echo.demoAlarm") {
            if value("-echo.demoAlarm") == "clear" {
                for alarm in (try? AlarmManager.shared.alarms) ?? [] { try? AlarmManager.shared.cancel(id: alarm.id) }
                AlarmTrace.note("cleared; holds \((try? AlarmManager.shared.alarms).map(AlarmTrace.describe) ?? "unreadable")")
            } else {
                let seconds = value("-echo.demoAlarm").flatMap(Double.init) ?? 30
                Task { _ = try? await DeviceAlarms().set(.object(["title": .string("Pasta"), "minutes": .number(seconds / 60)])) }
            }
        }
        #endif
        // `-echo.demoLeaveBy [seconds]`: the dentist's Leave-By Alert, as `LeaveByAlerts` posts one
        // (leave in five minutes, 25 minutes by car), that many seconds after launch (three by default),
        // with Redde in front: a banner over what is on the screen (the store screenshot).
        if has("-echo.demoLeaveBy") {
            let wait = value("-echo.demoLeaveBy").flatMap(Double.init) ?? 3
            Task {
                let center = UNUserNotificationCenter.current()
                guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
                try? await Task.sleep(for: .seconds(wait))
                let minute = Calendar.current.dateInterval(of: .minute, for: .now)?.start ?? .now
                let leave = minute.addingTimeInterval(5 * 60), start = leave.addingTimeInterval(25 * 60)
                let content = LeaveTime.content(event: "Dentist", startsAt: start, leave: leave, travel: 25 * 60, mode: .driving,
                                                worked: minute, saying: .distantPast)
                content.categoryIdentifier = LeaveBy.mapsCategory
                content.sound = .default
                try? await center.add(UNNotificationRequest(identifier: LeaveBy.alertID(event: "Dentist", start: start), content: content, trigger: nil))
            }
        }
        if has("-echo.demoNotify") {
            let wait = value("-echo.demoNotify").flatMap(Double.init) ?? 12
            Task {
                let center = UNUserNotificationCenter.current()
                guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
                let content = UNMutableNotificationContent()
                content.title = "Redde"
                content.body = "A notification to tap"
                try? await center.add(UNNotificationRequest(identifier: "redde.demo", content: content,
                                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
        }
        #if targetEnvironment(simulator)
        if has("-echo.leaveByTest") { Task { await LeaveByTest.seed(settings: settings) } }
        if has("-echo.leaveByClean") {
            Task {
                await LeaveByTest.clean()
                // The calendar's change takes the alerts of the events gone; then the switch goes off.
                try? await Task.sleep(for: .seconds(6))
                await LeaveByTest.logPending()
                settings.leaveByAlerts = false
            }
        }
        #endif
        if has("-echo.demoApproval") {
            TurnActivity.shared.start(question: "Clear out the old build folders", agent: settings.headerTitle)
            TurnActivity.shared.tool("terminal")
            TurnActivity.shared.needsApproval(ApprovalRequest(id: "demo", command: "rm -rf ~/builds/2025-*", description: nil,
                                                              choices: ["once", "session", "always", "deny"]))
            #if os(iOS)
            ApprovalAnswer.deliver = { _, choice in
                TurnActivity.shared.finish(reply: choice == "deny" ? "Denied. Nothing was removed." : "Approved (\(choice)).")
            }
            #endif
        }
        if has("-echo.demoTasks") {
            // "3": that many of the six done, and it stays so. "run": one more every few seconds.
            let titles = ["Export the posts", "Set up the new theme", "Import the posts", "Redirect the old addresses",
                          "Check every link", "Switch the domain over"]
            func list(done: Int) -> [TodoItem] {
                titles.enumerated().map { i, title in
                    TodoItem(id: "\(i + 1)", content: title, status: i < done ? .completed : i == done ? .inProgress : .pending, parent: nil)
                }
            }
            let start = min(max(value("-echo.demoTasks").flatMap(Int.init) ?? 0, 0), titles.count)
            TurnActivity.shared.start(question: "Move the blog to the new site", agent: settings.headerTitle)
            TurnActivity.shared.tool("terminal")
            TurnActivity.shared.tasks(list(done: start))
            if value("-echo.demoTasks") == "run" {
                Task {
                    for done in 1 ... titles.count {
                        try? await Task.sleep(for: .seconds(4))
                        TurnActivity.shared.tasks(list(done: done))
                    }
                    try? await Task.sleep(for: .seconds(2))
                    TurnActivity.shared.finish(reply: "The blog is on the new site, and the old addresses lead to it.")
                }
            }
        }
        if has("-echo.demoStream") { conversation.streamDemo(askingAfter: value("-echo.demoStream").flatMap(Double.init)) }
        if let name = value("-echo.spareServer"), !settings.servers.contains(where: { $0.name == name }) {
            _ = settings.addServer(name: name)
        }
        // `-echo.spareAgent NAME`: Redde's demo agent saved as a server of that name, not switched to.
        if let name = value("-echo.spareAgent"), !settings.servers.contains(where: { $0.name == name }) {
            var agent = HermesServer(id: UUID(), name: name, transport: .acp)
            agent.acpURL = AcpEndpoint.demoAddress
            settings.servers.append(agent)
        }
        // `-echo.demoCoders`: stand-ins for Claude Code and Codex (`AcpDemoAgent.personas`), each
        // saved as an Other Agents server of its own, not switched to.
        if has("-echo.demoCoders") {
            for (id, name) in AcpDemoAgent.personas.sorted(by: { $0.value < $1.value }) where !settings.servers.contains(where: { $0.name == name }) {
                var agent = HermesServer(id: UUID(), name: name, transport: .acp)
                agent.acpURL = AcpEndpoint.demoAddress
                agent.acpAgent = id
                settings.servers.append(agent)
            }
            // Their names from the start (as a connected agent's are), not only once they've said.
            for (id, name) in AcpDemoAgent.personas {
                if let socket = AcpEndpoint.make(address: AcpEndpoint.demoAddress, agent: id, token: nil, folder: nil)?.socketURL {
                    settings.acpAgentNames[socket.absoluteString] = name
                }
            }
        }
        if has("-echo.demoHosts") {
            settings.gatewayURL = "https://redde.home.example:8642"
            settings.serveURL = "http://redde.home.example:9119"
            settings.serveUsername = "redde"
            settings.fastLaneURL = "http://llama.home.example:11500"
            settings.fastLaneModel = "qwen36-35b-a3b"
        }
        // `-echo.serverName NAME`: the server in use renamed (2026-11-22: the agents video's Hermes
        // server had come out "Home", beside Claude Code and Codex).
        if let name = value("-echo.serverName") { settings.renameServer(settings.activeServerID, to: name) }

        // `-transport` from a test is the active server's own connection too: the record keeps
        // the kind the last test left on it (an agent), and Setup reads the record's.
        if let raw = value("-transport"), let kind = Transport(rawValue: raw), settings.activeServer?.transport != kind {
            settings.transport = kind
        }

        let env = ProcessInfo.processInfo.environment
        if let v = env["ECHO_TEST_SERVE_PASSWORD"] { Keychain.write(.serveDashboardPassword, value: v) }
        if env["ECHO_TEST_SERVE_SIGNIN"] == "" { Keychain.delete(.serveSignIn) }
        if let v = env["ECHO_TEST_GATEWAY_KEY"] { Keychain.write(.gatewayAPIKey, value: v) }
        if let v = env["ECHO_TEST_ACP_TOKEN"] { Keychain.write(.acpToken, value: v) }
        if let v = env["ECHO_TEST_PROFILE_KEY"], let profile = settings.profileName {
            Keychain.write(account: Keychain.profileAccount(profile), value: v)
        }
        // A bot for the Hermes API alone, "<profile>:<its API key>" (`APIBot`).
        if let v = env["ECHO_TEST_API_BOT"], let colon = v.firstIndex(of: ":") {
            let profile = String(v[..<colon])
            Keychain.write(account: Keychain.profileAccount(profile, server: settings.activeServerID.uuidString), value: String(v[v.index(after: colon)...]))
            if !settings.apiBotsHere.contains(where: { $0.profile == profile }) { settings.apiBotsHere.append(APIBot(profile: profile, title: profile.capitalized)) }
        }

        if let i = args.firstIndex(of: "-echo.testServer"), i + 3 < args.count {
            let name = args[i + 1]
            if !settings.servers.contains(where: { $0.name == name }) {
                let id = settings.addServer(name: name)
                let original = settings.activeServerID
                settings.activateServer(id)
                settings.transport = .hermesServe
                settings.serveURL = args[i + 2]
                settings.serveUsername = args[i + 3]
                if let password = env["ECHO_TEST_SERVER_PASSWORD"] { Keychain.write(.serveDashboardPassword, value: password) }
                settings.activateServer(original)
            }
        }
        if let name = value("-echo.switchServer") {
            Task {
                try? await Task.sleep(for: .seconds(5))
                if let target = settings.servers.first(where: { $0.name == name || $0.title == name }) {
                    ServerSwitcher.switchTo(target.id, conversation: conversation)
                }
            }
        }

        // `-echo.keychainReport`: which saved server has which secret stored, yes or no, never
        // the value, in Library/Caches/keychain-report.log (Skills greyed out on Marta, 2026-10-26).
        if has("-echo.keychainReport") {
            var lines = ["active \(Keychain.activeServerID ?? "none")"]
            for server in settings.servers {
                let id = server.id.uuidString
                func stored(_ item: Keychain.Item) -> String { Keychain.read(account: Keychain.account(item, server: id)) == nil ? "no" : "yes" }
                lines.append("\(id) \(server.serveURL) \(server.serveUsername): password \(stored(.serveDashboardPassword)), sign-in \(stored(.serveSignIn)), API key \(stored(.gatewayAPIKey))")
            }
            lines.append("unscoped password \(Keychain.read(account: Keychain.Item.serveDashboardPassword.rawValue) == nil ? "no" : "yes")")
            LiveMeasure.write(lines.joined(separator: "\n"), to: "keychain-report.log")
        }

        #if os(iOS)
        // `-echo.ringMe <profile> <seconds>`: an agent's call, without the relay.
        if let at = args.firstIndex(of: "-echo.ringMe"), at + 1 < args.count {
            let profile = args[at + 1]
            let delay = at + 2 < args.count ? Double(args[at + 2]) ?? 5 : 5
            Task {
                try? await Task.sleep(for: .seconds(delay))
                AgentCalls.shared.ring(from: profile, saying: "This is a test call from Redde. The garage door has been open for an hour.")
            }
        }
        #endif

        if let name = value("-echo.askProfile") {
            ProfileCatalog.keep(named: name)
            LaunchRouter.shared.requestVoice(handsFree: false, profile: name)
        }

        // The simulator can't tap the picker, so this checks that open screens follow a switch.
        if let name = value("-echo.switchProfile") {
            Task {
                try? await Task.sleep(for: .seconds(5))
                settings.hermesProfile = name == "default" ? "" : name
                conversation.reset()
            }
        }
    }

    /// `-echo.demoCalendarEvents n`: tops the simulator's calendar up to n events titled
    /// "Perf seed: …", spread over the past week and the coming two months, three a day or so; 0
    /// takes them away. (Not "Redde …": the on-device tests search the calendar for "Redde test".)
    private static func seedCalendarEvents(_ count: Int) {
        let store = EKEventStore()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let calendar = store.defaultCalendarForNewEvents else { return }
        let day = Calendar.current.startOfDay(for: .now)
        let from = day.addingTimeInterval(-7 * 86400), to = day.addingTimeInterval(61 * 86400)
        let seeded = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            .filter { $0.title?.hasPrefix("Perf seed: ") == true }
        if count == 0 {
            for event in seeded { try? store.remove(event, span: .thisEvent, commit: false) }
            try? store.commit()
            return
        }
        let have = seeded.count
        guard have < count else { return }
        let span = to.timeIntervalSince(from)
        for i in have ..< count {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = "Perf seed: Meeting \(i)"
            event.location = "Room \(i % 12), 200 East Robinson St, Orlando, FL"
            event.notes = "Agenda for meeting \(i): the plan, the numbers, and what comes next."
            // Spread evenly, at a quarter hour between 8 AM and 6 PM.
            let at = from.addingTimeInterval(span * Double(i) / Double(count))
            let start = Calendar.current.startOfDay(for: at).addingTimeInterval(Double(8 * 3600 + (i * 37 % 40) * 900))
            event.startDate = start
            event.endDate = start.addingTimeInterval(i % 5 == 0 ? 3600 : 1800)
            try? store.save(event, span: .thisEvent, commit: false)
        }
        try? store.commit()
    }
}

#if targetEnvironment(simulator)
/// `-echo.leaveByTest` and `-echo.leaveByClean`: test events in the simulator's own calendar, for
/// Leave-By Alerts (`LeaveByAlerts`). Their titles start with `prefix`; nothing else is touched.
@MainActor
enum LeaveByTest {
    static let prefix = "Redde Test: "
    private static let log = Logger(subsystem: "com.goosehouse.echo", category: "leaveby")

    static func seed(settings: Settings) async {
        guard await DeviceCalendar.allowed(.event) else { return log.notice("test: no calendar access") }
        await clean()
        let store = EKEventStore()
        guard let calendar = store.defaultCalendarForNewEvents else { return log.notice("test: no calendar") }
        let start = Date(timeIntervalSince1970: (Date.now.addingTimeInterval(90 * 60).timeIntervalSince1970 / 300).rounded() * 300)
        for (title, place) in [("Dentist", "200 East Robinson St, Orlando, FL 32801"), ("Standup", "Office · Room 4")] {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = prefix + title
            event.location = place
            event.startDate = start
            event.endDate = start.addingTimeInterval(3600)
            do { try store.save(event, span: .thisEvent) } catch { log.notice("test: not saved \(error.localizedDescription, privacy: .public)") }
        }
        LeaveTime.setMode(.driving)
        // Notifications quietly allowed (provisional), with no prompt for a test to tap.
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .provisional])
        settings.leaveByAlerts = true
        await LeaveByAlerts.shared.turned(on: true)
        await logPending()
        log.notice("test: next \(LeaveByAlerts.shared.next.map { "\($0.title) \($0.leave.formatted())" } ?? "none", privacy: .public); missing \(LeaveByAlerts.shared.missing.count)")
    }

    static func logPending() async {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests().filter { $0.identifier.hasPrefix(LeaveTime.reminderPrefix) }
        for request in pending {
            let at = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            log.notice("test: pending \(request.identifier, privacy: .public) at \(at?.formatted() ?? "now", privacy: .public): \(request.content.title, privacy: .public) / \(request.content.body, privacy: .public)")
        }
        log.notice("test: \(pending.count) leaving reminders pending")
    }

    static func clean() async {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let store = EKEventStore()
        let found = store.events(matching: store.predicateForEvents(withStart: .now.addingTimeInterval(-86_400), end: .now.addingTimeInterval(3 * 86_400), calendars: nil))
            .filter { $0.title?.hasPrefix(prefix) == true }
        for event in found { try? store.remove(event, span: .thisEvent, commit: false) }
        try? store.commit()
        log.notice("test: removed \(found.count) test events")
    }
}
#endif
#endif