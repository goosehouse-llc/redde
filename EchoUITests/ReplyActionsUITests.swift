import XCTest

/// Copying a reply says so, and a tool step opens onto what it returned. Taps are the point, so
/// these run in the app.
@MainActor
final class ReplyActionsUITests: XCTestCase {
    private func launchDemo() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // No draft left from an earlier run: one made the iPad's field tall.
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()
        return app
    }


    func testCopySaysSo() {
        let app = launchDemo()
        XCTAssertTrue(app.text(containing: "I've added a reminder").waitForExistence(timeout: 15), "The demo reply didn't appear")
        // The actions sit under a finished reply without being asked for.
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 3), "No actions under the reply")

        app.buttons["Copy reply"].tap()
        let toast = app.staticTexts["Copied"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3), "No toast after copying")
        let bottom = toast.frame.maxY   // read at once: the toast goes after a moment
        XCTAssertTrue(app.buttons["Copied"].exists, "The copy button didn't turn into a check")
        let composer = app.composerField
        XCTAssertLessThan(bottom, composer.frame.minY, "The toast sits under the composer")
    }

    /// While a reply is being worked on its thinking stays folded (2026-11-13: opening itself
    /// while live, it opened and shut over and over), and a tap opens it all the same; it stays
    /// as the person left it once the reply is done.
    func testThinkingStaysFoldedUntilTapped() {
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demoStream"] + XCUIApplication.straightToChat
        app.launch()
        let show = app.buttons["Show thinking"]
        XCTAssertTrue(show.waitForExistence(timeout: 20), "The thinking isn't folded while the reply is live")
        XCTAssertFalse(app.buttons["Hide thinking"].exists, "The thinking opened by itself")
        show.tap()
        XCTAssertTrue(app.buttons["Hide thinking"].waitForExistence(timeout: 3), "The tap didn't open the thinking")
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 30), "The demo reply never finished")
        XCTAssertTrue(app.buttons["Hide thinking"].exists, "It folded again by itself")
    }

    func testAToolStepOpensOntoWhatItReturned() {
        let app = launchDemo()
        let steps = app.buttons["Show tool steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 15), "No steps card on the demo reply")
        steps.tap()

        let step = app.buttons["Tool calendar, completed"]
        XCTAssertTrue(step.waitForExistence(timeout: 3), "The card didn't open onto its steps")
        XCTAssertFalse(app.text(containing: "Standup").exists, "A step's output is showing before it is opened")
        step.tap()
        XCTAssertTrue(app.text(containing: "Standup").waitForExistence(timeout: 3), "The step didn't open onto its output")
        XCTAssertTrue(app.buttons["Open full output"].exists)

        app.buttons["Open full output"].tap()
        XCTAssertTrue(app.navigationBars["calendar"].waitForExistence(timeout: 3), "The full output didn't open")
    }

    /// GitHub issue 46: a long-press on a reply's text selects the word under the finger where
    /// it stands, with the selection's menu; "Ask about this" puts it in the composer as a quote.
    func testALongPressSelectsInPlaceAndAsksAboutIt() {
        let app = launchDemo()
        let reply = app.text(containing: "I've added a reminder")
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "The demo reply didn't appear")
        reply.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.8)

        let ask = app.menuItems["Ask about this"].exists ? app.menuItems["Ask about this"] : app.buttons["Ask about this"]
        XCTAssertTrue(ask.waitForExistence(timeout: 3), "The long-press didn't select with the selection's menu")
        XCTAssertFalse(app.navigationBars["Select text"].exists, "It opened the sheet, not a selection in place")
        XCTAssertFalse(app.buttons["Make This a Routine…"].exists || app.buttons["Watch This…"].exists, "The reply's own menu came up instead")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "inline-selection"
        shot.lifetime = .keepAlways
        add(shot)
        // Let go with a tap elsewhere, and press again: the same, the reply drawn as before between.
        app.staticTexts["Redde"].firstMatch.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 3), "A tap elsewhere didn't let go of the selection")
        XCTAssertTrue(reply.waitForExistence(timeout: 3), "The reply wasn't drawn as before")
        reply.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).press(forDuration: 0.8)
        XCTAssertTrue(ask.waitForExistence(timeout: 3), "A second long-press didn't select")
        ask.tap()

        // The selection goes over the field as a quote (2026-11-11), not into it as Markdown.
        XCTAssertTrue(app.otherElements["quoteStrip"].waitForExistence(timeout: 5), "The selection wasn't quoted over the field")
        XCTAssertTrue(app.staticTexts["Quoting"].exists)
    }

    /// A long press on the person's own message (asked 2026-11-24): Make This a Routine, named from
    /// that message, which is the routine's request.
    func testAPromptBecomesARoutine() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // A Hermes chat (routines are Hermes's), on a port nothing answers.
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.clearDrafts", "-transport", "hermesSessions", "-gatewayURL", "http://127.0.0.1:9"]
            + XCUIApplication.straightToChat
        app.launch()
        let prompt = app.text(containing: "remind me to call the vet")
        XCTAssertTrue(prompt.waitForExistence(timeout: 15), "The demo prompt didn't appear")
        prompt.press(forDuration: 1.0)
        let item = app.buttons["Make This a Routine…"]
        XCTAssertTrue(item.waitForExistence(timeout: 3), "No Make This a Routine in the prompt's menu")
        item.tap()
        XCTAssertTrue(app.navigationBars["Make This a Routine"].waitForExistence(timeout: 5), "The routine sheet didn't open")
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "No name field")
        XCTAssertEqual(name.value as? String, "What's on my calendar tomorrow", "Not named from the prompt")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "prompt-routine"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Cancel"].tap()
        // A reply's More menu still has it, for that reply's request.
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 5), "No actions under the reply")
        let more = app.buttons.matching(identifier: "More").allElementsBoundByIndex
            .first { abs($0.frame.midY - app.buttons["Regenerate"].frame.midY) < 4 } ?? app.buttons["More"].firstMatch
        more.tap()
        XCTAssertTrue(app.buttons["Make This a Routine…"].waitForExistence(timeout: 3), "No Make This a Routine in the reply's menu")
    }

    /// Quote, from a reply's More menu: the reply goes over the field with whose it is, the end
    /// of the chat stays in sight, and the quote can be taken away again.
    func testQuotingAReply() {
        let app = launchDemo()
        XCTAssertTrue(app.text(containing: "I've added a reminder").waitForExistence(timeout: 15), "The demo reply didn't appear")
        // The reply's More, beside Regenerate (the header has a More of its own).
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 5), "No actions under the reply")
        let more = app.buttons.matching(identifier: "More").allElementsBoundByIndex
            .first { abs($0.frame.midY - app.buttons["Regenerate"].frame.midY) < 4 } ?? app.buttons["More"].firstMatch
        more.tap()
        let quote = app.buttons["Quote"]
        XCTAssertTrue(quote.waitForExistence(timeout: 3), "No Quote in the reply's menu")
        quote.tap()

        let strip = app.otherElements["quoteStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "The reply wasn't quoted over the field")
        XCTAssertTrue(app.staticTexts["Quoting Redde"].exists, "The quote doesn't say whose it is")
        sleep(1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "quoting-a-reply"
        shot.lifetime = .keepAlways
        add(shot)
        // The reply's actions, its last line, are still above the quote.
        let regenerate = app.buttons["Regenerate"]
        XCTAssertTrue(regenerate.exists && regenerate.frame.maxY <= strip.frame.minY + 1,
                      "The quote covered the end of the chat (\(regenerate.frame) vs \(strip.frame))")

        // With the keyboard up: one tap takes the quote away and leaves the keyboard as it was.
        app.buttons["Remove quote"].tap()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 3), "Remove quote didn't take it away")
        XCTAssertEqual(app.keyboards.count, 1, "Removing the quote put the keyboard away")
    }

    /// A message that quotes a reply shows the quote over its bubble; a tap brings the reply it
    /// came from back on screen.
    func testTappingAQuoteShowsWhereItCameFrom() {
        let app = XCUIApplication()
        // Far: the reply quoted is off screen even on an iPad, which held the whole demo.
        app.launchArguments = ["-echo.demo", "-echo.demoQuote", "-echo.demoQuoteFar"] + XCUIApplication.straightToChat
        app.launch()
        let quote = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quoting: ")).firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 15), "The quoting message has no quote over it")
        XCTAssertTrue(app.text(containing: "Can the vet call wait until Friday?").exists, "The words under the quote aren't in the bubble")
        XCTAssertFalse(app.text(containing: "> Tomorrow").exists, "The quote shows as Markdown")
        let source = app.text(containing: "I've added a reminder to call the vet")
        XCTAssertFalse(source.isHittable, "The quoted reply was on screen already: nothing to show")
        quote.tap()
        let shown = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: source)
        wait(for: [shown], timeout: 5)
    }

    /// The selection's handles move it, as in Notes: the end handle dragged along takes in more.
    func testDraggingAHandleGrowsTheSelection() {
        let app = launchDemo()
        let reply = app.text(containing: "I've added a reminder")
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "The demo reply didn't appear")
        reply.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.8)
        let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@", "inline-selection|")).firstMatch
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "The long-press didn't select in place")
        func state() -> (length: Int, end: CGPoint) {
            let parts = selection.identifier.split(separator: "|").compactMap { Int($0) }
            return (parts[0], CGPoint(x: parts[1], y: parts[2]))
        }
        let before = state()
        let first = XCTAttachment(screenshot: app.screenshot())
        first.name = "selected \(before.length) end \(Int(before.end.x)),\(Int(before.end.y))"
        first.lifetime = .keepAlways
        add(first)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let handle = origin.withOffset(CGVector(dx: before.end.x, dy: before.end.y + 4))
        // Along the line and down one, within the window (on the iPad the reply starts past the sidebar).
        let width = app.windows.firstMatch.frame.width
        handle.press(forDuration: 0.15, thenDragTo: origin.withOffset(CGVector(dx: min(before.end.x + 140, width - 30), dy: before.end.y + 34)))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "handle-dragged"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(selection.waitForExistence(timeout: 2), "The selection ended when its handle was dragged")
        let after = state()
        XCTAssertGreaterThan(after.length, before.length, "Dragging the end handle didn't take in more text (\(before.length) → \(after.length))")
    }

    /// A table's cells select too, and a press on a code value takes all of it (2026-12-10: on
    /// the iPad a token in a table couldn't be selected to copy).
    func testATableCellAndACodeValueSelect() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()
        // Every cell is a text view; the one with a selection says how long it is.
        let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                                           "inline-selection|", "inline-selection|0|")).firstMatch
        func selected() -> Int? { selection.identifier.split(separator: "|").compactMap { Int($0) }.first }

        let cell = app.staticTexts["Quartz"]
        XCTAssertTrue(cell.waitForExistence(timeout: 15), "The demo's table didn't appear")
        cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.8)
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "A long-press on a table cell didn't select")
        XCTAssertEqual(selected(), "Quartz".count, "The cell's word wasn't what was selected")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "table-cell-selected"
        shot.lifetime = .keepAlways
        add(shot)

        app.staticTexts["Redde"].firstMatch.tap()
        XCTAssertTrue(selection.waitForNonExistence(timeout: 3), "A tap elsewhere didn't let go of the cell")
        // "Cabinets ordered (`ETA 09-22`)": on the code, the whole of it, not "09".
        let item = app.text(containing: "Cabinets ordered")
        XCTAssertTrue(item.waitForExistence(timeout: 3), "The reply wasn't drawn as before")
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).press(forDuration: 0.8)
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "A long-press on a code value didn't select")
        XCTAssertEqual(selected(), "ETA 09-22".count, "The code value wasn't selected whole")
    }

    /// The token in a connection's table, in the Code theme after dark and in landscape, as on
    /// his iPad (2026-12-10): a press takes all of it, ready to copy.
    func testATokenInATableSelectsWhole() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoTable", "-echo.clearDrafts",
                               "-theme", "claudeCode", "-appearance", "dark", "-chatFont", "newYork", "-chatTextSize", "1"] + XCUIApplication.straightToChat
        // Turned on its side: the press's point came in the screen's upright space, so on his
        // iPad in landscape it fell outside every text and nothing was selected.
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                                           "inline-selection|", "inline-selection|0|")).firstMatch
        let token = app.text(containing: "Q7xJ2mWk")
        XCTAssertTrue(token.waitForExistence(timeout: 15), "The table's reply didn't appear")
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "token-table"
        before.lifetime = .keepAlways
        add(before)
        token.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).press(forDuration: 0.8)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "token-pressed"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "A long-press on the token didn't select")
        XCTAssertEqual(selection.identifier.split(separator: "|").compactMap { Int($0) }.first,
                       "Q7xJ2mWk_9pLs4Rt0VbNc-8YhDf3GzKe1AuTo5Wq".count, "The token wasn't selected whole")
    }

    /// With Chat text size set larger, the selected text stays the reply's size (2026-11-13: it
    /// shrank to the system's size, and on the iPad the press then missed the text altogether).
    func testSelectingKeepsTheChatsTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-chatTextSize", "2"] + XCUIApplication.straightToChat
        app.launch()
        let reply = app.text(containing: "I've added a reminder")
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "The demo reply didn't appear")
        let drawn = reply.frame
        reply.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).press(forDuration: 0.8)
        let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@", "inline-selection|")).firstMatch
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "A press low on the reply didn't select in place")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "selected-at-largest"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertGreaterThan(selection.frame.height, drawn.height * 0.9,
                             "The selected text shrank: \(Int(drawn.height)) → \(Int(selection.frame.height)) points tall")
    }

    /// The reply's menu is on its ··· button now, "Select text" (the whole reply in a sheet) with it.
    func testTheMoreButtonStillHasTheRepliesMenu() {
        let app = launchDemo()
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 15), "No actions under the reply")
        // The reply's, not the header's.
        app.buttons.matching(NSPredicate(format: "label == %@", "More")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["Select text"].waitForExistence(timeout: 3), "No Select text in the ··· menu")
        app.buttons["Select text"].tap()
        XCTAssertTrue(app.navigationBars["Select text"].waitForExistence(timeout: 5), "The selectable copy didn't open")
    }

    /// A double-tap on a reply brings up the reactions; one picked shows under it.
    func testADoubleTapReacts() {
        let app = launchDemo()
        let reply = app.text(containing: "I've added a reminder")
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "The demo reply didn't appear")
        reply.doubleTap()
        let thumbs = app.buttons["React 👍"]
        XCTAssertTrue(thumbs.waitForExistence(timeout: 3), "The double-tap didn't bring up the reactions")
        thumbs.tap()
        XCTAssertTrue(app.buttons["You reacted 👍. Remove"].waitForExistence(timeout: 3), "The reaction doesn't show under the reply")
    }

    /// A suggested reply's hold menu turns them off (they weren't good, 11-13); Settings › Writing
    /// shows it off, and turns them back on.
    func testSuggestedRepliesTurnOffFromTheirMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoQuote", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()
        let chip = app.buttons["What time works best?"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15), "No suggested replies")
        chip.press(forDuration: 1.0)
        let off = app.buttons["Turn Off Suggested Replies"]
        XCTAssertTrue(off.waitForExistence(timeout: 5), "No way to turn them off in a suggestion's menu")
        off.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 3), "The suggestions stayed")

        app.terminate()
        app.launchArguments = ["-echo.screen", "settings"] + XCUIApplication.straightToChat
        app.launch()
        let writing = app.buttons["Replies & Writing"].firstMatch
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 15)
        for _ in 0 ..< 12 where !(writing.exists && writing.isHittable) { app.swipeUp() }
        XCTAssertTrue(writing.exists, "No Replies & Writing in Settings")
        writing.tap()
        let toggle = app.switches["Suggest Replies"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No Suggest Replies in Replies & Writing")
        XCTAssertEqual(toggle.value as? String, "0", "Settings doesn't show them off")
        // Back on, as the next run expects.
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1", "Settings didn't turn them back on")
    }

    /// What the agent wrote between its tool calls shows in the chat's reply, not only in the steps
    /// fold (11-13: the fold is voice mode's alone).
    func testWorkingTextShowsInTheReply() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoNotes", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()
        XCTAssertTrue(app.text(containing: "I've added a reminder").waitForExistence(timeout: 15), "The demo reply didn't appear")
        let note = app.text(containing: "Let me check the vet's hours")
        XCTAssertTrue(note.exists, "The working text isn't in the reply")
        XCTAssertTrue(app.text(containing: "Used 2 tools").exists, "The steps fold went")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "working-text-in-reply"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A long-press selects the word under the finger wherever it is in a reply: a heading, a
    /// list, a quote, the last line (11-13: on the phone only some places selected; on the iPad
    /// none). Each theme draws replies in its own face, which the selectable copy has to match.
    /// A finger held on after the word is selected, as a person's is (2026-11-13: "it just grabs
    /// the whole text block" on the iPad, where a text view drags its selection by default): the
    /// selection stays, and nothing is picked up to drag.
    func testAHeldPressKeepsItsSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoTwo", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()
        let target = app.text(containing: "Plumbing rough-in")
        XCTAssertTrue(target.waitForExistence(timeout: 15), "No demo reply")
        let height = app.windows.firstMatch.frame.height
        for _ in 0 ..< 6 where !(target.isHittable && target.frame.minY > 120 && target.frame.maxY < height - 160) {
            if target.frame.midY < height / 2 { app.swipeDown() } else { app.swipeUp() }
            sleep(1)
        }
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 2.5)
        let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                                           "inline-selection|", "inline-selection|0|")).firstMatch
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "held press"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(selection.waitForExistence(timeout: 3), "A held press left nothing selected")
        XCTAssertTrue(app.buttons["Copy"].exists || app.menuItems["Copy"].exists, "No Copy menu after a held press")
    }

    /// The same in other faces and sizes (2026-11-13, "only seems to work in certain places" on
    /// the iPhone): the text swapped in is laid out as the reply was, so the press lands on its word.
    func testALongPressSelectsInEveryFaceAndSize() {
        continueAfterFailure = true
        for (font, size) in [("georgia", "2"), ("newYork", "-2"), ("mono", "1"), ("iowan", "2"), ("rounded", "-1"), ("system", "2")] {
            for words in ["Kitchen remodel", "Earliest slot", "Ping me if you want"] {
                let app = XCUIApplication()
                app.launchArguments = ["-echo.demo", "-echo.demoTwo", "-echo.clearDrafts", "-chatFont", font, "-chatTextSize", size]
                    + XCUIApplication.straightToChat
                app.launch()
                let target = app.text(containing: words)
                guard target.waitForExistence(timeout: 15) else { XCTFail("\(font) \(size): no \(words)"); continue }
                let height = app.windows.firstMatch.frame.height
                for _ in 0 ..< 6 where !(target.isHittable && target.frame.minY > 120 && target.frame.maxY < height - 160) {
                    if target.frame.midY < height / 2 { app.swipeDown() } else { app.swipeUp() }
                    sleep(1)
                }
                let y = target.frame.midY
                target.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 0.8)
                let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                                                   "inline-selection|", "inline-selection|0|")).firstMatch
                if selection.waitForExistence(timeout: 3) {
                    let parts = selection.identifier.split(separator: "|").compactMap { Int($0) }
                    XCTAssertEqual(CGFloat(parts[2]), y, accuracy: 24, "\(font) \(size): the press on \(words) selected a line away (end at \(parts[2]), press at \(Int(y)))")
                } else {
                    XCTFail("\(font) \(size): a press on \(words) selected nothing")
                }
                app.terminate()
            }
        }
    }

    func testALongPressSelectsWhereverItIs() {
        continueAfterFailure = true
        for theme in ["standard", "paper", "arcade"] {
            for words in ["Kitchen remodel", "Plumbing rough-in", "Earliest slot", "Ping me if you want"] {
                // A fresh launch for each press: nothing left selected from the last.
                let app = XCUIApplication()
                app.launchArguments = ["-echo.demo", "-echo.demoTwo", "-echo.clearDrafts", "-theme", theme, "-chatTextSize", "0"]
                    + XCUIApplication.straightToChat
                app.launch()
                let target = app.text(containing: words)
                guard target.waitForExistence(timeout: 15) else { XCTFail("\(theme): no \(words)"); continue }
                let height = app.windows.firstMatch.frame.height
                for _ in 0 ..< 6 where !(target.isHittable && target.frame.minY > 120 && target.frame.maxY < height - 160) {
                    if target.frame.midY < height / 2 { app.swipeDown() } else { app.swipeUp() }
                    sleep(1)
                }
                let y = target.frame.midY
                target.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 0.8)
                // The run with something selected: every run of the reply reports, an empty one with 0.
                let selection = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                                                   "inline-selection|", "inline-selection|0|")).firstMatch
                if selection.waitForExistence(timeout: 3) {
                    let parts = selection.identifier.split(separator: "|").compactMap { Int($0) }
                    XCTAssertEqual(CGFloat(parts[2]), y, accuracy: 24, "\(theme): the press on \(words) selected a line away (end at \(parts[2]), press at \(Int(y)))")
                } else {
                    XCTFail("\(theme): a press on \(words) selected nothing")
                }
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(theme) \(words)"
                shot.lifetime = .keepAlways
                add(shot)
                app.terminate()
            }
        }
    }
}
