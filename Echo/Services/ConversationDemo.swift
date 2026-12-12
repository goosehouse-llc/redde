import Foundation
#if canImport(UIKit)
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
#else
import AppKit
#endif
import WidgetKit

#if DEBUG
// Screenshot and dev-hook seeding (`-echo.demo*` launch arguments) — kept out of
// Conversation proper so the turn logic stays readable.
extension Conversation {
    /// The demo conversation's id, the same at every launch: a test that leaves it for another
    /// conversation saves it, and the next seeding replaces that copy instead of adding one more.
    static let demoID = UUID(uuidString: "DE300000-0000-4000-8000-000000000001")!

    /// Dev hook (`-echo.demo`): a canned exchange so screenshots show every transcript element.
    func seedDemo() {
        cancel()
        replaceForDemo(id: Self.demoID, messages: [Message(role: .user, text: "What's on my calendar tomorrow, and remind me to call the vet?")])
        var reply = Message(role: .assistant, text: """
        Tomorrow you have **two things** on the calendar:

        - 9:30 standup
        - 12:15 lunch with Dana

        I've added a reminder to call the vet at 4 pm. If you want to move it, say so.

        ```bash
        hermes remind --at 16:00 "call the vet"
        ```
        """)
        reply.reasoning = "The user wants two things: a calendar readout and a reminder. I'll query the calendar tool for tomorrow, then create the reminder, then summarize both briefly since this is a voice reply."
        reply.subagents = [
            SubagentActivity(id: "demo-1", goal: "Check the vet's opening hours for tomorrow", taskIndex: 0, taskCount: 2,
                             status: .completed, toolCount: 3, summary: "Open 8–6; no appointment needed for a callback.", durationSeconds: 14),
            SubagentActivity(id: "demo-2", goal: "Draft a reminder message for Dana about lunch", taskIndex: 1, taskCount: 2,
                             status: .running, toolCount: 1, lastTool: "write_file"),
        ]
        reply.tools = [ToolActivity(name: "calendar", preview: "list events for tomorrow", status: .completed,
                                    args: "date: tomorrow",
                                    output: "09:30–09:45  Standup\n12:15–13:15  Lunch with Dana"),
                       ToolActivity(name: "reminders", preview: "create reminder", status: .completed,
                                    args: "title: Call the vet\nat: 16:00",
                                    output: "created: true\nid: 4F2A")]
        reply.metrics = TurnMetrics(sentAt: .now.addingTimeInterval(-3.1), firstTokenAt: .now.addingTimeInterval(-2.4),
                                    completedAt: .now, characters: reply.text.count,
                                    usage: TokenUsage(input: 2140, output: 96, cached: nil, contextUsed: 2236), contextWindow: 131_072)
        mutateMessagesForDemo { $0.append(reply) }

        // A second exchange that exercises the richer Markdown: tasks, table, quote, links.
        mutateMessagesForDemo { $0.append(Message(role: .user, text: "Where are we on the kitchen project?")) }
        var second = Message(role: .assistant, text: """
        Kitchen remodel
        ---------------
        - [x] Permits approved
        - [x] Cabinets ordered (`ETA 09-22`)
        - [ ] Countertop template
        - [ ] Plumbing rough-in

        | Item | Qty | Cost |
        |:-----|:---:|-----:|
        | Cabinets | 12 | $6,400 |
        | Quartz | 1 | $2,150 |
        | Labor | — | $3,800 |

        > The countertop crew can't template until the cabinets are set.
        > Earliest slot is the **24th**.

        Details are in the [shared plan](https://example.com/kitchen). Ping me if you want ~~Friday~~ Monday instead.
        """)
        second.createdAt = .now
        second.metrics = TurnMetrics(sentAt: .now.addingTimeInterval(-2.2), firstTokenAt: .now.addingTimeInterval(-1.7),
                                     completedAt: .now, characters: second.text.count,
                                     usage: TokenUsage(input: 2410, output: 142, cached: nil, contextUsed: 2552), contextWindow: 131_072)
        mutateMessagesForDemo { $0.append(second) }

        mutateMessagesForDemo { $0.append(Message(role: .user, text: "Sketch the approval flow and the cost formula.")) }
        var third = Message(role: .assistant, text: """
        Here's the flow Hermes follows for a risky command:

        ```mermaid
        flowchart LR
          A[Tool call] --> B{Needs approval?}
          B -- no --> C[Run]
          B -- yes --> D[Notify you]
          D --> E{Approve / Deny}
          E -- approve --> C
          E -- deny --> F[Skip and explain]
        ```

        And the per-turn cost, with cached prompt tokens discounted:

        $$
        \\text{cost} = p_{in}\\,(n_{in} - n_{cache}) + p_{cache}\\,n_{cache} + p_{out}\\,n_{out}
        $$
        """)
        third.createdAt = .now
        third.metrics = TurnMetrics(sentAt: .now.addingTimeInterval(-2.6), firstTokenAt: .now.addingTimeInterval(-1.9),
                                    completedAt: .now, characters: third.text.count,
                                    usage: TokenUsage(input: 2610, output: 160, cached: nil, contextUsed: 2770), contextWindow: 131_072)
        mutateMessagesForDemo { $0.append(third) }
        WidgetSnapshot.save(question: messages[0].text, reply: reply.text)
        WidgetCenter.shared.reloadTimelines(ofKind: "com.goosehouse.echo.lastreply")
    }

    /// Promo video (`-echo.demoStream`): the demo's first exchange played live: the question,
    /// then the thinking, the tool calls and the answer streaming in, as a real turn would.
    /// With a number of seconds, the conversation starts empty, on the start screen, and the
    /// question is sent after that long: it rises out of the message field as a sent one does.
    func streamDemo(askingAfter delay: Double? = nil) {
        seedDemo()
        guard messages.count >= 2 else { return }
        var question = messages[0]
        let full = messages[1]
        mutateMessagesForDemo { $0 = delay == nil ? [question] : [] }
        Task { @MainActor in
            if let delay {
                try? await Task.sleep(for: .seconds(delay))
                question.createdAt = .now   // just sent, so it arrives (`MessageArrival`)
                mutateMessagesForDemo { $0 = [question] }
            }
            try? await Task.sleep(for: .seconds(0.8))
            var reply = Message(role: .assistant, text: "")
            let id = reply.id
            mutateMessagesForDemo { $0.append(reply) }
            setStreamingForDemo(true)
            defer { setStreamingForDemo(false) }
            @MainActor func update(_ change: (inout Message) -> Void) {
                change(&reply)
                mutateMessagesForDemo { if let i = $0.firstIndex(where: { $0.id == id }) { $0[i] = reply } }
            }
            let started = Date.now
            update { $0.reasoningStartedAt = .now }
            for word in full.reasoning.split(separator: " ") {
                update { $0.reasoning += ($0.reasoning.isEmpty ? "" : " ") + word }
                try? await Task.sleep(for: .milliseconds(12))
            }
            update { $0.reasoningEndedAt = .now }
            for var tool in full.tools {
                try? await Task.sleep(for: .milliseconds(260))
                tool.status = .running
                tool.startedAt = .now
                update { $0.tools.append(tool) }
                try? await Task.sleep(for: .milliseconds(900))
                update { if let i = $0.tools.firstIndex(where: { $0.id == tool.id }) { $0.tools[i].status = .completed; $0.tools[i].endedAt = .now } }
            }
            try? await Task.sleep(for: .milliseconds(300))
            let first = Date.now
            // Word by word, keeping the line breaks and code fence intact.
            var rest = Substring(full.text)
            while !rest.isEmpty {
                let end = rest.firstIndex(where: { $0 == " " || $0 == "\n" }).map { rest.index(after: $0) } ?? rest.endIndex
                update { $0.text += rest[..<end] }
                rest = rest[end...]
                try? await Task.sleep(for: .milliseconds(34))
            }
            update {
                $0.metrics = TurnMetrics(sentAt: started, firstTokenAt: first, completedAt: .now,
                                         characters: full.text.count, usage: full.metrics?.usage, contextWindow: 131_072)
            }
        }
    }

