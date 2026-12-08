import Foundation

/// The highlights shown once after an update ("What's New in Redde 1.7.1"). One entry per
/// version that has something worth showing; a version without an entry shows nothing.
nonisolated enum WhatsNew {
    struct Item: Identifiable, Equatable, Sendable {
        var symbol: String
        var title: String
        var detail: String
        /// Only on iPhone: an iPad has no such thing (its list is a sidebar).
        var phoneOnly = false
        /// Only on iPad.
        var padOnly = false
        /// A button under it that sets the thing up (`WhatsNewView`).
        var action: Action?
        var id: String { title }
    }

    /// What an item's button does.
    enum Action: Equatable, Sendable {
        /// Opens the Ahead of Your Day setup (`AheadOfYourDay`), offered once (asked 2026-10-30).
        case aheadOfYourDay
    }

    struct Release: Identifiable, Equatable, Sendable {
        var version: String
        var items: [Item]
        var id: String { version }
    }

    /// Newest first. Keep each to a handful of lines a person reads in ten seconds.
    static let releases: [Release] = [
        Release(version: "2.8", items: [
            Item(symbol: "square.grid.2x2", title: String(localized: "Four places", comment: "What's New 2.8: the drawer's Today, Lists, Goals and Work"),
                 detail: String(localized: "The drawer opens on Today, Lists, Goals and Work. Today is just your day: what's due, your events, your briefings and your ideas in one line. Work holds Planned, Board and Made.", comment: "What's New 2.8: the drawer's four places")),
            Item(symbol: "checklist", title: String(localized: "Due Today", comment: "What's New 2.8: Today's list of what's due, ticked off there"),
                 detail: String(localized: "Bills to pay, returns, renewals and anything about to expire, and every list's items due today, sit on Today. Tick one off right there. It takes the Redde plugin 1.62.", comment: "What's New 2.8: Due Today")),
            Item(symbol: "exclamationmark.bubble", title: String(localized: "Waiting on you", comment: "What's New 2.8: every approval and question an agent waits on, in one list"),
                 detail: String(localized: "Every approval and question your agents are waiting on, from any chat, bot or device, is in one list under Waiting in the drawer, with the chat and how long it has waited. An approval from any chat reaches your phone with buttons. It takes the Redde plugin 1.60.", comment: "What's New 2.8: waiting on you")),
            Item(symbol: "slider.horizontal.3", title: String(localized: "Edit a briefing", comment: "What's New 2.8: Edit Job… on a briefing"),
                 detail: String(localized: "Long-press a briefing on Today and choose Edit Job… to change when it runs and what it asks, or to pause or delete it.", comment: "What's New 2.8: Edit Job…")),
            Item(symbol: "repeat", title: String(localized: "Make it a routine", comment: "What's New 2.8: Make This a Routine… on your own message"),
                 detail: String(localized: "Long-press a message you sent and choose Make This a Routine… to have it asked again on the days and at the time you pick.", comment: "What's New 2.8: a routine from your own message")),
            Item(symbol: "paintpalette", title: String(localized: "Designs in the chat", comment: "What's New 2.8: HTML and SVG drawn in the chat; zips unpacked"),
                 detail: String(localized: "A page or a drawing your agent makes in HTML or SVG is drawn right in the chat. Flip one with a front and a back, save it to Photos or as a PDF, or print it. Zips you send are unpacked on the phone.", comment: "What's New 2.8: designs in the chat")),
            Item(symbol: "photo.on.rectangle", title: String(localized: "Your own chat background", comment: "What's New 2.8: a photo of your own behind every chat"),
                 detail: String(localized: "Put a photo of your own behind every chat: Settings → Appearance → Chat background. Your theme's color lies over it, so replies stay easy to read.", comment: "What's New 2.8: the chat background")),
            Item(symbol: "film.stack", title: String(localized: "Lists your way", comment: "What's New 2.8: new list layouts and the film long press"),
                 detail: String(localized: "Show a film list as Ticket Stubs or a Shelf of posters, and long-press a film for TMDb, Wikipedia or where to watch it. To-dos come By When, Next Up, Agent Can Help, Week or Notepad, with dated items under their day. Change Look on any list. It takes the Redde plugin 1.46.", comment: "What's New 2.8: lists your way")),
            Item(symbol: "signpost.right", title: String(localized: "Goals as a trail", comment: "What's New 2.8: a goal's page layouts, Trail first"),
                 detail: String(localized: "A goal's page shows its plan as a trail to its date, with what waits on you where you've got to. Or pick This Week, Who Does What, Check-in Log or List. It takes the Redde plugin 1.47.", comment: "What's New 2.8: goal layouts")),
            Item(symbol: "apps.iphone", title: String(localized: "Home Screen widgets", comment: "What's New 2.8: the new and reworked widgets"),
                 detail: String(localized: "Up Next counts down to leaving, Needs You answers a question on the widget, Lists ticks things off, and Your Day, Your Agents and Goals are new.", comment: "What's New 2.8: widgets")),
            Item(symbol: "bell.badge", title: String(localized: "Notifications that matter", comment: "What's New 2.8: a sound, a banner only or the summary, per kind of notification"),
                 detail: String(localized: "Choose how each kind of notification comes: with a sound, as a banner only, or in a summary at the times you pick. Settings → Notifications → How Notifications Come. It takes the Redde plugin 1.57.", comment: "What's New 2.8: notification levels")),
            Item(symbol: "envelope.badge.shield.half.filled", title: String(localized: "More follow-through", comment: "What's New 2.8: security notices, bounces, appointments, days out, bank days"),
                 detail: String(localized: "A new sign-in asks \"Was this you?\", mail that bounced comes back, a haircut or the dentist comes round again when it's due, a day out gets what helps you go and the photos after, and bills count in bank days. It takes the Redde plugin 1.56.", comment: "What's New 2.8: more follow-through")),
            Item(symbol: "person.crop.circle.badge.checkmark", title: String(localized: "Default bot, and more", comment: "What's New 2.8: Default bot, Settings search, the Code Blue icon"),
                 detail: String(localized: "Settings → General → Default bot opens Redde in that bot's chat, and Siri, the Action button and the car talk to it. Search finds any setting, and Code Blue is a new app icon.", comment: "What's New 2.8: default bot, search, Code Blue")),
        ]),
        Release(version: "2.7", items: [
            Item(symbol: "list.bullet.clipboard", title: String(localized: "Plan for it", comment: "What's New 2.7: Plan For It"),
                 detail: String(localized: "Tell your agent what you're about to do, like \"We're driving to Montreal Friday\", and it offers a plan: a few things it can do for it, now or at the right time. Tick what you want and tap Do These. What's for later comes back when it's time. It takes the Redde plugin 1.41.", comment: "What's New 2.7: Plan For It")),
            Item(symbol: "arrow.triangle.2.circlepath", title: String(localized: "Follow-Through", comment: "What's New 2.7: what mail says will happen, checked when it should have"),
                 detail: String(localized: "Something you promised in an email, a question still unanswered, a reply you owe, a late delivery, a return window closing, a trial about to charge: Redde keeps track and brings back only what didn't happen. A film on your watch list new on Jellyfin, and a new season of a show you finished, come too. Settings › Your Day › Follow-Through. It takes the Redde plugin 1.39.", comment: "What's New 2.7: follow-through")),
            Item(symbol: "airplane.departure", title: String(localized: "Bills, trips and meetings", comment: "What's New 2.7: more follow-through"),
                 detail: String(localized: "A bill comes back before it's due, and again if no payment shows up after. A passport, a policy or a warranty comes back in time to renew. A flight or a stay brings a packing list, check-in the day before and the receipts once you're home. An hour before a meeting, what's open with those people. And what you buy every so often, offered back when it's about due. From your mail and Paperless. It takes the Redde plugin 1.40.", comment: "What's New 2.7: bills, trips, meetings, usual buys")),
            Item(symbol: "calendar.badge.checkmark", title: String(localized: "Plans that happen", comment: "What's New 2.7: a plan on a list, reminded on the day and checked afterwards"),
                 detail: String(localized: "Tell your agent you'll watch a film with someone on Thanksgiving and it goes on your list with the date. Redde reminds you on the day, and the morning after checks it happened: a film your Jellyfin or Plex shows as played is ticked off, and one that isn't comes back to find another night. It takes the Redde plugin 1.38.", comment: "What's New 2.7: plans that happen")),
            Item(symbol: "pin", title: String(localized: "Things to keep in mind", comment: "What's New 2.7: facts always true for the person, checked by Heads-Ups and Morning Ideas"),
                 detail: String(localized: "Tell your agent what's always true for you, like the insurance you need across the border, or add it in Settings → Your Day. Heads-Ups and Morning Ideas check it against the days around each event, and tell you when something is missing or runs out. It takes the Redde plugin 1.36.", comment: "What's New 2.7: things to keep in mind")),
            Item(symbol: "moon.zzz", title: String(localized: "Quieter on its own", comment: "What's New 2.7: daily limit, ideas and watches that back off, goals that fade, When You've Gone Quiet"),
                 detail: String(localized: "Set At Most a Day in Quiet Hours. Ideas you leave alone come quietly, a watch that keeps finding nothing slows down, and a goal that goes quiet asks once before its check-ins pause. Choose Don't Suggest This on an idea, or turn on When You've Gone Quiet in Daily Jobs. It takes the Redde plugin 1.36.", comment: "What's New 2.7: quieter")),
            Item(symbol: "flag.checkered", title: String(localized: "Goals you tick off", comment: "What's New 2.7: a goal's steps are the person's or the agent's; the person's ticked off in Redde"),
                 detail: String(localized: "A goal's plan says which steps are yours and which your agent's. Tick yours off on the goal or from its Today tile, and the count moves at once; your agent starts on its own as soon as you agree the plan, and asks about yours at its check-ins. It takes the Redde plugin 1.35.", comment: "What's New 2.7: goals")),
            Item(symbol: "popcorn", title: String(localized: "Lists with a look", comment: "What's New 2.7: every list's emoji, colour and kind; films and series as posters"),
                 detail: String(localized: "Every list has an emoji and a color, from your agent or its title, and Change Look picks your own. Film and series lists show each poster beside its title. To-dos sort by when, and a long press sets a date. It takes the Redde plugin 1.42.", comment: "What's New 2.7: lists with a look")),
            Item(symbol: "at", title: String(localized: "Agents ask each other", comment: "What's New 2.7: every agent can ask every other by @mention"),
                 detail: String(localized: "Tag any agent with @: your Hermes bots, Claude Code and Codex on your bridge, and the bots on your other servers. Your agent can ask one too, and carries on with the answer. Settings → Replies & Writing → Agents Talking to Each Other. It takes the Redde plugin 1.32.", comment: "What's New 2.7: agents asking each other")),
            Item(symbol: "hand.raised", title: String(localized: "Ask Me First", comment: "Settings › Replies & Writing › Agents Talking to Each Other: a switch; an agent's @mention of another waits for your OK"),
                 detail: String(localized: "Before an agent asks another, or a Hermes bot hands its work to another, Redde asks you first: on a card in the chat, or out loud in voice mode.", comment: "What's New 2.7: Ask Me First")),
            Item(symbol: "sparkles", title: String(localized: "Skills from the hub", comment: "What's New 2.7: skills found and installed from Hermes's skills hub"),
                 detail: String(localized: "Find skills on Hermes's skills hub, see what one does and install it, checked by Hermes's scanner first: Settings → Agent → Skills, or Edit Bot for one bot.", comment: "What's New 2.7: the skills hub")),
            Item(symbol: "photo.on.rectangle", title: String(localized: "Pictures in agent chats", comment: "What's New 2.7: pictures and files in chats with Claude Code, Codex and other bridge agents"),
                 detail: String(localized: "What Claude Code or Codex sends or reads shows in the chat, and a file a reply names opens on your phone. It takes the Redde bridge 0.11.", comment: "What's New 2.7: pictures in agent chats")),
            Item(symbol: "square.and.arrow.down", title: String(localized: "Save pictures", comment: "What's New 2.7: Save to Photos and Share on pictures in the chat"),
                 detail: String(localized: "Hold a picture in a chat for Save to Photos and Share, or use the button beside Close in the full-screen viewer.", comment: "What's New 2.7: saving and sharing pictures")),
            Item(symbol: "sun.horizon", title: String(localized: "Briefings on Your Day", comment: "What's New 2.7: each briefing switched on or off in Settings › Your Day"),
                 detail: String(localized: "Switch each briefing on or off in Settings → Your Day; your choices, and the briefings you've read, are the same on every device. Heads-Ups can watch only the calendars you pick, and Coming Up can delete a job. It takes the Redde plugin 1.34.", comment: "What's New 2.7: briefings on Your Day")),
            Item(symbol: "ladybug", title: String(localized: "Report a Problem", comment: "Settings → About: a page with a diagnostics report for bug reports"),
                 detail: String(localized: "Report a Problem, at the bottom of Settings: a report of your setup, with nothing private in it, to paste into a bug report or open on GitHub.", comment: "What's New 2.7: Report a Problem")),
        ]),
        Release(version: "2.6", items: [
            Item(symbol: "terminal", title: String(localized: "Claude Code, Codex and more", comment: "What's New 2.6: other agents through the Redde bridge"),
                 detail: String(localized: "Chat or talk with Claude Code, Codex, Gemini CLI and other agents through the free Redde bridge on your computer: Settings → Set up connection… → Claude Code, Codex and others (ACP). Add agents from the official registry, see them all in one list, or try the Demo Agent with no computer at all.", comment: "What's New 2.6: other agents")),
            Item(symbol: "rectangle.stack", title: String(localized: "A new drawer", comment: "What's New 2.6: the chat list's new drawer"),
                 detail: String(localized: "Your chat list starts with what needs you: your next event, approvals, what's working and unread, and your bots. Today, Planned, Board and Made are pages of their own, and Today has a Calendar tile.", comment: "What's New 2.6: the drawer")),
            Item(symbol: "map", title: String(localized: "Maps for your agent", comment: "What's New 2.6: Maps as a phone tool"),
                 detail: String(localized: "Your agent finds places near you, says how long the way takes with traffic now, and opens Apple Maps ready to go. Turn it on in Settings → Phone Tools → Maps. It takes the Redde plugin 1.30.", comment: "What's New 2.6: Maps")),
            Item(symbol: "tray.2", title: String(localized: "Inbox piles", comment: "What's New 2.6: the inbox's seven piles and piles of your own"),
                 detail: String(localized: "Your inbox in seven piles, with Receipts, Notifications and Promotions, and up to eight of your own in Settings → Email → Piles. It takes the Redde plugin 1.31.", comment: "What's New 2.6: inbox piles")),
            Item(symbol: "text.bubble", title: String(localized: "Quotes and suggested replies", comment: "What's New 2.6: quoting a message, better suggested replies"),
                 detail: String(localized: "Quote any message in your next one. When a reply lists choices, they become chips at once, and other suggestions fit what the reply asks.", comment: "What's New 2.6: quotes and suggestions")),
            Item(symbol: "tag", title: String(localized: "Better price cards", comment: "What's New 2.6: the purchase card's deal meter"),
                 detail: String(localized: "A deal meter shows how a price compares with the usual one, every store sits in one row, and Watch price follows it for you.", comment: "What's New 2.6: price cards")),
            Item(symbol: "gamecontroller", title: String(localized: "Arcade", comment: "Name of a color theme in Settings → Appearance: neon colours on dark navy, like an arcade"),
                 detail: String(localized: "A new theme: neon on navy by night, lavender by day. Settings → Appearance.", comment: "What's New 2.6: the Arcade theme")),
            Item(symbol: "car", title: String(localized: "CarPlay"),
                 detail: String(localized: "Switch servers from the Ask tab. With more bots than fit on the Bots tab, an All Bots card lists them all.", comment: "What's New 2.6: CarPlay")),
        ]),
        Release(version: "2.5", items: [
            Item(symbol: "square.stack.3d.up", title: String(localized: "Workstreams", comment: "What's New 2.5: a bot hands a job to a chat of its own that works in the background"),
                 detail: String(localized: "Ask any bot to work on something in the background: it hands the job to a chat of its own and tells you when it's done or needs you. Its chat shows what's running, to open, answer or stop. On both connections, with the Redde plugin 1.23 on your Hermes.", comment: "What's New 2.5: workstreams")),
            Item(symbol: "slider.horizontal.3", title: String(localized: "Models & Providers", comment: "What's New 2.5: the Models & Providers settings page"),
                 detail: String(localized: "Set your Hermes's main model, its fallbacks and helper models, add provider keys and your own endpoints, from Settings → Model → Models & Providers, and for each bot in Edit Bot. It takes the Redde plugin 1.26 on your Hermes.", comment: "What's New 2.5: Models & Providers")),
            Item(symbol: "phone.connection", title: String(localized: "Local calls", comment: "What's New 2.5: a live call with on-device listening and the reading voice"),
                 detail: String(localized: "Pick Local call in Settings → Voice → Voice mode: a call with no key and no bill. Your words are heard on the device and answers are read in your reading voice: Kokoro or any OpenAI-style speech server, ElevenLabs or the built-in voice. Put any call away as a bar over the chat.", comment: "What's New 2.5: local calls and the call bar")),
            Item(symbol: "heart.text.square", title: String(localized: "Phone tools for bots", comment: "What's New 2.5: bots get phone tools of their own"),
                 detail: String(localized: "Give a bot phone tools of its own in Edit Bot → Phone Tools, so a health bot can read your Health data. Every bot starts with your calendar and reminders. And more from Apple Watch: ECG, wrist temperature, walking steadiness, workout heart rate and routes. It takes the Redde plugin 1.25.", comment: "What's New 2.5: phone tools for bots")),
            Item(symbol: "cloud.sun", title: String(localized: "Briefings your way", comment: "What's New 2.5: weather card in briefings, Change Time, Today tile colors"),
                 detail: String(localized: "A weather briefing shows the weather card. Change Time… on a briefing, or on anything in Planned, moves when it runs. Hold a Today tile to give it a color, or pick one for all of them in Settings → Appearance → Today Tiles.", comment: "What's New 2.5: briefings")),
            Item(symbol: "timer", title: String(localized: "Reminders and timers", comment: "What's New 2.5: the reminder card"),
                 detail: String(localized: "A reminder's card says it's set. From its menu, restart a timer, change its length or the time, or cancel it. Reminders go into Apple Reminders first.", comment: "What's New 2.5: the reminder card")),
            Item(symbol: "person.crop.circle", title: String(localized: "Bot photos", comment: "What's New 2.5: a photo as a bot's face"),
                 detail: String(localized: "Give a bot a photo for a face: Choose Photo in Change Face. It shows in Hermes Desktop too. On the Dashboard connection.", comment: "What's New 2.5: bot photos")),
            Item(symbol: "arrow.triangle.2.circlepath", title: String(localized: "In step on every device", comment: "What's New 2.5: an open chat keeps up with other devices"),
                 detail: String(localized: "An open chat shows replies written on your other devices, and is read again when you come back to Redde. What your agent says while it works folds into its steps.", comment: "What's New 2.5: other devices, working notes")),
            Item(symbol: "battery.100percent", title: String(localized: "Easier on the battery", comment: "What's New 2.5: battery life work"),
                 detail: String(localized: "Redde asks your Hermes for news less often while nothing is happening, and less again in Low Power Mode. Your photos are looked through on the charger, wake phrases settle down in a noisy room, and a call that goes on when locked lets the screen lock.", comment: "What's New 2.5: battery life")),
        ]),
        Release(version: "2.4", items: [
            Item(symbol: "flag.checkered", title: String(localized: "Goals"),
                 detail: String(localized: "Tell your agent something you want to get done, in any chat or with New Goal (hold the New Conversation button). It makes a plan of steps on your Kanban board for you to approve, checks in on a schedule, and the goal's card at the top of your chats shows how far along you are. It takes the Redde plugin 1.16 on your Hermes.")),
            Item(symbol: "tray.full", title: String(localized: "Your Inbox", comment: "What's New 2.4: the email inbox"),
                 detail: String(localized: "Connect Gmail or any mailbox that takes an app password in Settings → Agent → Email. Your agent sorts what comes in into Important, Reply, FYI and News, follows the rules you set, and sends nothing until you approve the exact email. It takes the Dashboard connection and the Redde plugin 1.19 on your Hermes.", comment: "What's New 2.4: the email inbox")),
            Item(symbol: "square.grid.3x1.below.line.grid.1x2", title: String(localized: "Today, above your chats", comment: "What's New 2.4: the Today strip of tiles at the top of the chat list"),
                 detail: String(localized: "Your inbox, your to-do lists, the briefings you haven't read and your goals, as small tiles in one row at the top of your chats. Ask any bot to make a list or add to it, and tap a list's tile to tick things off. Fold it away, or choose what it shows in Settings → Appearance → Top of the Chat List. Lists take the Dashboard connection and the Redde plugin 1.20 on your Hermes.", comment: "What's New 2.4: the Today strip")),
            Item(symbol: "brain.head.profile", title: String(localized: "Memory you can see", comment: "What's New 2.4: the agent's memory, shown and editable"),
                 detail: String(localized: "Say “remember that…”, or hold a message and choose Remember This. Settings → Agent → What Your Agent Remembers shows what it keeps about you and in its own notes, to change or delete, and brings in what ChatGPT or Claude remembered, from their exports. On the Dashboard connection.", comment: "What's New 2.4: memory")),
            Item(symbol: "clock.arrow.circlepath", title: String(localized: "Coming Up"),
                 detail: String(localized: "The first tab of Agent Activity: everything your agents plan to do on their own in the next day, heads-ups, leave times, routines, watches and follow-ups. Skip one once, or pause it.")),
            Item(symbol: "eye", title: String(localized: "Watches in one tap"),
                 detail: String(localized: "Urgent emails, school messages, a package or a price drop, from Ahead of Your Day or New Watch. The email ones need an email connection on your Hermes, and Redde tells you if it has none.")),
            Item(symbol: "house", title: String(localized: "Apple Home and Health", comment: "What's New 2.4: two new phone tools"),
                 detail: String(localized: "Two new phone tools in Settings → Agent → Phone tools: your agent can see and control your Apple Home accessories and scenes, and read the kinds of Health data you choose, as totals and averages. Locks, garage doors and the alarm always ask you first. Both are off until you turn them on.", comment: "What's New 2.4: Apple Home and Health phone tools")),
            Item(symbol: "info.circle", title: String(localized: "Session Details and Usage", comment: "What's New 2.4: the session details sheet and the usage page"),
                 detail: String(localized: "In any chat's menu, or tap the context ring: the model, how full the context is, tokens, cost and every tool it used. Settings → Usage adds it up by day, by bot and by model.", comment: "What's New 2.4: session details and usage")),
            Item(symbol: "cpu", title: String(localized: "A model per chat"),
                 detail: String(localized: "A model you pick changes that chat only. Search every model on OpenRouter, pin the ones you use to the top, and see what each one costs. Hold a model to make it the bot's default.",
                                comment: "What's New 2.4: model picks are each conversation's own (GitHub issue 58); search, pins, prices, Make Default by long press")),
            Item(symbol: "person.2.wave.2", title: String(localized: "Bots working together", comment: "What's New 2.4: hand-offs between bots, laid-out reports, role face parts"),
                 detail: String(localized: "When one bot asks another, the reply shows that bot at work, its current step and its answer, and cards made for another bot show how they're going. Reports come laid out, with a headline, callouts and numbered points. And new face parts for the job a bot does, in Edit Bot: a magnifier, a prompt, a hard hat and more.",
                                comment: "What's New 2.4: hand-offs between bots, laid-out reports, role face parts")),
            Item(symbol: "textformat", title: String(localized: "Paper White, and your font"),
                 detail: String(localized: "A new Paper White theme, Paper redone as real paper, and a font of your choice for every chat in Settings → Appearance → Font.")),
        ]),
        Release(version: "2.3", items: [
            Item(symbol: "sunrise", title: String(localized: "Ahead of your day"),
                 detail: String(localized: "Morning Ideas to swipe, a Week Ahead, an Evening Wrap-up, and heads-ups before events with what to bring. Turn them on in Settings → Your Day. They take the Redde plugin 1.10 on your Hermes."),
                 action: .aheadOfYourDay),
            Item(symbol: "car", title: String(localized: "Leave-By Alerts"),
                 detail: String(localized: "Redde looks at your calendar and Apple Maps on this device and tells you when to leave, a few minutes early. Only events with a street address. Settings → Your Day → Location.")),
            Item(symbol: "calendar.day.timeline.left", title: String(localized: "Your day as a timeline"),
                 detail: String(localized: "Ask what's on your calendar: your events to scale, free time marked, a line for now. Tap an empty spot to add one. Pick the calendars your agent looks at in Settings → Agent → Calendars.")),
            Item(symbol: "rectangle.on.rectangle", title: String(localized: "New answer cards"),
                 detail: String(localized: "The weather by the hour with rain called out, places on a map with hours and walks, an email to check before it goes, a checklist to tick, and new cards for things to buy, your home's devices, reminders and timers, comparisons, game scores, recipes, packages, flights, films and shows, conversions and stock prices.")),
            Item(symbol: "hand.raised", title: String(localized: "Approvals in plain words"),
                 detail: String(localized: "Before your agent runs something, the card says what will happen: what it deletes, in red, and what it changes.")),
            Item(symbol: "location", title: String(localized: "Current Location"),
                 detail: String(localized: "Turn it on in Settings → Your Day → Location and your agent hears roughly where you are, only when you ask about places, directions or the weather.")),
            Item(symbol: "mappin.and.ellipse", title: String(localized: "Places and Health"),
                 detail: String(localized: "Arriving at Home or Work can tell the agent you pick, and, if you allow it, last night's sleep and today's steps shape your morning ideas. Settings → Your Day."),
                 phoneOnly: true),
            Item(symbol: "globe", title: String(localized: "Your language"),
                 detail: String(localized: "Redde in 17 languages, and voice mode listens and answers in the one you pick.")),
            Item(symbol: "laptopcomputer", title: String(localized: "Redde for Mac"),
                 detail: String(localized: "A native Mac app in the same purchase, with your conversations beside the chat, menus and shortcuts."),
                 phoneOnly: true),
        ]),
        Release(version: "2.2", items: [
            Item(symbol: "waveform.and.mic", title: String(localized: "Live voice"),
                 detail: String(localized: "Pick GPT-Live, Gemini Live, Grok Voice or ElevenLabs in Settings → Voice → Voice mode and add your key for it: voice mode becomes a call you can interrupt, and the voice hands real work to your agent. Each bot can have its own (Edit Bot → Voice). The service bills your key by the minute.")),
            Item(symbol: "phone.arrow.down.left.fill", title: String(localized: "Your agents can call you"),
                 detail: String(localized: "Turn on Calls from Agents in Settings → Notifications and pick who may: when something shouldn't wait, an agent rings your iPhone like a phone call. Answer and it says why, in its own voice, and you talk. It takes the Redde plugin 1.8.0 on your Hermes.")),
            Item(symbol: "person.3.fill", title: String(localized: "Group chats as calls"),
                 detail: String(localized: "Turn on Group Chats as Calls in Settings → Voice → Voice mode: voice mode in a group chat becomes a live call, and each bot answers in its own live voice.")),
            Item(symbol: "speaker.wave.2.fill", title: String(localized: "ElevenLabs reads replies"),
                 detail: String(localized: "Pick ElevenLabs in Settings → Voice → Reading voice, on your own key, and each bot reads in an ElevenLabs voice of its own. A bot can have a reading voice of its own too, in Edit Bot → Voice.")),
            Item(symbol: "ear", title: String(localized: "Wake phrases"),
                 detail: String(localized: "With Redde open, say “Hey” and an agent's name to talk to it, or “Hey Home, turn the lights off” to ask at once. Turn it on, and change the phrases, in Settings → Voice → Wake Phrase. It listens on the device.")),
            Item(symbol: "puzzlepiece.extension", title: String(localized: "Plugins"),
                 detail: String(localized: "Settings → Plugins finds Hermes plugins in Nous Research's catalog and installs them on your server, for your agent or, in Edit Bot, for one bot. See what each sends, costs and adds first. It takes the Hermes Dashboard login.")),
            Item(symbol: "paintpalette", title: String(localized: "A wallpaper"),
                 detail: String(localized: "Pick the color behind your chats beside the accent and your bubbles, in Settings → Appearance. The text on it, and light or dark, follow it, so replies stay readable.")),
            Item(symbol: "rectangle.split.3x1", title: String(localized: "Kanban for bots"),
                 detail: String(localized: "Edit Bot → Tools offers Kanban, so a bot can make cards, in its own chat and in group chats.")),
            Item(symbol: "applewatch", title: String(localized: "Bots' voices on the watch"),
                 detail: String(localized: "On Apple Watch each bot reads its replies in its own voice, as on the iPhone."),
                 phoneOnly: true),
        ]),
        Release(version: "2.1.1", items: [
            Item(symbol: "cloud.sun", title: String(localized: "Weather and time, looked up"),
                 detail: String(localized: "Weather cards fill themselves in, now and by the hour and day, and your agent knows your local time when you ask. It takes the Redde plugin 1.7.1 on your Hermes: Settings → Redde Plugin offers the update.")),
            Item(symbol: "photo.on.rectangle", title: String(localized: "Pictures on every device"),
                 detail: String(localized: "Pictures sent from Hermes Desktop, or from Redde on another device, show in your chats. On the Hermes API, with the Dashboard login saved, the pictures you send are kept on your server too, so they show elsewhere.")),
            Item(symbol: "car", title: String(localized: "CarPlay, quicker"),
                 detail: String(localized: "Pick a bot and the voice screen comes up at once, in its face, while its chat opens. A speaking bot's face is bigger, with sound bars, and moves with what you hear."),
                 phoneOnly: true),
            Item(symbol: "slider.horizontal.3", title: String(localized: "Also", comment: "What's New: a heading over smaller additions"),
                 detail: String(localized: "Each bot can read at a speed of its own (Edit Bot → Voice → Speed). Servers behind Pangolin connect with a Link's access token. Settings → Appearance can take bots or projects out of the chat list. And a new face shape: the house.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "Opening Redde no longer stops music playing in another app. In the car, the first question of a drive no longer says no API key is stored. The main agent stays in the bots list when it's the only one.")),
        ]),
        Release(version: "2.1", items: [
            Item(symbol: "rectangle.stack", title: String(localized: "Every server in one list"),
                 detail: String(localized: "All Servers, in the server menu at the top of the conversation list, shows every saved server's chats in one list, each tagged with its server. All Profiles does the same for your Hermes profiles.")),
            Item(symbol: "map", title: String(localized: "Cards in replies"),
                 detail: String(localized: "Your agent can show a map with pins or a route, a list of places and the weather under its reply. Tap a map for directions. It takes the Redde plugin on your Hermes.")),
            Item(symbol: "link", title: String(localized: "Link previews"),
                 detail: String(localized: "Settings → Appearance → Link previews puts a linked page's title and picture under the message. Off until you turn it on: to make the card, Redde opens the page itself.")),
            Item(symbol: "square.grid.2x2", title: String(localized: "Bots, further"),
                 detail: String(localized: "Bots sit as faces in a grid, with their pictures from Hermes Desktop. Edit Bot switches each bot's skills and the main agent's tools, Topology maps your bots and their group chats, and there are two new colors.")),
            Item(symbol: "car", title: String(localized: "CarPlay"),
                 detail: String(localized: "The Bots tab shows a card for each bot, its face in its mood. The voice screen shows the bot you're talking to, and the car opens on the tab you left. With Stop and Skip in the car on (Settings → Voice), say “stop” or “skip” while a reply plays."),
                 phoneOnly: true),
            Item(symbol: "iphone.gen3", title: String(localized: "iPhone Duo"),
                 detail: String(localized: "Open or close it mid-chat and carry on where you were. Half open, the voice screen and the chat keep off the fold."),
                 phoneOnly: true),
            Item(symbol: "checkmark.seal", title: String(localized: "Faster, and fixes"),
                 detail: String(localized: "Long conversations open at once, typing is smoother, and Settings opens as pages. Voice mode's stop cue is heard again, and replies stay on the loudspeaker.")),
        ]),
        Release(version: "2.0", items: [
            Item(symbol: "face.smiling", title: String(localized: "Bots"),
                 detail: String(localized: "Each profile on your Hermes is a bot, with a face, a voice and a chat of its own, under Bots in the conversation list. New Bot starts from a template (Researcher, Writer, Coder, Home, Planner) or from nothing, and its job, personality, model, face and tools are yours to change. Type @ in a bot's chat to hand something to another.")),
            Item(symbol: "bubble.left.and.bubble.right", title: String(localized: "Group chats"),
                 detail: String(localized: "New Group Chat puts two to six bots in a room, where they answer in turn, or only the one you tag. Their replies show as they are written, files go with your messages, and Hermes Desktop's rooms are there to read.")),
            Item(symbol: "waveform", title: String(localized: "Talk to the whole crew"),
                 detail: String(localized: "Talk in a group chat opens the voice screen on the room. The bots answer one after another, each in a voice of its own, its face up while it speaks.")),
            Item(symbol: "clock", title: String(localized: "Schedules, and quiet"),
                 detail: String(localized: "Schedules… gives a bot something to do at a time, such as every weekday at 7, and its answer comes into its chat with a notification, while your phone is off. Mute… quiets a bot's chat or a group chat for an hour, until morning, or until you turn it back on.")),
            Item(symbol: "car", title: String(localized: "Bots wherever you ask"),
                 detail: String(localized: "Say “Ask Home in Redde” to Siri, pick a bot in the car's Bots tab or on the Apple Watch, or give one a spoken word in Settings → Voice → Spoken prefixes: “Home, turn off the porch light.”")),
            Item(symbol: "face.smiling.inverse", title: String(localized: "Redde has a face"),
                 detail: String(localized: "The new app icon, and the voice orb: Redde's face blinks, looks at you while you talk and speaks with the reply. If you picked another icon or orb, you keep it.")),
            Item(symbol: "eyeglasses", title: String(localized: "Incognito, and iCloud"),
                 detail: String(localized: "New Incognito Chat, in a chat's ••• menu, is kept nowhere and deleted from your server when you leave it. Settings → iCloud → Sync with iCloud brings your servers, their keys and your settings to your other devices.")),
            Item(symbol: "ellipsis.bubble", title: String(localized: "At a glance"),
                 detail: String(localized: "The conversation list shows what your agent is doing: a spinner while it works, Needs you while it waits on you, and a dot for a reply you haven't seen. On the Hermes API, a reply now carries on on your server when you leave it.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "A reply read by Kokoro or your Hermes no longer goes on in two voices. A noise heard as one letter isn't sent. A card's question, a share or a Siri draft can start a new conversation.")),
        ]),
        Release(version: "1.9", items: [
            Item(symbol: "text.magnifyingglass", title: String(localized: "Search inside messages"),
                 detail: String(localized: "Search in the conversation list now looks inside your messages too. Matches are listed under In messages with the words around them, and opening one goes to the word. It uses the Hermes Dashboard address.")),
            Item(symbol: "apple.terminal", title: String(localized: "A terminal"),
                 detail: String(localized: "Settings → Terminal, or More in a chat, opens a shell on your server over SSH, in the chat's folder when there is one. Redde makes a key on this device and shows the line to add to the server.")),
            Item(symbol: "folder.badge.plus", title: String(localized: "Projects"),
                 detail: String(localized: "New Project in the conversation list makes a Hermes project over a folder in ~/\u{2060}Projects on your server. A conversation started in it works in that folder, and its header names the project. On the Hermes Dashboard.")),
            Item(symbol: "speaker.wave.2", title: String(localized: "Your Hermes's voice"),
                 detail: String(localized: "Settings → Voice → Hermes reads replies out with the voice your Hermes is set up with, such as ElevenLabs or one on your server, so no voice key goes on the phone. Say a test sentence shows which voice speaks. It uses the Hermes Dashboard login.")),
            Item(symbol: "clock.arrow.circlepath", title: String(localized: "Scheduled runs, out of the way"),
                 detail: String(localized: "Each run of a scheduled job is a conversation of its own. They now wait at the end of the list, folded until you open them, and stay out of the car's Chats.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "Opening another conversation no longer stops your agent: the reply is there when you come back. The Talk button in a chat keeps that chat, with New conversation in voice mode on too. SOUL.md and the memory files open where your Hermes keeps them, in Docker as well.")),
        ]),
        Release(version: "1.8", items: [
            Item(symbol: "iphone", title: String(localized: "Phone tools"),
                 detail: String(localized: "Settings → Phone tools lets your agent use what is on this device: the calendar, reminders, contacts, photos, a folder of files, alarms and timers, and a widget it writes on. It can start a call, which iOS asks you about, or write a text for you to send. You switch on each area yourself, and adding, changing or deleting always asks you first. It takes Redde's plugin on your Hermes, which that screen installs.")),
            Item(symbol: "camera.viewfinder", title: String(localized: "Show it"),
                 detail: String(localized: "In voice mode, tap the camera beside Hands-free and it takes the orb's place. Each question you ask goes with a picture of what it sees, so “what is this?” has an answer.")),
            Item(symbol: "hand.thumbsup", title: String(localized: "Approve out loud, or with a nod"),
                 detail: String(localized: "Turn on Settings → Voice → Answer requests by voice, and Redde reads out a command that waits for your approval and listens for “approve” or “deny”, in voice mode and in the car. With AirPods, Nod or shake to answer lets your head say it.")),
            Item(symbol: "note.text", title: String(localized: "Take a note"),
                 detail: String(localized: "For something you want kept, not answered. Say “Hey Siri, take a note in Redde”, add the Note to Redde control, or tap Take a Note in the car. Your agent files it in a chat called Notes. If your server can't be reached, the note waits and goes later.")),
            Item(symbol: "car", title: String(localized: "More in the car"),
                 detail: String(localized: "Stop and Pause on the voice screen: Pause holds the microphone or the reply until you tap Resume. Short answers in the car asks your agent for two or three sentences; switch it in Settings → Voice or on the car's Ask tab. And Settings → Appearance → CarPlay voice screen has four looks."),
                 phoneOnly: true),
            Item(symbol: "waveform", title: String(localized: "A sound while it thinks"),
                 detail: String(localized: "Settings → Voice → Thinking sound plays a quiet pulse while your agent works and nothing is being said, so silence isn't taken for a failure. And when the agent keeps a task list, the Live Activity shows how far it has got.")),
            Item(symbol: "photo.on.rectangle", title: String(localized: "Pictures, together"),
                 detail: String(localized: "Several pictures in a message stand together. Tap one to see it full screen, swipe to the next, and pinch or double-tap to zoom.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "Tapping a notification no longer closes Redde. Thinking can be folded away while a reply is still coming. “Jump to latest” goes away once you have scrolled back to the end of a conversation, and new text is followed from there again.")),
        ]),
        Release(version: "1.7.1", items: [
            Item(symbol: "mic", title: String(localized: "Voice on iPhone 11 and iPhone SE"),
                 detail: String(localized: "On an iPhone 11 or an iPhone SE (2nd generation), voice mode and the mic in the message field said your language wasn't available. Apple's newer speech recognition isn't on those iPhones, so Redde now listens with the one behind keyboard dictation. It stays on the iPhone, as before.")),
            Item(symbol: "car", title: String(localized: "CarPlay, in color"),
                 detail: String(localized: "The Ask tab's cards are wider and a color each: blue to Ask, gold to Talk, green for a New Chat. Settings → Appearance → CarPlay cards has five more looks. On the voice card, columns of lights jump with each syllable while Redde speaks, and a light sweeps to and fro while it thinks.")),
            Item(symbol: "play.circle", title: String(localized: "Audio that plays"),
                 detail: String(localized: "When your agent sends a sound file, such as a reply spoken by its speech tool, the conversation shows a player where the file's path used to be. Files your agent sent also come back when you open a chat again. Like pictures, this uses the Dashboard login in Settings → Connection details.")),
        ]),
        Release(version: "1.7", items: [
            Item(symbol: "bell.badge", title: String(localized: "Notified when Redde is closed"),
                 detail: String(localized: "Pair your Hermes in Settings → Voice → Notify when Redde is closed, and it tells this iPhone when a reply is ready or the agent waits for you. Approve, deny or answer from the notification. It takes a small plugin on your Hermes, which Redde installs for you over the Dashboard.")),
            Item(symbol: "waveform.badge.mic", title: String(localized: "Voice, your way"),
                 detail: String(localized: "Start speaking while Redde is answering and it stops to listen: on with headphones, and Settings → Voice → Talk over replies adds the speaker. Add stop phrases of your own there, and say “Hey Siri, ask Work in Redde” to talk to a Hermes profile.")),
            Item(symbol: "gearshape.2", title: String(localized: "Your server, from the phone"),
                 detail: String(localized: "Settings → Gateway shows what your Hermes is running, switches its MCP servers, reads its logs and restarts or updates it. Settings → Files opens its folders: look at a file, edit a text one, upload, delete. Both use the Dashboard login.")),
            Item(symbol: "checklist", title: String(localized: "The agent's plan, and two widgets"),
                 detail: String(localized: "When Hermes keeps a task list for a longer job, the reply shows it as a checklist. On the Home Screen or the Lock Screen, Needs you shows a command or a question that waits for you, and Context how full the model's context is.")),
            Item(symbol: "bolt", title: String(localized: "One conversation, its own way"),
                 detail: String(localized: "In the model menu on the Dashboard: Fast mode for models that have one, and Run commands without asking for a conversation you trust. Touch and hold a conversation in the list to move it to a project.")),
            Item(symbol: "car", title: String(localized: "In the car and on the wrist"),
                 detail: String(localized: "CarPlay has a new look: big buttons to Ask, Talk or start a New Chat, your chats on a tab of their own, and a voice card with a moving waveform, Mute and End. Apple Watch gets a list of your chats to carry one on, and Ask Redde as a complication for your watch face.")),
            Item(symbol: "square.and.pencil", title: String(localized: "Writing and reading"),
                 detail: String(localized: "Each conversation keeps its own draft. Dictate into the message field, paste a picture, attach a video, and open a long message on a page of its own. A text size for conversations in Settings → Appearance, and a ring in the header for how full the context is.")),
            Item(symbol: "person.badge.key", title: String(localized: "Sign in with a browser"),
                 detail: String(localized: "A Dashboard that signs you in with Google or another provider works now, and a server behind a reverse proxy can be sent the header it asks for. Both in Settings → Connection details.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "On Hermes 0.21.3 and later, approvals and the agent's questions reach you again over the Dashboard, a file attached there reaches the agent, and a message sent the moment a reply ends no longer comes back empty.")),
        ]),
        Release(version: "1.6", items: [
            Item(symbol: "applewatch", title: String(localized: "On your wrist"),
                 detail: String(localized: "Redde for Apple Watch: raise your wrist, tap Ask and say it. The answer is shown and read aloud. It asks through the Hermes API or your OpenAI-compatible endpoint: on the Dashboard, save the API address and key too, in Settings → Connection details.")),
            Item(symbol: "qrcode.viewfinder", title: String(localized: "Set up by code"),
                 detail: String(localized: "Scan a setup code and a server fills itself in. Settings → Connection → Set up another device shows the code for your iPad or a second phone.")),
            Item(symbol: "lock.iphone", title: String(localized: "A reply keeps going"),
                 detail: String(localized: "Lock the phone or switch apps, and the reply you asked for carries on to the end.")),
            Item(symbol: "sparkles", title: String(localized: "A place to start"),
                 detail: String(localized: "A new conversation opens with what's next on your calendar and the conversation you just left, one tap each.")),
            Item(symbol: "quote.bubble", title: String(localized: "Ask about part of a reply"),
                 detail: String(localized: "Choose Select text on a reply, select a sentence and tap Ask about this. It lands in your message as a quote.")),
            Item(symbol: "bolt", title: String(localized: "Long conversations, lighter"),
                 detail: String(localized: "A long thread takes a fraction of the memory it did and stays smooth while a reply streams.")),
        ]),
        Release(version: "1.5", items: [
            Item(symbol: "text.insert", title: String(localized: "Spoken prefixes"),
                 detail: String(localized: "Start a spoken message with a word of your choice and Redde swaps it for a text prefix, switches the conversation to a model you pick, or both. Off until you add one, in Settings → Voice. Typed messages are never changed.")),
            Item(symbol: "gauge.with.dots.needle.33percent", title: String(localized: "Reasoning effort, everywhere"),
                 detail: String(localized: "The level in Settings → Model now reaches whatever model you talk to, and the conversation you have open, not only new ones. Type /reasoning in a Hermes Dashboard chat to change just that one.")),
            Item(symbol: "brain", title: String(localized: "None", comment: "What's New: a new reasoning effort level, None, that skips thinking"),
                 detail: String(localized: "A new level that asks the model to skip thinking and answer straight away. Some models and servers decide that for themselves.")),
            Item(symbol: "airpods", title: String(localized: "Replies stay in your AirPods"),
                 detail: String(localized: "A question asked through AirPods sometimes got its answer from the phone's speaker. Not any more.")),
        ]),
        Release(version: "1.4", items: [
            Item(symbol: "server.rack", title: String(localized: "More than one server"),
                 detail: String(localized: "Save Home, Office or any other Hermes server and switch from Settings or the row above your conversations. Chats, cron jobs and Kanban follow the server you pick, and your setup is already the first one.")),
            Item(symbol: "globe", title: String(localized: "Your language"),
                 detail: String(localized: "Pick a Reply language and the language Redde listens for in Settings → Voice. Each reply is read by a voice for the language it's written in.")),
            Item(symbol: "hand.draw", title: String(localized: "Swipe to your conversations"),
                 detail: String(localized: "Swipe right on a chat and your conversation list slides in from the left. Tap the chat or drag it back to close."),
                 phoneOnly: true),
            Item(symbol: "rectangle.split.3x1", title: String(localized: "Room for your board"),
                 detail: String(localized: "Pick Kanban or Cron in the sidebar and it fills the screen beside it. Redde reopens where you left off."),
                 padOnly: true),
            Item(symbol: "arrow.up.forward.app", title: String(localized: "Choose where Redde opens"),
                 detail: String(localized: "Your last conversation, the conversation list or voice mode, in Settings → Voice. Voice mode can also start a new conversation every time.")),
            Item(symbol: "camera", title: String(localized: "Take a photo"),
                 detail: String(localized: "Tap + beside the message field and choose Camera to snap a picture and send it with your message.")),
            Item(symbol: "gauge.with.dots.needle.100percent", title: String(localized: "More thinking"),
                 detail: String(localized: "Reasoning effort now goes past High to X-High and Max, for frontier models like Claude and GPT. Find it in Settings → Model.")),
            Item(symbol: "speaker.wave.2", title: String(localized: "Louder replies"),
                 detail: String(localized: "Spoken replies play at full volume on the speaker, follow the volume buttons, and move to the earpiece when you raise the phone to your ear.")),
            Item(symbol: "hourglass", title: String(localized: "Long answers, better"),
                 detail: String(localized: "The live thinking keeps scrolling, each reply shows how long it took, and replies from your own model can take as long as they need.")),
            Item(symbol: "heart", title: String(localized: "Feed the goose"),
                 detail: String(localized: "Settings → About → Support Redde: leave a tip, a coffee, a snack or a dinner. It unlocks nothing; it keeps Redde going.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "Chats opened over the Hermes API load again, Redde says so when a profile is gone from a server, and Kokoro keeps talking when you switch to headphones.")),
        ]),
        Release(version: "1.3", items: [
            Item(symbol: "person.2", title: String(localized: "Hermes profiles"),
                 detail: String(localized: "Pick which profile Redde talks to, right under Name in Settings. Chats, projects, skills, tools, cron jobs and memory all follow it.")),
            Item(symbol: "key", title: String(localized: "A key for each profile"),
                 detail: String(localized: "On the Hermes API, each profile can have its own key, entered on the same screen. If something's wrong, Redde says how to fix it.")),
            Item(symbol: "network", title: String(localized: "Clearer connections"),
                 detail: String(localized: "Hermes Dashboard, Hermes API and OpenAI-compatible, now under Settings → Connection, with the Dashboard first.")),
            Item(symbol: "checkmark.seal", title: String(localized: "Fixes", comment: "What's New: a heading over bug fixes"),
                 detail: String(localized: "The Kanban column bar always shows, iPad's Chats, Cron and Kanban have room to breathe, and Settings explains locked memory files.")),
        ]),
    ]

    /// The app's version, e.g. "1.4".
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// What to show after an update from `lastSeen` to `current`: the current version's entry,
    /// once. Nothing on a fresh install (`isNewInstall`) or when the version has no entry.
    static func pending(lastSeen: String?, current: String, isNewInstall: Bool) -> Release? {
        guard !isNewInstall else { return nil }
        if let lastSeen, compare(lastSeen, current) != .orderedAscending { return nil }
        // The entries not seen yet, up to this version, newest first: a point release without
        // its own entry (1.4.2) still shows 1.4's to someone coming from 1.3, and nothing to
        // someone on 1.4.
        let unseen = releases.filter { release in
            compare(release.version, current) != .orderedDescending
                && lastSeen.map { compare(release.version, $0) == .orderedDescending } ?? true
        }
        guard let newest = unseen.first else { return nil }
        // A point release with an entry of its own (1.7.1) comes days after its version, and
        // most people reach it straight from the one before (1.6): they are shown what 1.7
        // brought as well, first, and someone on 1.7 only what is new since.
        let family = unseen.filter { sameMinor($0.version, newest.version) }
        return Release(version: newest.version, items: family.reversed().flatMap(\.items))
    }

    /// A version's highlights in full, as someone coming from the version before is shown them:
    /// what Settings → About opens.
    static func highlights(of version: String) -> Release? {
        pending(lastSeen: nil, current: version, isNewInstall: false)
    }

    /// "1.7.1" belongs to "1.7"; "1.8" does not.
    private static func sameMinor(_ a: String, _ b: String) -> Bool {
        a.split(separator: ".").prefix(2).elementsEqual(b.split(separator: ".").prefix(2))
    }

    /// Numeric, component by component: "1.10" is newer than "1.9".
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0 ..< max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    // MARK: - Seen state

    private static let seenKey = "whatsNewSeenVersion"

    static var lastSeen: String? { UserDefaults.standard.string(forKey: seenKey) }
    static func markSeen(_ version: String = currentVersion) { UserDefaults.standard.set(version, forKey: seenKey) }
}