    /// Dev hook (`-echo.demoPhone`): the agent using the phone, played live for the video. It
    /// reads tomorrow's calendar, wants to add a reminder, which Phone tools puts to the person
    /// with its own question (the take waits for the answer), and then finds a photo by what
    /// it shows. Nothing on the phone is read or changed: what the tools answer is canned.
    /// `reach`: the other two instead, a call and a message, to numbers that are nobody's. On
    /// an iPhone iOS really asks about the call and the Messages sheet really opens; a
    /// simulator has no phone and no Messages, so there the two are only spoken of.
    func streamPhoneDemo(reach: Bool = false) {
        #if os(iOS)   // (the phone's tools, and pictures drawn with UIKit)
        cancel()
        replaceForDemo(messages: [])
        Task { @MainActor in
            setStreamingForDemo(true)
            defer { setStreamingForDemo(false) }
            if reach {
                try? await Task.sleep(for: .seconds(1.4))
                await playForDemo(
                    question: "Call the vet.",
                    thinking: "Riverside Vet is in the contacts with a main line and an after-hours one. It is the afternoon: the main line.",
                    steps: [(ToolActivity(name: "phone_contacts_search", preview: "vet", status: .running, output: "Riverside Vet: main, after hours"), nil),
                            (ToolActivity(name: "phone_people_call", preview: "Riverside Vet, main", status: .running, output: "asked"), {
                                if let number = URL(string: "tel:5550107700") { _ = await SystemPeople().open(number) }
                            })],
                    reply: "Your iPhone is asking whether to call **Riverside Vet**. Tap Call and it dials.")
                try? await Task.sleep(for: .seconds(1.8))
                await playForDemo(
                    question: "Text Dana that I'm running ten minutes late.",
                    thinking: "A message is the person's to send. I write it, and Messages opens with it for them.",
                    steps: [(ToolActivity(name: "phone_people_message", preview: "Dana Lee", status: .running, output: "sent"), {
                        // Where there is no Messages to open, the time a person takes to read and send.
                        if await MessageSheet.shared.present(to: ["+1 (555) 010-2030"], text: "Running about ten minutes late. Start without me!") == .failed {
                            try? await Task.sleep(for: .seconds(2.2))
                        }
                    })],
                    reply: "You sent it. Dana knows you're ten minutes behind.")
                return
            }
            // Tomorrow at four, on this phone's own calendar.
            let tomorrow = Calendar.current.dateComponents([.year, .month, .day], from: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
            let due = String(format: "%04d-%02d-%02dT16:00", tomorrow.year ?? 2026, tomorrow.month ?? 1, tomorrow.day ?? 1)
            // The question is the real one, asked by a service whose plugin and tools are stand-ins.
            let phone = DeviceToolsService(settings: .shared, defaults: UserDefaults(suiteName: "demo-phone") ?? .standard,
                                           command: { _ in "" }, run: { _, _, _ in .object([:]) })
            try? await Task.sleep(for: .seconds(1.4))
            await playForDemo(
                question: "What's on tomorrow? And remind me to call the vet at 4.",
                thinking: "Two things. Tomorrow's events come from the calendar on the phone. The reminder is a change there, so the phone asks first.",
                steps: [(ToolActivity(name: "phone_calendar_events", preview: "tomorrow", status: .running,
                                      output: "09:30 Standup\n12:15 Lunch with Dana"), nil),
                        (ToolActivity(name: "phone_reminders_add", preview: "Call the vet, 4:00 PM", status: .running, output: "added"), {
                            _ = try? await phone.perform(DeviceRequest(id: "demo", tool: DeviceTool.remindersAdd.rawValue,
                                                                       arguments: .object(["title": .string("Call the vet"), "due": .string(due)])))
                        })],
                reply: """
                Tomorrow you have **two things**:

                - 9:30 standup
                - 12:15 lunch with Dana

                The reminder to call the vet is set for 4 PM.
                """)
            try? await Task.sleep(for: .seconds(1.6))
            await playForDemo(
                question: "Find my photo of the bowling scoreboard.",
                thinking: "The phone looks through its own pictures for what they show. I ask for the best match and look at it.",
                steps: [(ToolActivity(name: "phone_photos_search", preview: "bowling scoreboard", status: .running, output: "1 match: scoreboard, lane, 187"), nil),
                        (ToolActivity(name: "phone_photos_get", preview: "Saturday, 8:42 PM", status: .running, output: "scoreboard.jpg"), nil)],
                reply: "Found it, from Saturday at 8:42 PM. You bowled a **187**, your best this year.",
                picture: Self.scoreboardForDemo())
        }
        #endif
    }

    /// The scenes of the second Phone tools video (`-echo.demoFun`): a day with the agent, every
    /// area in turn. Played like `streamPhoneDemo`; the timer and the widget are set for real, so
    /// the Lock Screen and the Home Screen show them.
    func streamFunDemo(_ scene: String) {
        #if os(iOS)   // (the phone's tools, and pictures drawn with UIKit)
        cancel()
        replaceForDemo(messages: [])
        Task { @MainActor in
            func step(_ name: String, _ preview: String, _ output: String) -> ToolActivity {
                ToolActivity(name: name, preview: preview, status: .running, output: output)
            }
            if scene == "look" {
                // Once the camera has been opened and the question asked over it.
                while DemoEye.openedAt == nil { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(3.6))
            } else {
                try? await Task.sleep(for: .seconds(1.4))
            }
            setStreamingForDemo(true)
            defer { setStreamingForDemo(false) }
            switch scene {
            case "morning":
                let today = Calendar.current.dateComponents([.year, .month, .day], from: .now)
                let due = String(format: "%04d-%02d-%02dT16:00", today.year ?? 2026, today.month ?? 1, today.day ?? 1)
                let phone = DeviceToolsService(settings: .shared, defaults: UserDefaults(suiteName: "demo-phone") ?? .standard,
                                               command: { _ in "" }, run: { _, _, _ in .object([:]) })
                await playForDemo(
                    question: "Morning! What's on today?",
                    thinking: "Today's events are on the phone's calendar.",
                    steps: [(step("phone_calendar_events", "today", "09:30 Standup\n12:15 Lunch with Dana\n19:00 Pasta night"), nil)],
                    reply: """
                    Morning ☀️ Today you've got:

                    - 9:30 standup
                    - 12:15 lunch with Dana
                    - 7:00 pasta night 🍝
                    """)
                try? await Task.sleep(for: .seconds(1.2))
                await playForDemo(
                    question: "Remind me to call the vet at 4.",
                    thinking: "A reminder is a change on the phone, so the phone asks first.",
                    steps: [(step("phone_reminders_add", "Call the vet, 4:00 PM", "added"), {
                        _ = try? await phone.perform(DeviceRequest(id: "demo", tool: DeviceTool.remindersAdd.rawValue,
                                                                   arguments: .object(["title": .string("Call the vet"), "due": .string(due)])))
                    })],
                    reply: "Done ✅ I'll nudge you at 4.")
            case "timer":
                await playForDemo(
                    question: "Pasta's in! Nine minute timer?",
                    thinking: "A timer on the phone, one of iOS's own, so it rings like the Clock app's.",
                    steps: [(step("phone_alarms_set", "Pasta, 9 minutes", "set"), {
                        _ = try? await DeviceAlarms().set(.object(["title": .string("Pasta"), "minutes": .number(9)]))
                    })],
                    reply: "Timer's on: **9 minutes**. It's on your Lock Screen, and it rings even with Redde closed.")
            case "widget":
                await playForDemo(
                    question: "Save my shopping list to Files and stick it on my widget: spaghetti, basil, parmesan, two lemons.",
                    thinking: "The list goes in Redde's folder in Files, and the same lines on its widget.",
                    steps: [(step("phone_files_save", "Shopping list.md", "saved"), nil),
                            (step("phone_widget_set", "Shopping list", "on the widget"), {
                                _ = try? await DeviceBoard().set(.object(["title": .string("Shopping list"),
                                                                         "text": .string("Spaghetti\nBasil\nParmesan\nTwo lemons")]))
                            })],
                    reply: "Saved to **Files**, and it's on your widget. Don't forget the parmesan.")
            case "photo":
                await playForDemo(
                    question: "Find my bowling scoreboard from Saturday.",
                    thinking: "The phone looks through its own pictures for what they show. I ask for the best match and look at it.",
                    steps: [(step("phone_photos_search", "bowling scoreboard", "1 match: scoreboard, lane, 187"), nil),
                            (step("phone_photos_get", "Saturday, 8:42 PM", "scoreboard.jpg"), nil)],
                    reply: "Found it 🎳 You bowled a **187**. Personal best, by the way.",
                    picture: Self.scoreboardForDemo())
            case "look":
                await playForDemo(
                    question: "Is my plant okay? It looks kind of sad.",
                    thinking: "A pothos: drooping stems, dry soil pulling away from the pot, one yellow leaf.",
                    steps: [],
                    reply: "That's a pothos, and it's **thirsty** 🪴 The droop and the dry soil give it away. Water it until it drains, and it'll perk up by tomorrow.",
                    shown: Attachment.image(DemoEye.plant(), filename: "camera.jpg"))
            case "reach":
                await playForDemo(
                    question: "Call the vet.",
                    thinking: "Riverside Vet is in the contacts with a main line and an after-hours one. It's the afternoon: the main line.",
                    steps: [(step("phone_contacts_search", "vet", "Riverside Vet: main, after hours"), nil),
                            (step("phone_people_call", "Riverside Vet, main", "asked"), {
                                if let number = URL(string: "tel:5550107700") { _ = await SystemPeople().open(number) }
                            })],
                    reply: "Your iPhone's asking whether to call **Riverside Vet** 📞 Tap Call and it dials.")
                try? await Task.sleep(for: .seconds(1.6))
                await playForDemo(
                    question: "Text Dana I'm running ten minutes late.",
                    thinking: "A message is theirs to send. I write it, and Messages opens with it.",
                    steps: [(step("phone_people_message", "Dana Lee", "written"), {
                        // Where there is no Messages to open, the time a person takes to read and send.
                        if await MessageSheet.shared.present(to: ["+1 (555) 010-2030"], text: "Running ten minutes late, start without me! 🏃") == .failed {
                            try? await Task.sleep(for: .seconds(1.6))
                        }
                    })],
                    reply: "It's written and waiting in Messages 💬 Tap Send and Dana knows.")
            default:
                break
            }
        }
        #endif
    }

    /// The next release's video (`-echo.demoCall story [seconds]`): on a live call, a bedtime story
    /// asked for after that many seconds (the time the voice screen's pose takes to hear the
    /// question, `-echo.voiceDemo` with the same words and `-echo.voiceDemoPhase follow`), the
    /// agent working on it for a while (the thinking sound's moment), then its answer written a
    /// word at a time, as the call's voice reads it. The people in it are made up.
    static let callDemoQuestion = "Tell Milo a bedtime story about our dog, Pickles."

    func streamCallDemo(after delay: Double) {
        cancel()
        replaceForDemo(messages: [])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            setStreamingForDemo(true)
            defer { setStreamingForDemo(false) }
            mutateMessagesForDemo { $0.append(Message(role: .user, text: Self.callDemoQuestion)) }
            try? await Task.sleep(for: .seconds(0.4))
            var reply = Message(role: .assistant, text: "")
            let id = reply.id
            mutateMessagesForDemo { $0.append(reply) }
            let started = Date.now
            try? await Task.sleep(for: .seconds(2.6))
            let first = Date.now
            let story = """
                Once upon a time, a little dog named Pickles found a star in the backyard. It was small and warm, \
                and it hummed when he sniffed it. So Pickles carried it inside, very gently, and tucked it under \
                Milo's pillow. And every night after that, Milo's room glowed just a little, and Pickles slept \
                right beside him. The end. Goodnight, Milo.
                """
            var rest = Substring(story)
            while !rest.isEmpty {
                let end = rest.firstIndex(of: " ").map { rest.index(after: $0) } ?? rest.endIndex
                reply.text += rest[..<end]
                rest = rest[end...]
                mutateMessagesForDemo { if let i = $0.firstIndex(where: { $0.id == id }) { $0[i] = reply } }
                try? await Task.sleep(for: .milliseconds(150))
            }
            reply.metrics = TurnMetrics(sentAt: started, firstTokenAt: first, completedAt: .now, characters: story.count, usage: nil, contextWindow: 131_072)
            mutateMessagesForDemo { if let i = $0.firstIndex(where: { $0.id == id }) { $0[i] = reply } }
        }
    }

    /// One exchange played live: the question arrives (with `shown`, a picture sent with it),
    /// then thinking, each tool step in turn (a step with something to wait for waits for it),
    /// then the reply word by word.
    private func playForDemo(question: String, thinking: String, steps: [(ToolActivity, (() async -> Void)?)], reply text: String,
                             picture: Attachment? = nil, shown: Attachment? = nil) async {
        mutateMessagesForDemo {
            var asked = Message(role: .user, text: question)
            if let shown { asked.attachments = [shown] }
            $0.append(asked)
        }
        try? await Task.sleep(for: .seconds(0.9))
        var reply = Message(role: .assistant, text: "")
        let id = reply.id
        mutateMessagesForDemo { $0.append(reply) }
        func update(_ change: (inout Message) -> Void) {
            change(&reply)
            mutateMessagesForDemo { if let i = $0.firstIndex(where: { $0.id == id }) { $0[i] = reply } }
        }
        let started = Date.now
        update { $0.reasoningStartedAt = .now }
        for word in thinking.split(separator: " ") {
            update { $0.reasoning += ($0.reasoning.isEmpty ? "" : " ") + word }
            try? await Task.sleep(for: .milliseconds(28))
        }
        update { $0.reasoningEndedAt = .now }
        for (step, wait) in steps {
            var tool = step
            try? await Task.sleep(for: .milliseconds(260))
            tool.startedAt = .now
            update { $0.tools.append(tool) }
            try? await Task.sleep(for: .milliseconds(wait == nil ? 1000 : 500))
            await wait?()
            update { if let i = $0.tools.firstIndex(where: { $0.id == tool.id }) { $0.tools[i].status = .completed; $0.tools[i].endedAt = .now } }
        }
        try? await Task.sleep(for: .milliseconds(300))
        if let picture { update { $0.attachments.append(picture) } }
        let first = Date.now
        var rest = Substring(text)
        while !rest.isEmpty {
            let end = rest.firstIndex(where: { $0 == " " || $0 == "\n" }).map { rest.index(after: $0) } ?? rest.endIndex
            update { $0.text += rest[..<end] }
            rest = rest[end...]
            try? await Task.sleep(for: .milliseconds(42))
        }
        update { $0.metrics = TurnMetrics(sentAt: started, firstTokenAt: first, completedAt: .now, characters: text.count, usage: nil, contextWindow: 131_072) }
    }

    /// A picture of a bowling alley's scoreboard, drawn: the photo the demo's agent finds.
    static func scoreboardForDemo() -> Attachment? {
        #if os(iOS)   // (the phone's tools, and pictures drawn with UIKit)
        let size = CGSize(width: 1200, height: 800)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor(red: 0.04, green: 0.05, blue: 0.12, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            // The glow of a screen hung over the lane.
            let glow = CGGradient(colorsSpace: nil, colors: [UIColor(red: 0.16, green: 0.25, blue: 0.62, alpha: 1).cgColor,
                                                              UIColor(red: 0.04, green: 0.05, blue: 0.12, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
            cg.drawRadialGradient(glow, startCenter: CGPoint(x: 600, y: 380), startRadius: 0, endCenter: CGPoint(x: 600, y: 380), endRadius: 720, options: [])
            func write(_ text: String, at point: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor, width: CGFloat? = nil) {
                let style = NSMutableParagraphStyle()
                style.alignment = width == nil ? .left : .center
                let string = NSAttributedString(string: text, attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                                                                             .foregroundColor: color, .paragraphStyle: style])
                if let width { string.draw(in: CGRect(x: point.x, y: point.y, width: width, height: size * 1.4)) } else { string.draw(at: point) }
            }
            let gold = UIColor(red: 1, green: 0.78, blue: 0.25, alpha: 1)
            write("LANE 12", at: CGPoint(x: 70, y: 56), size: 64, weight: .heavy, color: gold)
            write("SAT 8:42 PM", at: CGPoint(x: 800, y: 76), size: 40, weight: .semibold, color: .white.withAlphaComponent(0.7))
            let rows: [(String, [String], [String], String)] = [
                ("ALEX", ["X", "9/", "X", "X", "81", "X", "7/", "X", "9-", "XX8"], ["20", "40", "68", "87", "96", "116", "136", "155", "164", "187"], "187"),
                ("DANA", ["72", "X", "9/", "63", "X", "8/", "71", "X", "9/", "X81"], ["9", "29", "45", "54", "74", "91", "99", "119", "139", "158"], "158"),
            ]
            for (r, row) in rows.enumerated() {
                let top = 210 + CGFloat(r) * 270
                write(row.0, at: CGPoint(x: 70, y: top - 62), size: 46, weight: .bold, color: .white)
                write(row.3, at: CGPoint(x: 930, y: top - 74), size: 64, weight: .heavy, color: r == 0 ? gold : .white, width: 200)
                for frame in 0 ..< 10 {
                    let box = CGRect(x: 70 + CGFloat(frame) * 106, y: top, width: 100, height: 150)
                    UIColor.white.withAlphaComponent(0.08).setFill()
                    UIBezierPath(roundedRect: box, cornerRadius: 10).fill()
                    UIColor.white.withAlphaComponent(0.35).setStroke()
                    let edge = UIBezierPath(roundedRect: box, cornerRadius: 10)
                    edge.lineWidth = 2
                    edge.stroke()
                    write(row.1[frame], at: CGPoint(x: box.minX, y: box.minY + 14), size: 34, weight: .semibold, color: .white.withAlphaComponent(0.85), width: 100)
                    write(row.2[frame], at: CGPoint(x: box.minX, y: box.minY + 78), size: 40, weight: .bold, color: r == 0 ? gold : .white, width: 100)
                }
            }
        }
        return Attachment.image(image, filename: "scoreboard.jpg")
        #else
        return nil
        #endif
    }

    /// Measuring aid (`-echo.demoHeavy [turns]`, 32 by default): a thread of long replies, about
    /// ten thousand characters each, like a long session with a model that writes at length.
    func seedHeavyDemo(turns: Int) {
        cancel()
        let section = """
        ## Sequencing the work

        The countertop crew can't template until the cabinets are set, so everything hangs on that \
        delivery. The supplier confirmed the **18th**, two days ahead of the date, which leaves room \
        for one slip but not two. If the truck is late, the template moves to the following week \
        and the install with it.

        - Demo comes first, with the plumber capping the lines the same afternoon
        - Rough-in for the island and the under-cabinet lights follows
        - Nothing closes up until the inspection passes
        - Drywall and paint go in while the room is empty

        ```bash
        hermes remind --at 16:00 "confirm the cabinet delivery window"
        ```

        After that the cabinets go in and get levelled, and only then is there something to \
        measure against. Stone takes about ten days from template to install.


        """
        let reply = String(repeating: section, count: 12)   // ≈ 10,000 characters
        var all: [Message] = []
        for turn in 1 ... max(1, turns) {
            all.append(Message(role: .user, text: "Turn \(turn): walk me through the sequence again, in full."))
            all.append(Message(role: .assistant, text: reply))
        }
        replaceForDemo(messages: all)
    }

    /// Screenshot helper: trims the seeded demo to its first messages.
    func keepFirstMessages(_ n: Int) { mutateMessagesForDemo { $0 = Array($0.prefix(n)) } }

    /// `-echo.demoNotes`: the first reply wrote a line before its tool calls.
    func seedWorkingNoteDemo() {
        mutateMessagesForDemo { messages in
            guard let index = messages.firstIndex(where: { $0.role == .assistant }) else { return }
            messages[index].notes = [WorkingNote(text: "Let me check the vet's hours before I set that up.", afterTools: 0)]
        }
    }

    /// `-echo.demoQuote`: a message of the person's that quotes the first reply, the last reply
    /// quoted in the composer, and three suggested replies. `far`: a dozen exchanges between the
    /// reply and the message quoting it, so it is off screen even on a tall iPad.
    func seedQuoteDemo(far: Bool = false) {
        guard let first = messages.first(where: { $0.role == .assistant }) else { return }
        let asked = Quote.message("Can the vet call wait until Friday?", quoting: QuotedText(text: Quote.excerpt(first.text, limit: 90)))
        if far {
            let between = (1...12).flatMap { n in
                [Message(role: .user, text: "And item \(n) on the list?"),
                 Message(role: .assistant, text: "Item \(n) is done. I checked it off and moved the next one up so it's first in line for tomorrow morning.")]
            }
            mutateMessagesForDemo { $0 += between }
        }
        mutateMessagesForDemo { $0.append(Message(role: .user, text: asked)) }
        if let last = messages.last(where: { $0.role == .assistant }) { quote(last, speaker: "Sol") }
        showFollowUpsForDemo(["Yes, move it to Friday", "What time works best?", "Remind me Thursday too"])
    }

    /// UI-test helper: a reply with a connection's details in a table, as Claude Code wrote one
    /// (2026-12-10: on the iPad the token in it couldn't be selected to copy). The token is made up.
    func seedTableDemo() {
        mutateMessagesForDemo {
            $0.append(Message(role: .user, text: "Give me the login to test with"))
            $0.append(Message(role: .assistant, text: """
            The bridge is already running on the Mac with OpenClaw set up as one of its agents. I'm checking that the gateway finished starting, then I'll get the bridge's address and token.

            The OpenClaw gateway is running, and its connectivity check passes. Redde doesn't connect to the gateway directly. It goes through the bridge, which was already running with OpenClaw set up as one of its agents.

            **To connect in Redde:** go to Settings › Connection › Set up connection… › Claude Code, Codex and others (ACP).

            | | |
            |---|---|
            | Address | `ws://bridge.example.ts.net:8767` |
            | Token | `Q7xJ2mWk_9pLs4Rt0VbNc-8YhDf3GzKe1AuTo5Wq` |
            | Agent | OpenClaw (`openclaw`) |

            Things to know before testing:

            - The phone must be on your Tailscale network.
            """))
        }
    }

    /// UI-test helper (`-echo.demoMcpApp`): a reply that called an MCP tool with a screen, the
    /// lab's counter, its screen handed over by a stand-in for the plugin (McpAppUITests).
    func seedMcpAppDemo() {
        let demo = McpAppDemo()
        McpApps.shared.demo = .init(session: McpAppDemo.session, profile: "default")
        McpApps.shared.plugin = { words in demo.answer(words) }
        mutateMessagesForDemo {
            $0.append(Message(role: .user, text: "Show me the lab counter, starting at 3"))
            var reply = Message(role: .assistant, text: "Here's the counter, at 3. Add to it on its screen.")
            reply.tools = [ToolActivity(name: "mcp__labapps__lab_counter", preview: nil, status: .completed, args: "start: 3",
                                        output: "The counter is at 3.")]
            $0.append(reply)
        }
    }

    /// UI-test helper: a reply with React components to draw, as Claude writes them (2026-12-11):
    /// a counter that keeps its count (`window.storage`) and a chart.
    func seedReactDemo() {
        mutateMessagesForDemo {
            $0.append(Message(role: .user, text: "Make me a tap counter that remembers, and a chart of my week"))
            $0.append(Message(role: .assistant, text: """
            Here's the counter. It keeps its count when you come back:

            ```jsx
            import React, { useState, useEffect } from 'react';
            import { Card, CardHeader, CardTitle, CardContent } from '@/components/ui/card';
            import { Button } from '@/components/ui/button';
            import { Plus } from 'lucide-react';

            export default function TapCounterDemo() {
              const [count, setCount] = useState(0);
              useEffect(() => {
                window.storage.get('count').then(r => { if (r) setCount(Number(r.value)); }).catch(() => {});
              }, []);
              const add = () => {
                const next = count + 1;
                setCount(next);
                window.storage.set('count', String(next));
              };
              return (
                <Card className="max-w-xs">
                  <CardHeader><CardTitle>Tap counter</CardTitle></CardHeader>
                  <CardContent className="flex items-center gap-4">
                    <span className="text-3xl font-bold">{`Count: ${count}`}</span>
                    <Button onClick={add}><Plus className="h-4 w-4" /> Add one</Button>
                  </CardContent>
                </Card>
              );
            }
            ```

            And your week:

            ```tsx
            import { BarChart, Bar, XAxis, YAxis, Tooltip, ResponsiveContainer } from 'recharts';

            const data: { day: string; steps: number }[] = [
              { day: 'Mon', steps: 6400 }, { day: 'Tue', steps: 8100 }, { day: 'Wed', steps: 5200 },
              { day: 'Thu', steps: 9900 }, { day: 'Fri', steps: 7300 },
            ];

            export default function WeekDemo() {
              return (
                <div className="p-2">
                  <h2 className="text-lg font-semibold mb-2">Steps this week</h2>
                  <ResponsiveContainer width="100%" height={200}>
                    <BarChart data={data}>
                      <XAxis dataKey="day" />
                      <YAxis />
                      <Tooltip />
                      <Bar dataKey="steps" fill="#6366f1" radius={[4, 4, 0, 0]} />
                    </BarChart>
                  </ResponsiveContainer>
                </div>
              );
            }
            ```
            """))
        }
    }

    /// UI-test helper: pages in a reply that load their libraries from a CDN, as agents write them
    /// (`WebLibraries`): a Chart.js chart that answers a tap, D3, React with Babel, a module's import.
    func seedChartsDemo() {
        mutateMessagesForDemo {
            $0.append(Message(role: .user, text: "Chart my steps this week"))
            $0.append(Message(role: .assistant, text: """
            Here's your week. Tap a bar for its day:

            ```html
            <!doctype html>
            <html><head><script src="https://cdn.jsdelivr.net/npm/chart.js@4/dist/chart.umd.min.js"></script></head>
            <body>
            <p id="picked">Tap a bar</p>
            <div style="height:220px"><canvas id="steps"></canvas></div>
            <script>
            const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
            const pick = (items) => { if (items.length) document.getElementById('picked').textContent = 'Picked ' + days[items[0].index]; };
            new Chart(document.getElementById('steps'), {
              type: 'bar',
              data: { labels: days, datasets: [{ label: 'Steps', data: [6400, 8100, 5200, 9900, 7300], backgroundColor: '#6366f1', borderRadius: 4 }] },
              options: { maintainAspectRatio: false, interaction: { mode: 'index', intersect: false },
                plugins: { legend: { display: false } },
                onHover: (e, items) => pick(items), onClick: (e, items) => pick(items) }
            });
            </script>
            </body></html>
            ```
            """))
            $0.append(Message(role: .user, text: "And with D3, React and a module?"))
            $0.append(Message(role: .assistant, text: """
            D3:

            ```html
            <!doctype html>
            <html><body>
            <div id="d3"></div>
            <script src="https://d3js.org/d3.v7.min.js"></script>
            <script>
            const data = [3, 7, 4, 9, 5];
            const svg = d3.select('#d3').append('svg').attr('width', 300).attr('height', 110);
            svg.selectAll('rect').data(data).join('rect')
              .attr('x', (d, i) => i * 60).attr('y', d => 110 - d * 12).attr('width', 50).attr('height', d => d * 12).attr('fill', 'var(--accent)');
            d3.select('#d3').append('p').text('D3 drew ' + data.length + ' bars');
            </script>
            </body></html>
            ```

            React, with Babel:

            ```html
            <!doctype html>
            <html><head>
            <script crossorigin src="https://unpkg.com/react@18/umd/react.production.min.js"></script>
            <script crossorigin src="https://unpkg.com/react-dom@18/umd/react-dom.production.min.js"></script>
            <script src="https://unpkg.com/@babel/standalone/babel.min.js"></script>
            </head><body><div id="root"></div>
            <script type="text/babel">
            function Likes() {
              const [n, setN] = React.useState(0);
              return <button onClick={() => setN(n + 1)}>{'Liked ' + n + ' times'}</button>;
            }
            ReactDOM.createRoot(document.getElementById('root')).render(<Likes />);
            </script>
            </body></html>
            ```

            And a module:

            ```html
            <!doctype html>
            <html><body><p id="m">Loading</p>
            <script type="module">
            import * as d3 from "https://cdn.jsdelivr.net/npm/d3@7/+esm";
            d3.select('#m').text('Module import works: ' + d3.sum([1, 2, 3]));
            </script>
            </body></html>
            ```
            """))
        }
    }

    /// UI-test helper: a trip on a map from a ```geojson block (any agent), and one from the
    /// plugin's map card with stops on the way (`MapCard`, 2026-12-11).
    func seedMapsDemo() {
        mutateMessagesForDemo {
            $0.append(Message(role: .user, text: "Plan a coast drive from San Francisco to LA"))
            $0.append(Message(role: .assistant, text: """
            Here's the drive, with three stops:

            ```geojson
            {"type": "FeatureCollection", "title": "Coast drive", "route": "driving", "features": [
              {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-122.4194, 37.7749]}, "properties": {"name": "San Francisco"}},
              {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-121.8947, 36.6002]}, "properties": {"name": "Monterey", "description": "Aquarium and lunch"}},
              {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-121.8081, 36.2704]}, "properties": {"name": "Big Sur", "description": "McWay Falls"}},
              {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-120.6596, 35.2828]}, "properties": {"name": "San Luis Obispo", "description": "Overnight"}},
              {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-118.2437, 34.0522]}, "properties": {"name": "Los Angeles"}}
            ]}
            ```
            """))
            var reply = Message(role: .assistant, text: "And the parks on the way back.")
            let args = try? JSONValue.parse(Data(#"""
            {"cards": [{"type": "map", "title": "Parks on the way back", "route": {"mode": "driving",
              "from": {"name": "Los Angeles", "latitude": 34.0522, "longitude": -118.2437},
              "via": [{"name": "Pinnacles National Park", "latitude": 36.4906, "longitude": -121.1825}],
              "to": {"name": "Yosemite Valley", "latitude": 37.7456, "longitude": -119.5936}}}]}
            """#.utf8))
            reply.tools = [ToolActivity(name: ReplyCards.tool, preview: "map", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
            reply.cards = ReplyCards.parse(args)
            $0.append(reply)
        }
    }

    /// UI-test helper: the demo repeated until the transcript is many screens long, ending on a
    /// known line so a test can tell it reached the bottom.
    func seedLongDemo() {
        seedDemo()
        let one = messages
        let repeated = (0..<8).flatMap { _ in
            one.map { m -> Message in
                var copy = Message(role: m.role, text: m.text, createdAt: m.createdAt)
                copy.metrics = m.metrics; copy.reasoning = m.reasoning; copy.tools = m.tools; copy.subagents = m.subagents
                return copy
            }
        }
        mutateMessagesForDemo { $0 = repeated }
        mutateMessagesForDemo { $0.append(Message(role: .user, text: "End of the long demo.")) }
    }

    /// Dev hook (`-echo.demoLongTurn`): a reply that made 32 tool calls with nothing written beside
    /// them, as a long agent run leaves it (a Reddit report, 2026-11-23: 47 tools and half a screen
    /// of nothing above them).
    func seedLongTurnDemo() {
        cancel()
        let steps = (1...32).map { step -> Message in
            var row = Message(role: .assistant, text: "")
            row.reasoning = "Step \(step): what comes next."
            row.tools = [ToolActivity(name: "terminal", preview: "ls episodes/\(step)", status: .completed)]
            return row
        }
        replaceForDemo(messages: [Message(role: .user, text: "Make packages for episodes 47 and 48.")] + steps
                       + [Message(role: .assistant, text: "Both packages are made.")])
    }

    /// Dev hook (`-echo.demoTodos`): two replies in which the agent keeps a task list, written the
    /// way a transcript holds it: the first call names the whole list, the next ones only what
    /// changed, and the checklist is read back out of those steps.
    func seedTodoDemo() {
        cancel()
        var first = Message(role: .assistant, text: "I'll move the blog in five steps. The export is done and the import is running now.")
        first.tools = [
            ToolActivity(name: "todo_list", preview: "5 tasks", status: .completed, args: """
            merge: false
            todos: [{"id":"1","content":"Export the posts from the old site","status":"in_progress"},{"id":"2","content":"Import them into the new one","status":"pending"},{"id":"3","content":"Fix the image links","status":"pending"},{"id":"3a","content":"Cover images","status":"pending","parent":"3"},{"id":"3b","content":"Inline images","status":"pending","parent":"3"},{"id":"4","content":"Redirect the old addresses","status":"pending"},{"id":"5","content":"Check the feed in a reader","status":"pending"}]
            """),
            ToolActivity(name: "terminal", preview: "wp export --dir=./export", status: .completed, args: "command: wp export --dir=./export", output: "Success: 214 posts exported."),
            ToolActivity(name: "todo_list", preview: "2 updates", status: .completed, args: """
            merge: true
            todos: [{"id":"1","status":"completed"},{"id":"2","status":"in_progress"}]
            """),
        ]
        var second = Message(role: .assistant, text: "Imported, and the cover images are fixed. The old site has no redirect plugin, so I've dropped that step; say if you want redirects done at the server instead.")
        second.tools = [
            ToolActivity(name: "todo_list", preview: "4 updates", status: .completed, args: """
            merge: true
            todos: [{"id":"2","status":"completed"},{"id":"3","status":"in_progress"},{"id":"3a","status":"completed"},{"id":"4","status":"cancelled"}]
            """),
        ]
        replaceForDemo(messages: [Message(role: .user, text: "Move the blog to the new site."), first,
                                  Message(role: .user, text: "Carry on."), second])
    }

    /// Dev hook (`-echo.demoBots`): a chat with a bot, Quill, for the Bots screenshots.
    func seedBotDemo() {
        cancel()
        // One id, so seeding again replaces the saved copy rather than adding one.
        replaceForDemo(id: UUID(uuidString: "DE300000-0000-4000-8000-000000000002")!, serverSessionID: "demo-bot-writer", messages: [
            Message(role: .user, text: "Can you tighten the opening of the hike post?"),
            Message(role: .assistant, text: """
                Here's a tighter opening:

                > We left the car at six, before the fog had made up its mind.

                It drops the weather report and starts on the trail. Want me to carry that through the next paragraph?
                """),
        ] + (DevHooks.demoMarks ? Self.botExchangeDemo : []), bot: BotRef(profile: "writer", name: "Quill"))
    }

    /// With `-echo.demoMarks`: Scout messages Quill, Quill asks Scout back, and Scout's reply
    /// comes in, for the screenshots of bots talking.
    private static var botExchangeDemo: [Message] {
        var asked = Message(role: .user, text: "Dana wants the post to mention Lost Lake. Can you work it into the second paragraph?")
        asked.delivered = Delivered(kind: .message, profile: "scout", name: "Scout")
        var reply = Message(role: .assistant, text: "Happy to. I've asked Scout which trailhead it starts from, so the line is right.")
        reply.tools = [ToolActivity(name: "message_agent", preview: "@scout", status: .completed, args: "message: Which trailhead for Lost Lake?\ntarget: scout")]
        var answer = Message(role: .user, text: "From the Gold Creek trailhead: 4.2 miles, about 1,100 ft of climbing.")
        answer.delivered = Delivered(kind: .reply, profile: "scout", name: "Scout")
        var done = Message(role: .assistant, text: "Added: *By noon we'd reached Lost Lake, 4.2 miles up from Gold Creek.*")
        done.tools = []
        var notice = Message(role: .user, text: "built in 3.1 s")
        notice.delivered = Delivered(kind: .process, title: "Background task finished: npm run build")
        return [asked, reply, answer, done, notice]
    }

    /// Dev hook (`-echo.demoPhoneShot`): the agent having used the phone four times, short, for
    /// the Phone tools store screenshot: the day from the calendar, a timer, the widget, a
    /// message. Short so the screenshot's insets (the timer on the Lock Screen, the widget) sit
    /// below it.
    func seedPhoneShotDemo() {
        cancel()
        func answer(_ text: String, _ tools: [(String, String)]) -> Message {
            var reply = Message(role: .assistant, text: text)
            reply.tools = tools.map { ToolActivity(name: $0.0, preview: $0.1, status: .completed) }
            return reply
        }
        replaceForDemo(messages: [
            Message(role: .user, text: "Morning! What's on today?"),
            answer("Morning ☀️ Standup at 9:30, lunch with Dana at 12:15, and pasta night at 7 🍝", [("phone_calendar_events", "today")]),
            Message(role: .user, text: "Pasta's in! Nine minute timer?"),
            answer("Timer's on: **9 minutes**. It's on your Lock Screen ⏰", [("phone_alarms_set", "Pasta, 9 minutes")]),
            Message(role: .user, text: "Stick my shopping list on my widget."),
            answer("Done 🛒 Spaghetti, basil, parmesan and two lemons, right on your Home Screen.", [("phone_files_read", "Shopping list.md"), ("phone_widget_set", "Shopping list")]),
            Message(role: .user, text: "Text Dana I'm running ten minutes late."),
            answer("It's written and waiting in Messages 💬 Tap Send and Dana knows.", [("phone_people_message", "Dana Lee")]),
        ])
    }

    /// Dev hook (`-echo.demoPhotos [n]`): a reply with n photos, as the phone's photo tool hands
    /// them over one after another (five unless a number says otherwise), after a message that
    /// sent two and a reply with one, to look at the collage and the viewer. The pictures are
    /// drawn here: a colour each, its number large in the middle, in the shapes a camera makes,
    /// with fine lines to zoom into.
    func seedPhotoDemo(count: Int = 5) {
        #if os(iOS)   // (the phone's tools, and pictures drawn with UIKit)
        reset()
        func picture(_ number: Int, set: String) -> Attachment {
            let shapes = [CGSize(width: 1600, height: 1200), CGSize(width: 1200, height: 1600), CGSize(width: 1600, height: 1600), CGSize(width: 1600, height: 900)]
            let size = shapes[(number - 1) % shapes.count]
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { context in
                let hue = CGFloat((number * 67) % 360) / 360
                UIColor(hue: hue, saturation: 0.55, brightness: 0.62, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                UIColor.white.withAlphaComponent(0.18).setStroke()
                for x in stride(from: CGFloat(0), through: size.width, by: 40) {
                    let line = UIBezierPath(); line.move(to: CGPoint(x: x, y: 0)); line.addLine(to: CGPoint(x: x, y: size.height)); line.stroke()
                }
                for y in stride(from: CGFloat(0), through: size.height, by: 40) {
                    let line = UIBezierPath(); line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y)); line.stroke()
                }
                let words = NSAttributedString(string: "\(number)", attributes: [
                    .font: UIFont.systemFont(ofSize: size.height * 0.5, weight: .bold), .foregroundColor: UIColor.white,
                ])
                let room = words.size()
                words.draw(at: CGPoint(x: (size.width - room.width) / 2, y: (size.height - room.height) / 2))
            }
            return Attachment(kind: .image, filename: "\(set)-\(number).jpg", mimeType: "image/jpeg", data: jpeg)
        }
        var sent = Message(role: .user, text: "Which of these two is sharper?")
        sent.attachments = [picture(1, set: "sent"), picture(2, set: "sent")]
        var one = Message(role: .assistant, text: "The second. Here it is again.")
        one.attachments = [picture(2, set: "again")]
        var reply = Message(role: .assistant, text: "Here are the \(count) most recent photos from your library.")
        reply.attachments = (1 ... max(count, 1)).map { picture($0, set: "photo") }
        replaceForDemo(messages: [sent, one, Message(role: .user, text: "Show me my latest photos."), reply])
        #endif
    }

    /// Dev hook (`-echo.demoAudio`): a reply that came with a sound file, as the agent's speech
    /// tool delivers one, to look at the player and to press it. The sound is a tone made here:
    /// four seconds, rising.
    func seedAudioDemo() {
        // A new conversation first, not only a stop: the one saved last may still be coming off
        // the disk, or be there already with a message it is trying to send, and either can take
        // the screen back.
        reset()
        let rate = 16000, seconds = 4
        var wav = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        let count = rate * seconds
        wav.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + count * 2)); wav.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        wav.append(contentsOf: Array("data".utf8)); put(UInt32(count * 2))
        var phase = 0.0
        for i in 0 ..< count {
            let t = Double(i) / Double(rate)
            phase += 2 * .pi * (330 + 55 * t) / Double(rate)
            put(Int16(sin(phase) * 6000 * min(1, t * 8, (Double(seconds) - t) * 8)))
        }
        var reply = Message(role: .assistant, text: "Here is this morning's summary, read aloud. It runs to about a minute.")
        reply.attachments = [Attachment(kind: .other, filename: "summary.wav", mimeType: "audio/wav", data: wav)]
        replaceForDemo(messages: [Message(role: .user, text: "Read me this morning's summary."), reply])
    }

    /// Dev hook (`-echo.demoDocument`): a reply that came with a Markdown file, as an agent's
    /// `MEDIA:` delivery arrives, to open in QuickLook; then one that names its files by path.
    func seedDocumentDemo() {
        reset()
        let markdown = "# Morning briefing\n\n- Three posts worth reading\n- Dry until three, then rain\n"
        // And one named that isn't here: with no Dashboard login it can't be fetched.
        var reply = Message(role: .assistant, text: "Here is this morning's briefing as a file.\nMEDIA:/home/hermes/briefings/week-ahead.md")
        reply.attachments = [Attachment(kind: .text, filename: "briefing.md", mimeType: "text/markdown", data: Data(markdown.utf8))]
        // And files named only in passing: each path opens its file.
        let samples = Message(role: .assistant, text: "I made two voice samples and left them at `/home/hermes/voices/af heart.wav` and /home/hermes/voices/bm_lewis.wav.")
        replaceForDemo(messages: [Message(role: .user, text: "Send me this morning's briefing as a file."), reply,
                                  Message(role: .user, text: "And a couple of voice samples?"), samples])
    }

    /// What's on the calendar as an agenda card (`-echo.demoAgenda`): tomorrow's day, then the
    /// rest of the week with a free day in it. Dates from today, times in this phone's zone.
    func seedAgendaDemo(tomorrowOnly: Bool = false) {
        reset()
        let calendar = Calendar.current
        func day(_ offset: Int) -> String {
            let date = calendar.date(byAdding: .day, value: offset, to: .now) ?? .now
            let p = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", p.year ?? 2026, p.month ?? 1, p.day ?? 1)
        }
        let tomorrow = day(1)
        let json = """
        {"cards": [{"type": "agenda", "title": "Tomorrow", "date": "\(tomorrow)", "events": [
          {"title": "Milo's soccer", "start": "\(tomorrow)T09:00:00", "end": "\(tomorrow)T10:15:00", "calendar": "Family", "location": "Lake Eola Park"},
          {"title": "Call with Mom", "start": "\(tomorrow)T11:00:00", "end": "\(tomorrow)T11:30:00", "calendar": "Personal"},
          {"title": "Lunch with Dana", "start": "\(tomorrow)T12:30:00", "end": "\(tomorrow)T13:30:00", "calendar": "Personal", "location": "Rossio Roasters"},
          {"title": "Dentist", "start": "\(tomorrow)T16:00:00", "end": "\(tomorrow)T17:00:00", "calendar": "Family",
           "location": "200 East Robinson St, Orlando, FL", "notes": "Bring the insurance card. Parking is behind the building."},
          {"title": "Book club", "start": "\(tomorrow)T18:00:00", "end": "\(tomorrow)T20:00:00", "calendar": "Family", "location": "Thornton Park",
           "notes": "Finish chapter twelve"},
          {"title": "Recycling day", "start": "\(tomorrow)", "calendar": "Home"}]}]}
        """
        let week = """
        {"cards": [{"type": "agenda", "title": "This week", "dates": ["\(day(2))", "\(day(3))", "\(day(4))"], "events": [
          {"title": "Planning session", "start": "\(day(2))T10:00:00", "end": "\(day(2))T11:30:00", "calendar": "Work"},
          {"title": "Design review", "start": "\(day(2))T11:00:00", "end": "\(day(2))T12:00:00", "calendar": "Work", "location": "Zoom"},
          {"title": "Haircut", "start": "\(day(2))T16:00:00", "end": "\(day(2))T16:45:00", "calendar": "Personal", "location": "Fade Bros"},
          {"title": "Dinner at the Pecks'", "start": "\(day(4))T18:30:00", "calendar": "Family"}]}]}
        """
        func reply(_ text: String, _ cards: String) -> Message {
            var reply = Message(role: .assistant, text: text)
            let args = try? JSONValue.parse(Data(cards.utf8))
            reply.tools = [ToolActivity(name: ReplyCards.tool, preview: "agenda", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
            reply.cards = ReplyCards.parse(args)
            return reply
        }
        let first = [Message(role: .user, text: "What's on my calendar tomorrow?"),
                     reply("Five things and recycling day, with a free stretch after lunch; the dentist at 4 is the one to leave early for.", json)]
        replaceForDemo(messages: tomorrowOnly ? first : first + [Message(role: .user, text: "And the rest of the week?"),
                                                                 reply("A light week: the day after next is free.", week)])
    }

    /// `-echo.demoCards`: a reply that shows a walk on a map, three places and the weather, asked
    /// for with `redde_show` as an agent would (made-up cafés, real streets of Lisbon), the person
    /// said to be at the office. The forecast is from this hour on, with storms coming in two hours'
    /// time. `only` "weather" or "places": that card alone, first on the screen; "purchase": a purchase card instead.
    func seedCardsDemo(only: String? = nil) {
        reset()
        let calendar = Calendar.current
        let hour = calendar.date(bySettingHour: calendar.component(.hour, from: .now), minute: 0, second: 0, of: .now) ?? .now
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd'T'HH:00"
        let updated = ISO8601DateFormatter()
        updated.timeZone = .current
        let skies = ["partly_cloudy", "partly_cloudy", "rain", "thunderstorm", "thunderstorm", "rain", "cloudy", "partly_cloudy", "clear", "clear", "clear", "clear"]
        let temperatures = [19, 20, 20, 17, 16, 17, 18, 17, 16, 15, 15, 14], chances = [10, 20, 55, 80, 75, 40, 15, 5, 5, 0, 0, 0]
        let gusts = [14, 16, 30, 48, 41, 26, 18, 14, 12, 10, 10, 9]
        let hours = (0 ..< 12).map { i in
            #"{"time": "\#(stamp.string(from: hour.addingTimeInterval(Double(i) * 3600)))", "temperature": \#(temperatures[i]), "condition": "\#(skies[i])", "#
                + #""precipitation": \#(chances[i]), "gusts": \#(gusts[i])}"#
        }.joined(separator: ", ")
        func day(_ offset: Int) -> String {
            let p = calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: offset, to: .now) ?? .now)
            return String(format: "%04d-%02d-%02d", p.year ?? 2026, p.month ?? 1, p.day ?? 1)
        }
        let map = """
          {"type": "map", "title": "To Rossio Roasters", "route": {"mode": "walking",
            "from": {"name": "The office", "address": "Praça do Comércio, Lisbon", "latitude": 38.7076, "longitude": -9.1365},
            "to": {"name": "Rossio Roasters", "address": "Rua das Portas de Santo Antão 136, Lisbon", "latitude": 38.7176, "longitude": -9.1404}}}
        """
        let places = """
          {"type": "places", "title": "Coffee near the office", "places": [
            {"name": "Rossio Roasters", "category": "Coffee", "price": "$$", "rating": 4.7, "hours": "Open until 9 PM", "pick": true,
             "address": "Rua das Portas de Santo Antão 136", "latitude": 38.7176, "longitude": -9.1404, "phone": "+351 21 000 0001"},
            {"name": "Tram 28 Café", "category": "Café", "price_level": 1, "rating": 4.5, "closes": "5 PM", "address": "Rua da Conceição 22",
             "latitude": 38.7103, "longitude": -9.1378},
            {"name": "Alfama Bean", "category": "Café and bakery", "price": "$$", "rating": "4.8", "open_until": "7 PM",
             "address": "Largo do Chafariz de Dentro 5", "latitude": 38.7116, "longitude": -9.1279}]}
        """
        let weather = """
          {"type": "weather", "place": "Lisbon", "units": "C", "source": "From the forecast the agent looked up", "updated": "\(updated.string(from: .now))",
           "now": {"temperature": 19, "condition": "partly_cloudy", "high": 21, "low": 15, "feels_like": 18, "wind": "14 km/h NW", "humidity": 62, "precipitation": 10},
           "hours": [\(hours)],
           "days": [{"date": "\(day(0))", "high": 21, "low": 15, "condition": "thunderstorm", "precipitation": 80},
                    {"date": "\(day(1))", "high": 22, "low": 16, "condition": "clear"},
                    {"date": "\(day(2))", "high": 20, "low": 15, "condition": "partly_cloudy", "precipitation": 10},
                    {"date": "\(day(3))", "high": 18, "low": 12, "condition": "rain", "precipitation": 70},
                    {"date": "\(day(4))", "high": 19, "low": 14, "condition": "cloudy"},
                    {"date": "\(day(5))", "high": 23, "low": 15, "condition": "clear"},
                    {"date": "\(day(6))", "high": 24, "low": 16, "condition": "clear"}]}
        """
        let newest = ["recipe", "delivery", "flight", "show", "conversion", "stock"]
        let only = only.flatMap { (["weather", "places", "purchase", "pricecheck", "home", "homekit", "reminder", "compare", "score"] + newest).contains($0) ? $0 : nil }   // else the next launch flag
        if only == "purchase" { seedPurchaseDemo(); return }
        if only == "pricecheck" { seedPriceCheckDemo(); return }
        if let only, ["home", "homekit", "reminder", "compare", "score"].contains(only) { seedMoreCardsDemo(only); return }
        if let only, newest.contains(only) { seedNewestCardsDemo(only); return }
        let shown = switch only ?? "" {
        case "weather": [weather]
        case "places": [places]
        default: [map, places, weather]
        }
        PlaceLookup.shared.pretend(latitude: 38.7076, longitude: -9.1365)   // at the office
        var reply = Message(role: .assistant, text: only == "weather" ? "Probably: storms roll in a couple of hours from now and peak an hour later. Take the umbrella."
                            : "Rossio Roasters is the pick: a short walk, and open late. Go soon: storms are due in a couple of hours.")
        let args = try? JSONValue.parse(Data(#"{"cards": [\#(shown.joined(separator: ", "))]}"#.utf8))
        reply.tools = [ToolActivity(name: ReplyCards.tool, preview: "map, places, weather", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
        reply.cards = ReplyCards.parse(args)
        if only != nil {
            replaceForDemo(messages: [Message(role: .user, text: only == "weather" ? "Is it going to rain this afternoon?" : "Good coffee near the office?"), reply])
            return
        }
        // The time somewhere: drawn running, from the phone's clock.
        var clock = Message(role: .assistant, text: "Tokyo's time is on the card, and it keeps running.")
        let clockArgs = try? JSONValue.parse(Data(#"{"cards": [{"type": "time", "place": "Tokyo", "timezone": "Asia/Tokyo"}]}"#.utf8))
        clock.tools = [ToolActivity(name: ReplyCards.tool, preview: "time", status: .completed, args: ToolActivity.args(ReplyCards.tool, clockArgs))]
        clock.cards = ReplyCards.parse(clockArgs)
        // A street address with no map of its own: Redde adds one (`AddressMaps`).
        let address = Message(role: .assistant, text: "Your dentist is at **200 East Robinson St, Orlando, FL 32801**. Parking is behind the building; bring your insurance card.")
        replaceForDemo(messages: [Message(role: .user, text: "Where should we get coffee near the office, and is it going to rain?"), reply,
                                  Message(role: .user, text: "What time is it in Tokyo?"), clock,
                                  Message(role: .user, text: "Where's my dentist appointment?"), address])
    }

    /// `-echo.demoCards purchase`: asked which headphones to get, the agent's 'purchase' card
    /// (asked 2026-10-30): its pick and three others, made-up products with made-up prices, their
    /// pictures drawn on the phone (`ProductImages.demo`), never fetched. As plugin 1.14.0 sends it
    /// (2026-10-31): the pick in stock and the earbuds out of stock, as their pages said, and the
    /// Studio Pro with no picture of its own, so its listing's (`LinkPreviews.demo`) stands in.
    private func seedPurchaseDemo() {
        let json = #"""
        {"cards": [{"type": "purchase", "title": "Noise-cancelling headphones under $300",
          "note": "Prices checked today at each store; they change.",
          "items": [
            {"name": "Aurora Q5", "brand": "Northwind Audio", "price": 279, "was_price": 349, "currency": "USD", "rating": 4.7, "reviews": 12480,
             "retailer": "Best Buy", "url": "https://www.example.com/aurora-q5", "image": "https://images.example.com/aurora-q5.jpg",
             "availability": "in_stock", "checked": "2026-10-31T15:42:00-04:00",
             "pick": "Best overall", "why": "The quietest of the four on planes and trains, with a 30-hour battery and a fit that stays comfortable all day.",
             "pros": ["Class-leading noise cancelling", "30-hour battery; 5 minutes gives 3 hours", "Light, soft ear cushions"],
             "cons": ["The case is bulky", "No wired USB-C audio"],
             "specs": {"Battery": "30 h", "Weight": "254 g", "Bluetooth": "5.3, multipoint", "Charging": "USB-C"}},
            {"name": "Tidal Air 3", "brand": "Harbor Sound", "price": "$199.99", "rating": "4.5/5", "reviews": "8,312", "retailer": "Amazon",
             "url": "https://www.example.com/tidal-air-3", "image": "https://images.example.com/tidal-air-3.jpg", "badge": "Best value",
             "why": "Most of the Aurora's quiet for $80 less, and it folds flat.",
             "pros": ["Strong noise cancelling for the price", "Folds flat into a slim case"], "cons": ["Tinny calls outdoors", "Plastic hinges"],
             "specs": {"Battery": "40 h", "Weight": "238 g"}},
            {"name": "Studio Pro ANC", "brand": "Meridian", "price": 299, "rating": 4.4, "reviews": "2.1k", "retailer": "Target",
             "url": "https://www.example.com/studio-pro-anc", "badge": "Best sound",
             "why": "The richest sound here, with a little less hush on a plane.",
             "pros": ["Detailed, warm sound", "Replaceable ear pads"], "cons": ["Heaviest of the four", "22-hour battery"],
             "specs": {"Battery": "22 h", "Weight": "312 g", "Codecs": "AAC, LDAC"}},
            {"name": "Drift ANC Earbuds", "brand": "Kestrel", "price": 129, "was_price": 159, "rating": 4.3, "reviews": 5402, "retailer": "Walmart",
             "url": "https://www.example.com/drift-anc-earbuds", "image": "https://images.example.com/drift-buds.jpg", "badge": "Budget pick",
             "availability": "out_of_stock",
             "why": "Earbuds, if over-ears are too warm: good cancelling for the size.",
             "pros": ["Small, light case", "Good fit with three tip sizes"], "cons": ["8-hour battery per charge"],
             "specs": {"Battery": "8 h (32 h with case)", "Water": "IPX4"}}]}]}
        """#
        let args = try? JSONValue.parse(Data(json.utf8))
        var reply = Message(role: .assistant, text: "The Aurora Q5 is the one to get: the best noise cancelling under $300, and it's $70 off at Best Buy right now.")
        reply.tools = [ToolActivity(name: ReplyCards.tool, preview: "purchase", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
        reply.cards = ReplyCards.parse(args)
        for card in reply.cards ?? [] { CardAnswers.shared.forget(card.key) }   // its chips again, each time
        replaceForDemo(messages: [Message(role: .user, text: "Which noise-cancelling headphones should I buy? Under $300."), reply])
    }

    /// `-echo.demoCards pricecheck`: one product at six stores, as Watcher's price check sends it
    /// (2026-11-10): shown by store, the pick first (`PurchaseCard.Shown.byStore`). Made-up links.
    private func seedPriceCheckDemo() {
        let json = #"""
        {"cards": [{"type": "purchase", "title": "Shark Navigator NV360", "note": "Prices checked today at 2:29 PM; they change.", "usual_price": 199.99,
          "items": [
            {"name": "Shark Navigator Lift-Away Deluxe NV360", "brand": "Shark", "price": 148.90, "was_price": 219.99, "currency": "USD",
             "retailer": "Walmart", "url": "https://www.example.com/walmart-nv360", "availability": "in_stock", "pick": true,
             "why": "The cheapest new one from a big store, sold and shipped by Walmart. The two eBay listings are cheaper but come from individual sellers.",
             "pros": ["Free shipping", "Easy returns"], "specs": {"Seller": "Walmart", "Condition": "New"}},
            {"name": "Shark NV360 Navigator", "price": 107.99, "retailer": "eBay", "badge": "Marketplace", "url": "https://www.example.com/ebay-nv360-1"},
            {"name": "Shark NV360 upright, new", "price": 130, "rating": 5, "reviews": 4260, "retailer": "eBay", "badge": "Marketplace",
             "url": "https://www.example.com/ebay-nv360-2"},
            {"name": "Shark Navigator Lift-Away Deluxe NV360", "price": 149.99, "was_price": 199.99, "retailer": "Amazon", "url": "https://www.example.com/amazon-nv360"},
            {"name": "Shark Navigator Lift-Away Deluxe NV360", "price": 149.99, "was_price": 199.99, "retailer": "Kohl's", "url": "https://www.example.com/kohls-nv360"},
            {"name": "Shark Navigator Lift-Away Deluxe NV360", "price": 149.99, "was_price": 199.99, "retailer": "SharkNinja", "url": "https://www.example.com/shark-nv360"}]}]}
        """#
        let args = try? JSONValue.parse(Data(json.utf8))
        var reply = Message(role: .assistant, text: "Walmart has it new for $148.90, $71 off.")
        reply.tools = [ToolActivity(name: ReplyCards.tool, preview: "purchase", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
        reply.cards = ReplyCards.parse(args)
        for card in reply.cards ?? [] { CardAnswers.shared.forget(card.key) }
        replaceForDemo(messages: [Message(role: .user, text: "Find the best price on a Shark Navigator NV360."), reply])
    }

    /// `-echo.demoCards home|reminder|compare|score` (asked 2026-10-30): the house downstairs, with
    /// lights on, the thermostat, the garage and the front door; a timer, a reminder and a weekly
    /// message; two comparisons, of two things and of three; a game over, the next one, and one
    /// being played. Made-up devices and ids; real teams' names and colours, made-up scores.
    private func seedMoreCardsDemo(_ kind: String) {
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        let calendar = Calendar.current
        func at(_ date: Date?) -> String { iso.string(from: date ?? .now) }
        func card(_ json: String, _ preview: String) -> (args: JSONValue?, preview: String) { (try? JSONValue.parse(Data(json.utf8)), preview) }
        func reply(_ text: String, _ made: (args: JSONValue?, preview: String)) -> Message {
            var reply = Message(role: .assistant, text: text)
            reply.tools = [ToolActivity(name: ReplyCards.tool, preview: made.preview, status: .completed, args: ToolActivity.args(ReplyCards.tool, made.args))]
            reply.cards = ReplyCards.parse(made.args)
            for card in reply.cards ?? [] { CardAnswers.shared.forget(card.key) }   // its buttons again, each time
            return reply
        }
        var messages: [Message] = []
        switch kind {
        case "home":
            let home = card(#"""
            {"cards": [{"type": "home", "title": "Downstairs", "devices": [
              {"name": "Kitchen lights", "area": "Kitchen", "kind": "light", "state": "on", "brightness": 204, "entity": "light.kitchen"},
              {"name": "Porch light", "area": "Outside", "kind": "light", "state": "on", "brightness": 100, "entity": "light.porch"},
              {"name": "Reading lamp", "area": "Living room", "state": "off", "entity": "light.reading_lamp"},
              {"name": "Thermostat", "area": "Hall", "kind": "climate", "state": "heat", "temperature": 67, "target": 70, "unit": "°F", "entity": "climate.downstairs"},
              {"name": "Garage door", "kind": "cover", "state": "closed", "entity": "cover.garage_door"},
              {"name": "Front door", "kind": "lock", "state": "locked", "entity": "lock.front_door"},
              {"name": "Basement humidity", "kind": "sensor", "state": "48", "unit": "%", "entity": "sensor.basement_humidity"}]}]}
            """#, "home")
            messages = [Message(role: .user, text: "Is everything shut downstairs? And set the house to 70."),
                        reply("The garage is closed and the front door is locked. The kitchen and porch lights are still on, and the thermostat is at 70°.", home)]
        case "homekit":
            // Apple Home's, as phone_home_list gives them.
            let home = card(#"""
            {"cards": [{"type": "home", "title": "Office and kitchen", "devices": [
              {"name": "Ceiling Light", "area": "Office", "kind": "light", "state": "on", "brightness": 80, "entity": "homekit:light:L1"},
              {"name": "Desk Lamp", "area": "Office", "kind": "light", "state": "off", "brightness": 40, "entity": "homekit:light:L2"},
              {"name": "Pendant", "area": "Kitchen", "kind": "light", "state": "on", "brightness": 100, "entity": "homekit:light:L3"},
              {"name": "Thermostat", "area": "Hall", "kind": "climate", "state": "heat", "temperature": 69, "target": 70, "unit": "°F", "entity": "homekit:thermostat:T1"},
              {"name": "Garage Door", "area": "Garage", "kind": "cover", "state": "closed", "entity": "homekit:garage:G1"},
              {"name": "Front Door", "area": "Entry", "kind": "lock", "state": "locked", "entity": "homekit:lock:K1"}]}]}
            """#, "home")
            messages = [Message(role: .user, text: "What's on in the office and kitchen?"),
                        reply("The office ceiling light and the kitchen pendant are on, the house is heating to 70°, and the garage and front door are shut.", home)]
        case "reminder":
            let monday = calendar.nextDate(after: .now, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime)
            let vet = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: 1, to: .now) ?? .now)
            let made = card("""
            {"cards": [
              {"type": "reminder", "kind": "timer", "title": "Pasta", "at": "\(at(Date.now.addingTimeInterval(19 * 60 + 42)))", "duration": "20 min", "where": "A timer on this iPhone", "id": "7C1E2A40-0000-4000-8000-000000000001"},
              {"type": "reminder", "kind": "timer", "title": "Tea", "at": "\(at(Date.now.addingTimeInterval(-90)))", "duration": "4 min", "where": "A timer on this iPhone", "id": "7C1E2A40-0000-4000-8000-000000000002"},
              {"type": "reminder", "title": "Call the vet about Pepper's shots", "at": "\(at(vet))", "where": "Reminders", "id": "x-apple-reminder://4F2A"},
              {"type": "reminder", "kind": "schedule", "title": "Send the weekly report", "at": "\(at(monday))", "repeat": "Every Monday at 9 AM", "where": "Hermes", "id": "cron_7f3a"}]}
            """, "reminder")
            messages = [Message(role: .user, text: "Set a timer for 20 minutes for the pasta, remind me to call the vet tomorrow at 10, and every Monday at 9 remind me to send the weekly report."),
                        reply("Done: the pasta timer is running, the vet is on your Reminders for tomorrow, and I'll message you every Monday at 9.", made)]
        case "compare":
            let two = card(#"""
            {"cards": [{"type": "compare", "title": "A first language to learn", "options": [
                {"name": "Python", "pros": ["Reads almost like English", "Data, scripts and AI all use it"], "cons": ["Slower for games and apps"]},
                {"name": "JavaScript", "pros": ["Runs in every browser", "See results on a page at once"], "cons": ["Quirks that trip beginners"]}],
              "rows": [{"criterion": "Learning curve", "values": ["Gentle", "Moderate"], "best": 0},
                       {"criterion": "First project", "values": ["A script that renames files", "A web page with a button"]},
                       {"criterion": "Jobs", "values": ["Data, back end, AI", "Web, front and back end"]},
                       {"criterion": "Setup", "values": ["One install", "Nothing: a browser"], "best": 1}],
              "verdict": "For you: Python, mostly for the gentler start", "pick": 0}]}
            """#, "compare")
            let three = card(#"""
            {"cards": [{"type": "compare", "title": "A week in March", "options": ["Lisbon", "Porto", "Madeira"],
              "rows": [{"criterion": "Weather", "values": ["17°, some rain", "15°, wetter", "19°, mild"], "best": 2},
                       {"criterion": "Getting there", "values": ["Direct flights", "One stop", "One stop"], "best": 0},
                       {"criterion": "Walking", "values": ["Hilly, trams", "Hilly, compact", "Levadas, hikes"]},
                       {"criterion": "Food", "values": ["Pastéis, seafood", "Francesinha, port", "Espetada, fish"]}],
              "verdict": "For a slow week of walks: Madeira; for a city: Lisbon", "pick": 2}]}
            """#, "compare")
            messages = [Message(role: .user, text: "Which is better for a beginner, Python or JavaScript?"),
                        reply("Python: you'll get something working sooner, and it goes further if you like data.", two),
                        Message(role: .user, text: "And for a week in March: Lisbon, Porto or Madeira?"),
                        reply("Madeira, if you want walks in mild weather; Lisbon if you'd rather have a city.", three)]
        default:
            let tomorrow = calendar.date(bySettingHour: 19, minute: 30, second: 0, of: calendar.date(byAdding: .day, value: 1, to: .now) ?? .now)
            let games = card("""
            {"cards": [{"type": "score", "games": [
              {"league": "NBA", "status": "final", "start": "\(at(Date.now.addingTimeInterval(-86_400)))", "venue": "Kia Center, Orlando",
               "home": {"name": "Orlando Magic", "short": "ORL", "color": "#0077C0", "score": 112, "record": "5-2"},
               "away": {"name": "Boston Celtics", "short": "BOS", "color": "#007A33", "score": 104, "record": "4-3"}},
              {"league": "NBA", "status": "upcoming", "start": "\(at(tomorrow))", "venue": "Kaseya Center, Miami", "broadcast": "FanDuel SN",
               "home": {"name": "Miami Heat", "short": "MIA", "color": "#98002E", "record": "3-4"},
               "away": {"name": "Orlando Magic", "short": "ORL", "color": "#0077C0", "record": "5-2"}}]}]}
            """, "score")
            let live = card(#"""
            {"cards": [{"type": "score", "games": [
              {"league": "NHL", "status": "live", "period": "2nd", "clock": "8:41", "venue": "Amalie Arena, Tampa", "broadcast": "ESPN+",
               "home": {"name": "Tampa Bay Lightning", "short": "TBL", "color": "#002868", "score": 2},
               "away": {"name": "Florida Panthers", "short": "FLA", "color": "#C8102E", "score": 1}}]}]}
            """#, "score")
            messages = [Message(role: .user, text: "Did the Magic win? And when's the next game?"),
                        reply("They did, 112–104 over Boston. Next is tomorrow night at Miami.", games),
                        Message(role: .user, text: "How's the Lightning game going?"),
                        reply("Tampa leads Florida 2–1, halfway through the second.", live)]
        }
        replaceForDemo(messages: messages)
    }

    /// `-echo.demoCards recipe|delivery|flight|show|conversion|stock` (asked 2026-10-31): a pasta
    /// for four; a package on its way and one delivered; a delayed flight, then a trip of two; three
    /// titles to watch; miles, dollars and an oven's heat; a share and a few more. All made up:
    /// made-up dishes, tracking numbers, airlines, titles and companies (real airports), pictures
    /// drawn on the phone (`ProductImages.demo`), never fetched.
    private func seedNewestCardsDemo(_ kind: String) {
        let calendar = Calendar.current
        func at(_ date: Date?, _ zone: String? = nil) -> String {
            let iso = ISO8601DateFormatter()
            iso.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
            return iso.string(from: date ?? .now)
        }
        func day(_ offset: Int, hour: Int, minute: Int = 0, in zone: String? = nil) -> Date {
            var cal = calendar
            cal.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
            let start = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: .now)) ?? .now
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
        }
        func reply(_ text: String, _ json: String, _ preview: String) -> Message {
            let args = try? JSONValue.parse(Data(json.utf8))
            var reply = Message(role: .assistant, text: text)
            reply.tools = [ToolActivity(name: ReplyCards.tool, preview: preview, status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
            reply.cards = ReplyCards.parse(args)
            for card in reply.cards ?? [] {
                CardAnswers.shared.forget(card.key)   // its chips again, each time
                CardAnswers.shared.setTicks(card.key, [])
            }
            return reply
        }
        var messages: [Message] = []
        switch kind {
        case "recipe":
            let pasta = #"""
            {"cards": [{"type": "recipe", "title": "Tomato and Basil Spaghetti", "source": "Redde Kitchen",
              "summary": "A weeknight pasta with a quick garlicky tomato sauce.",
              "url": "https://www.example.com/recipes/tomato-basil-spaghetti",
              "image": "https://images.example.com/recipes/tomato-basil-spaghetti.jpg",
              "prep": 10, "cook": "20 min", "servings": 4,
              "ingredients": ["12 oz spaghetti", "2 tbsp olive oil", "4 cloves garlic, thinly sliced", "28 oz canned whole tomatoes",
                              "½ tsp red pepper flakes", "1 tsp salt", "1 cup fresh basil leaves", "¼ cup grated Parmesan", "Black pepper, to taste"],
              "steps": ["Bring a large pot of salted water to a boil and cook the spaghetti until just shy of al dente.",
                        "Meanwhile, warm the oil in a wide pan and cook the garlic and pepper flakes until fragrant, about 1 minute.",
                        "Crush the tomatoes into the pan by hand, add the salt and simmer for 12 minutes.",
                        "Toss the drained pasta in the sauce with a splash of its water until glossy.",
                        "Tear in the basil, finish with the Parmesan and black pepper, and serve."]}]}
            """#
            messages = [Message(role: .user, text: "Give me an easy pasta for four tonight."),
                        reply("Here's a quick tomato and basil spaghetti: about 30 minutes, start to finish.", pasta, "recipe")]
        case "delivery":
            let coming = """
            {"cards": [{"type": "delivery", "title": "Aurora Q5 headphones", "from": "Northwind Audio", "carrier": "UPS",
              "tracking": "1ZDEMO0000000001", "status": "In transit", "expected": "\(at(day(2, hour: 0)).prefix(10))", "window": "By 8 PM",
              "events": [{"text": "Arrived at facility", "place": "Orlando, FL", "at": "\(at(day(0, hour: 6, minute: 12)))"},
                         {"text": "Departed facility", "place": "Atlanta, GA", "at": "\(at(day(-1, hour: 21, minute: 40)))"},
                         {"text": "Shipped", "place": "Memphis, TN", "at": "\(at(day(-2, hour: 15, minute: 5)))"},
                         {"text": "Label created", "at": "\(at(day(-3, hour: 10, minute: 30)))"}]}]}
            """
            let came = """
            {"cards": [{"type": "delivery", "title": "A Field Guide to Clouds", "from": "Harbor Books", "carrier": "USPS",
              "tracking": "DEMO00000000000002", "status": "Delivered", "delivered": "\(at(day(-1, hour: 14, minute: 14)))",
              "last": {"text": "Delivered, front door", "place": "Orlando, FL", "at": "\(at(day(-1, hour: 14, minute: 14)))"}}]}
            """
            messages = [Message(role: .user, text: "Where are my headphones?"),
                        reply("They're on the way: in Orlando this morning, and due \(day(2, hour: 12).formatted(.dateTime.weekday(.wide))) by 8 PM.", coming, "delivery"),
                        Message(role: .user, text: "And the book?"),
                        reply("It came yesterday afternoon: left at the front door.", came, "delivery")]
        case "flight":
            let leave = day(1, hour: 10, minute: 35, in: "Europe/Lisbon"), late = leave.addingTimeInterval(45 * 60)
            let land = leave.addingTimeInterval(7 * 3600 + 45 * 60), landLate = land.addingTimeInterval(45 * 60)
            let delayed = """
            {"cards": [{"type": "flight", "airline": "Northwind Air", "number": "NW238", "status": "Delayed", "seat": "23A", "aircraft": "Airbus A330neo",
              "from": {"code": "LIS", "city": "Lisbon", "name": "Humberto Delgado Airport", "terminal": "1", "gate": "14",
                       "time": "\(at(leave, "Europe/Lisbon"))", "new_time": "\(at(late, "Europe/Lisbon"))"},
              "to": {"code": "JFK", "city": "New York", "name": "John F. Kennedy International Airport", "terminal": "4",
                     "time": "\(at(land, "America/New_York"))", "new_time": "\(at(landLate, "America/New_York"))"}}]}
            """
            let first = day(5, hour: 8, minute: 5, in: "Europe/Lisbon"), firstLands = first.addingTimeInterval(8 * 3600)
            let second = firstLands.addingTimeInterval(2 * 3600 + 10 * 60), secondLands = second.addingTimeInterval(4 * 3600 + 30 * 60)
            let trip = """
            {"cards": [{"type": "flight", "title": "Lisbon to Denver", "confirmation": "DEMO42", "legs": [
              {"airline": "Northwind Air", "number": "NW 102", "status": "On time", "seat": "14C",
               "from": {"code": "LIS", "city": "Lisbon", "name": "Humberto Delgado Airport", "terminal": "1", "time": "\(at(first, "Europe/Lisbon"))"},
               "to": {"code": "EWR", "city": "Newark", "name": "Newark Liberty International Airport", "terminal": "B", "time": "\(at(firstLands, "America/New_York"))"}},
              {"airline": "Northwind Air", "number": "NW 1517", "status": "Scheduled", "seat": "8F",
               "from": {"code": "EWR", "city": "Newark", "name": "Newark Liberty International Airport", "terminal": "C", "time": "\(at(second, "America/New_York"))"},
               "to": {"code": "DEN", "city": "Denver", "name": "Denver International Airport", "time": "\(at(secondLands, "America/Denver"))"}}]}]}
            """
            messages = [Message(role: .user, text: "Is my flight tomorrow on time?"),
                        reply("It's 45 minutes late: now leaving at 11:20 from gate 14, landing in New York at 2:05 PM.", delayed, "flight"),
                        Message(role: .user, text: "And the trip to Denver next week?"),
                        reply("Both flights are on schedule, with a little over two hours in Newark.", trip, "flight")]
        case "show":
            let picks = #"""
            {"cards": [{"type": "show", "title": "Something like what you liked", "items": [
              {"title": "The Quiet Floor", "year": "2022", "format": "series", "seasons": 2, "pick": true,
               "poster": "https://images.example.com/posters/the-quiet-floor.jpg", "genres": ["Drama", "Mystery", "Sci-Fi"],
               "ratings": [{"source": "Critics", "value": "96%"}, {"source": "Audience", "value": "8.6/10"}],
               "overview": "Office workers whose memories are split between work and home start to wonder what the other half of them is doing.",
               "creator": "Jo Marlow", "cast": ["Ana Reyes", "Tom Okafor"], "watch": ["StreamBox", "Northwind+"],
               "trailer": "https://www.example.com/the-quiet-floor/trailer", "url": "https://www.example.com/the-quiet-floor"},
              {"title": "Paper Moons", "year": 2019, "format": "film", "runtime": 118, "poster": "https://images.example.com/posters/paper-moons.jpg",
               "genres": ["Drama"], "ratings": {"Critics": "91%"}, "overview": "A night-shift radio host takes one call that changes three lives.",
               "director": "Lea Brandt", "watch": ["Harbor TV"], "url": "https://www.example.com/paper-moons"},
              {"title": "Northbound", "year": "2021–2023", "format": "series", "seasons": 3, "poster": "https://images.example.com/posters/northbound.jpg",
               "genres": "Thriller, Drama", "rating": "8.1/10", "overview": "A ferry crew is stranded between two islands that don't appear on any map.",
               "watch": "StreamBox"}]}]}
            """#
            messages = [Message(role: .user, text: "I loved that show about the split office. What should I watch next?"),
                        reply("The Quiet Floor is the closest match; Paper Moons if you'd like a film tonight.", picks, "show")]
        case "conversion":
            let miles = #"{"cards": [{"type": "conversion", "amount": 5, "from": "mi", "to": "km"}]}"#
            let money = """
            {"cards": [{"type": "conversion", "amount": 100, "from": "USD", "to": "EUR", "rate": 0.9214, "as_of": "\(at(day(0, hour: 9)))", "source": "Demo rates"}]}
            """
            let oven = #"{"cards": [{"type": "conversion", "title": "Oven temperature", "amount": 350, "from": "°F", "to": "°C"}]}"#
            messages = [Message(role: .user, text: "How far is 5 miles in km?"),
                        reply("5 miles is about 8 kilometres.", miles, "conversion"),
                        Message(role: .user, text: "And what's $100 in euros?"),
                        reply("About €92, at this morning's rate.", money, "conversion"),
                        Message(role: .user, text: "My recipe says 350°F. What's that in Celsius?"),
                        reply("About 177°C; 180°C on most ovens.", oven, "conversion")]
        default:
            // A day of made-up prices: a gentle walk up, worked out the same each time.
            var price = 182.40, seed: UInt64 = 7
            var points: [Double] = []
            for _ in 0 ..< 78 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                price += (Double(seed >> 40) / Double(1 << 24) - 0.44) * 0.9
                points.append((price * 100).rounded() / 100)
            }
            let last = points.last ?? price
            let line = points.map { String($0) }.joined(separator: ", ")
            let one = """
            {"cards": [{"type": "stock", "symbol": "NWND", "name": "Northwind Systems", "exchange": "NASDAQ", "price": \(last), "currency": "USD",
              "change": \(((last - 182.40) * 100).rounded() / 100), "open": 182.90, "low": \(points.min() ?? last), "high": \(points.max() ?? last),
              "year_range": "141.22 - 205.10", "market_cap": "2.71T", "volume": "48.2M", "as_of": "\(at(day(0, hour: 16)))", "delayed": true,
              "market": "Closed", "points": [\(line)]}]}
            """
            let few = """
            {"cards": [{"type": "stock", "items": [
              {"symbol": "KSTR", "name": "Kestrel Labs", "price": "$64.18", "change": "-1.42", "percent": "-2.16%", "points": [65.6, 65.1, 64.9, 65.3, 64.6, 64.2, 64.18]},
              {"symbol": "HRBR", "name": "Harbor Energy", "price": 23.75, "change": 0.31, "points": [23.4, 23.5, 23.45, 23.6, 23.7, 23.75]},
              {"symbol": "MRDN", "name": "Meridian Foods", "price": 112.06, "percent": 0.0}],
              "note": "Prices as of the close."}]}
            """
            messages = [Message(role: .user, text: "How did Northwind do today?"),
                        reply("Up a little: Northwind closed higher on the day.", one, "stock"),
                        Message(role: .user, text: "And the other three I follow?"),
                        reply("Kestrel slipped about 2%; Harbor edged up and Meridian was flat.", few, "stock")]
        }
        replaceForDemo(messages: messages)
    }

    /// `-echo.demoApprovalCard <ask|coder|command|push|script|skill>`: an approval waiting, as Hermes sends
    /// one: Coder's change to Hermes's settings (the approval hook's words), a delete Hermes's own
    /// rule caught, a push the hook asks about, the agent's own script.
    func seedApprovalDemo(_ kind: String) {
        reset()
        let (asked, said, request): (String, String, ApprovalRequest) = switch kind {
        case "ask":   // Ask Me First: the agent wants to ask a bridge's agent (`AgentAsks`)
            ("Is the release branch ready to tag?", "Claude Code has the repo open; I'll ask it.\n@claude-code are the tests on the release branch passing, and is anything left uncommitted?",
             AgentAsks.request(asker: settings.headerTitle, asks: [("Claude Code", "@claude-code are the tests on the release branch passing, and is anything left uncommitted?")]))
        case "command": ("Clear out the old build folders.", "On it.", ApprovalRequest(
            id: "demo", command: "rm -rf ~/builds/2025-* && mkdir -p ~/builds/archive", description: "recursive delete",
            choices: ["once", "session", "always", "deny"]))
        case "push": ("Commit the README fix and push it.", "Committing and pushing.", ApprovalRequest(
            id: "demo", command: "<terminal> (plugin approval rule)",
            description: "Sol wants to run: cd ~/homelab-config && git add README.md && git commit -m \"Fix the backup steps\" && git push origin main",
            choices: ["once", "session", "always", "deny"]))
        case "script": ("Tidy the downloads folder by type.", "I'll sort them with a short script.", ApprovalRequest(
            id: "demo", command: "import shutil\nfrom pathlib import Path\nfor f in Path('~/Downloads').expanduser().iterdir():\n    if f.suffix == '.dmg':\n        f.unlink()\n    else:\n        shutil.move(f, f.parent / f.suffix.strip('.') / f.name)",
            description: "execute_code script execution. The script can spawn subprocesses or mutate files without passing through terminal command approval; approval is one-shot for this run.",
            choices: ["once", "deny"]))
        case "skill":   // the store screenshot: a fuller chat above the card, and Coder named in the headline
            ("Put it in.", "Putting it in now. Hermes restarts after, for about ten seconds.", ApprovalRequest(
                id: "demo", command: "<apply_claude_work> (plugin approval rule)",
                description: "Sol wants to put Claude's change in place to Hermes's own settings (Hermes restarts after, and rolls back if it isn't well). DELETES 1 file(s): skills/old-forecast/SKILL.md; adds 2: skills/weather/SKILL.md, skills/weather/lookup.py; edits 1: profiles/home/config.yaml. +86 −41 lines. Card c4f1a2.",
                choices: ["once", "session", "always", "deny"]))
        default: ("Add the weather skill to Home, and take out the old forecast one.", "Done in the copy and tried on the test Hermes. Putting it in now.", ApprovalRequest(
            id: "demo", command: "<apply_claude_work> (plugin approval rule)",
            description: "The claude bot wants to put Claude's change in place to Hermes's own settings (Hermes restarts after, and rolls back if it isn't well). DELETES 1 file(s): skills/old-forecast/SKILL.md; adds 2: skills/weather/SKILL.md, skills/weather/lookup.py; edits 1: profiles/home/config.yaml. +86 −41 lines. Card c4f1a2.",
            choices: ["once", "session", "always", "deny"]))
        }
        var earlier: [Message] = []
        if kind == "skill" {
            var fixed = Message(role: .assistant, text: "Coder rewrote Home's weather skill: it asks for the forecast by the hour now, in your units. "
                                + "It passed every check on the test Hermes, so it's ready to go in.")
            fixed.tools = [ToolActivity(name: "delegate_task", preview: "Coder: rewrite the weather skill", status: .completed),
                           ToolActivity(name: "terminal", preview: "hermes skills test weather", status: .completed)]
            earlier = [Message(role: .user, text: "Home keeps getting the forecast wrong. Can Coder fix its weather skill?"), fixed]
        }
        replaceForDemo(messages: earlier + [Message(role: .user, text: asked), Message(role: .assistant, text: said)])
        setInterruptForDemo(.approval(request))
    }

    /// `-echo.demoAsks`: cards the person answers with a tap, as an agent would ask with them
    /// (made-up people and places).
    func seedAsksDemo(more: Bool) {
        reset()
        func reply(_ text: String, _ json: String) -> Message {
            var m = Message(role: .assistant, text: text)
            let args = try? JSONValue.parse(Data(json.utf8))
            m.tools = [ToolActivity(name: ReplyCards.tool, preview: "cards", status: .completed, args: ToolActivity.args(ReplyCards.tool, args))]
            m.cards = ReplyCards.parse(args)
            return m
        }
        if more {
            var shown = [
                Message(role: .user, text: "Packing list for the beach next weekend"),
                reply("Warm days and a cool night, so a layer for the evening. Tick things off as you go.", #"""
                {"cards": [{"type": "checklist", "title": "Cocoa Beach weekend", "emoji": "🏖️", "subtitle": "Nov 7 – 8", "verb": "packed", "groups": [
                  {"name": "Clothes", "items": [{"text": "Swimsuits", "note": "×2", "done": true}, {"text": "A warm layer", "note": "64° at night"}, "Sandals"]},
                  {"name": "Beach", "items": [{"text": "Sunscreen", "note": "SPF 50", "done": true}, {"text": "Beach towels", "note": "×3"}, "Umbrella"]},
                  {"name": "Everything else", "items": [{"text": "Phone chargers", "done": true}, {"text": "Snacks for the drive", "note": "1 h 10 min"}]}]}]}
                """#),
            ]
            if !DevHooks.has("-echo.demoAsksListOnly") { shown += [
                Message(role: .user, text: "And book dinner for Saturday."),
                reply("A few details and I'll book it.", #"""
                {"cards": [{"type": "form", "title": "Dinner on Saturday", "action": "Book", "fields": [
                  {"label": "Time", "kind": "time", "value": "19:30"}, {"label": "People", "kind": "number", "value": "4", "required": true},
                  {"label": "Where", "kind": "choice", "options": ["Lakeside Grill", "The Boathouse", "Pine & Oak"]},
                  {"label": "Outside if warm", "kind": "toggle", "value": "yes"}, {"label": "Note for them", "kind": "text"}]}]}
                """#)] }
            replaceForDemo(messages: shown)
            return
        }
        // `-echo.demoPlan`: Plan For It, for a drive (2026-11-23).
        if DevHooks.has("-echo.demoPlan") {
            let friday = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 7, weekday: 6), matchingPolicy: .nextTime) ?? .now
            let iso = ISO8601DateFormatter.string(from: friday, timeZone: .current, formatOptions: [.withInternetDateTime])
            replaceForDemo(messages: [
                Message(role: .user, text: "We're driving to Montreal Friday"),
                reply("Here's what I can do for the drive. Tick what you want.", #"""
                {"cards": [{"type": "plan", "title": "Driving to Montreal · Friday", "actions": [
                  {"title": "Check the border and your car insurance", "why": "Crossing into Canada", "when": "now", "request": "Check what I need to drive into Canada, and whether my car insurance covers it", "picked": true},
                  {"title": "Weather on the route", "why": "I-87 and A-15", "when": "now", "request": "Look up the weather on the drive to Montreal on Friday", "picked": true},
                  {"title": "Leave-By alert", "why": "Traffic out of the city", "when": "\#(iso)", "request": "Tell me when to leave for Montreal, with traffic"},
                  {"title": "Packing list", "why": "Two nights, cold", "when": "now", "request": "Make me a packing list in Redde for two cold nights in Montreal"},
                  {"title": "Tell Robin when you leave", "why": "A text drafted", "when": "\#(iso)", "request": "Draft a text to Robin that we've left for Montreal"}]}]}
                """#)])
            return
        }
        // `-echo.demoAsksBooking`: a review of a text, then of a booking, its details as rows.
        if DevHooks.has("-echo.demoAsksBooking") {
            replaceForDemo(messages: [
                Message(role: .user, text: "Text Milo I'll be late for practice."),
                reply("Here's the text.", #"""
                {"cards": [{"type": "review", "title": "Message to Milo", "action": "Send", "note": "Sent from your number by Messages.",
                  "fields": [{"label": "To", "value": "Milo"}, {"label": "Message", "value": "Hi Milo! Running about 20 minutes late for practice. Start warm-ups without me?", "long": true}]}]}
                """#),
                Message(role: .user, text: "And book us a table at Lupa for Saturday."),
                reply("They have 7:30 by the window. I'll book it when you say.", #"""
                {"cards": [{"type": "review", "title": "Table at Lupa Trattoria", "action": "Book", "note": "Free to cancel until Friday noon.",
                  "fields": [{"label": "When", "value": "Sat, Nov 1 · 7:30 PM"}, {"label": "Party", "value": "4 people"},
                  {"label": "Where", "value": "Lupa Trattoria, 170 Thompson St"}, {"label": "Note for them", "value": "A table by the window if you can, and a high chair for the little one, please."}]}]}
                """#)])
            return
        }
        var shown = [
            Message(role: .user, text: "Tell Ana I'll be 20 minutes late to book club"),
            reply("Here's the email. Nothing goes until you tap Send.", #"""
            {"cards": [{"type": "review", "kind": "email", "title": "Email to send", "subtitle": "From your Gmail · as you", "action": "Send",
              "note": "Book club starts at 7:00 PM at Ana's place", "fields": [{"label": "To", "value": "Ana Okafor"},
              {"label": "Subject", "value": "Running a little late tonight"},
              {"label": "Body", "value": "Hi Ana,\n\nI'm running about 20 minutes behind, so start without me. I'll bring the lemon bars.\n\nSee you soon!"}]}]}
            """#),
        ]
        // `-echo.demoAsksReviewOnly`: the email alone.
        if !DevHooks.has("-echo.demoAsksReviewOnly") { shown += [
            Message(role: .user, text: "Where should we eat after?"),
            reply("Three close to Ana's, all open late:", #"""
            {"cards": [{"type": "choice", "title": "Dinner after book club", "options": [
              {"title": "Lupa Trattoria", "detail": "Italian · ★ 4.6 · 0.4 mi · $$"},
              {"title": "Sushi Ko", "detail": "Japanese · ★ 4.7 · 0.9 mi · $$$"},
              {"title": "Big Pickle Deli", "detail": "Sandwiches · ★ 4.4 · 0.2 mi · $"}]}]}
            """#)] }
        replaceForDemo(messages: shown)
    }

    /// `-echo.demoPage`: a reply with a page the agent made (`::preview`), drawn by its own script,
    /// with buttons that send the agent a message.
    func seedPageDemo() {
        reset()
        let html = """
        <!doctype html>
        <html><head><style>
          .card { display: inline-block; padding: 12px 14px; border: 1px solid var(--border); border-radius: 12px; background: var(--card); }
          h3 { margin: 0 0 2px; font-size: 15px; }
          p { margin: 0 0 10px; color: var(--muted-foreground); font-size: 13px; }
          .bars { display: flex; align-items: flex-end; gap: 6px; height: 72px; margin-bottom: 10px; }
          .bar { width: 22px; border-radius: 4px 4px 0 0; background: var(--accent); }
          button { font: inherit; font-size: 13px; padding: 6px 10px; margin-right: 6px; border-radius: 8px;
                   border: 1px solid var(--border); background: transparent; color: var(--foreground); }
        </style></head><body>
        <div class="card">
          <h3>Rain this week, Lisbon</h3>
          <p id="note">Millimetres a day</p>
          <div class="bars" id="bars"></div>
          <button data-hermes-send="Show Porto instead">Porto</button><button data-hermes-send="Show Faro instead">Faro</button>
        </div>
        <script>
          [2, 0, 5, 9, 3, 0, 1].forEach(function (mm) {
            var b = document.createElement('div'); b.className = 'bar'; b.style.height = (8 + mm * 7) + 'px';
            document.getElementById('bars').appendChild(b);
          });
          document.getElementById('note').textContent = 'Millimetres a day, drawn by the page';
        </script>
        </body></html>
        """
        var reply = Message(role: .assistant, text: "Here's the week's rain. Tap a city to see it there.")
        reply.attachments = [AgentPage.attachment(Attachment(kind: .text, filename: "rain.html", mimeType: "text/html", data: Data(html.utf8)),
                                                  from: "/home/hermes/pages/rain.html")]
        replaceForDemo(messages: [Message(role: .user, text: "Show me how much rain is coming this week."), reply])
    }

    /// Screenshot helper (`-echo.demoDesign`): a design the agent made, a ticket with a front and
    /// a back (`DesignCard`), and a picture written as a code block.
    func seedDesignDemo() {
        reset()
        let ticket = """
        <!doctype html><html><head><style>
          body { margin: 0; font-family: 'Avenir Next', -apple-system, sans-serif; }
          .ticket { width: 560px; height: 230px; border-radius: 18px; position: relative; overflow: hidden; margin-bottom: 16px; }
          .front { background: linear-gradient(135deg, #f7b733, #fc4a1a); color: #fff8e7; }
          .front h1 { position: absolute; left: 32px; top: 26px; margin: 0; font-size: 40px; letter-spacing: 1px; }
          .front .admit { position: absolute; left: 34px; bottom: 30px; font-size: 22px; font-weight: 700; letter-spacing: 6px; }
          .front .no { position: absolute; right: 30px; bottom: 30px; font: 600 16px ui-monospace, monospace; opacity: .85; }
          .stub { position: absolute; right: 120px; top: 0; bottom: 0; border-left: 3px dashed rgba(255,255,255,.6); }
          .back { background: #1d5fa8; }
          .back svg { width: 100%; height: 100%; }
        </style></head><body>
          <div class="ticket front"><h1>Adventure<br>Admission</h1><div class="stub"></div>
            <div class="admit">ADMIT ONE</div><div class="no">Nº 000417</div></div>
          <div class="ticket back"><svg viewBox="0 0 560 230">
            <g fill="rgba(255,255,255,.18)"><circle cx="60" cy="40" r="8"/><circle cx="90" cy="70" r="5"/><circle cx="470" cy="60" r="7"/></g>
            <g transform="translate(150 125)"><ellipse rx="70" ry="44" fill="#e8413c"/><path d="M60 0 L110 -36 L110 36 Z" fill="#e8413c"/>
              <path d="M-20 -40 Q 0 -78 30 -40 Z" fill="#f4f4f4"/><circle cx="-36" cy="-8" r="13" fill="#fff"/><circle cx="-40" cy="-8" r="6" fill="#111"/></g>
            <g transform="translate(400 105)"><path d="M0 -70 Q 46 -40 30 10 L-30 10 Q -46 -40 0 -70 Z" fill="#f4f4f4"/>
              <path d="M-26 10 Q -40 60 -48 80 M-10 10 Q -14 60 -18 86 M10 10 Q 14 60 18 86 M26 10 Q 40 60 48 80" stroke="#f4f4f4" stroke-width="9" fill="none" stroke-linecap="round"/>
              <rect x="-24" y="-24" width="14" height="20" rx="4" fill="#111"/><rect x="10" y="-24" width="14" height="20" rx="4" fill="#111"/></g>
          </svg></div>
        </body></html>
        """
        let badge = """
        ```svg
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 120"><rect width="240" height="120" rx="16" fill="#1d5fa8"/>
        <text x="120" y="70" font-family="Avenir Next, sans-serif" font-size="30" font-weight="700" fill="#fff8e7" text-anchor="middle">VIP · 417</text></svg>
        ```
        """
        var reply = Message(role: .assistant, text: "Here's your ticket: the sunset front, and the fish and squid on the back. Tap Flip to turn it over.\n\nAnd a badge to go with it:\n\n" + badge)
        reply.attachments = [AgentPage.attachment(Attachment(kind: .text, filename: "adventure-ticket.html", mimeType: "text/html", data: Data(ticket.utf8)),
                                                  from: "/home/hermes/designs/adventure-ticket.html")]
        replaceForDemo(messages: [Message(role: .user, text: "Make me an adventure admission ticket like the one I sent, with a fish and a squid on the back."), reply])
    }

    /// Screenshot helper (`-echo.demoLibrary`): a few local conversations so the list isn't empty.
    /// `savedFrom`: as this iPhone's copies of conversations on that Hermes server instead
    /// (`-echo.demoSaved`), which is what the list falls back to when the server can't be reached.
    func seedDemoLibrary(savedFrom server: UUID? = nil) {
        let samples: [(String, String, TimeInterval)] = [
            ("Plan the weekend hike", "Sunrise at Bear Peak works: 5:40 am start, back by 10. I've saved the route and packed-list reminder.", -3_600),
            ("Draft the landlord email", "Here's a firm but friendly draft about the heating; it references the lease clause and asks for a date.", -26_000),
            ("What did we decide about the deck?", "Composite boards, the mid-grey, and the contractor comes the week of the 21st.", -190_000),
            ("Lisbon trip ideas", "Three days: Alfama and the miradouros, a day in Sintra, and the LX Factory market on Sunday.", -600_000),
        ]
        // Idempotent: drop earlier copies so repeated launches don't stack duplicates.
        let titles = Set(samples.map(\.0))
        storeForDemo.summaries.filter { titles.contains($0.title) }.forEach { storeForDemo.delete(id: $0.id) }
        for (q, a, ago) in samples {
            let when = Date.now.addingTimeInterval(ago)
            var reply = Message(role: .assistant, text: a, createdAt: when.addingTimeInterval(4))
            reply.metrics = TurnMetrics(sentAt: when, firstTokenAt: when.addingTimeInterval(0.6), completedAt: when.addingTimeInterval(4), characters: a.count)
            storeForDemo.upsert(ConversationRecord(id: UUID(), title: q, createdAt: when, updatedAt: when.addingTimeInterval(4),
                                            transport: server == nil ? .chatCompletions : .hermesSessions,
                                            serverSessionID: server == nil ? nil : "demo_\(abs(q.hashValue))",
                                            messages: [Message(role: .user, text: q, createdAt: when), reply], serverID: server))
        }
    }
}
#endif
