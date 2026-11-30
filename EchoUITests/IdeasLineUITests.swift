import XCTest

/// The agents' ideas as one line on Today, just under the day's three counts and above the tiles
/// (asked 2026-11-30: the deck below every tile went unseen): a tap opens the deck over Today, and
/// Back comes back to Today.
@MainActor
final class IdeasLineUITests: XCTestCase {
    func testTodaysIdeasLineOpensTheDeckOverToday() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoIdeas", "-echo.drawerPage", "today"] + XCUIApplication.straightToChat
        app.launch()
        XCTAssertTrue(app.composerField.waitForExistence(timeout: 15), "The chat didn't open")
        if app.windows.firstMatch.frame.width < 600 {
            // The drawer, on a phone: swiped in from the left edge.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        }
        let line = app.buttons["today.ideas"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "Today has no ideas line")
        // Under the three counts, above the first tile.
        let counts = app.staticTexts["Briefings"].firstMatch
        if counts.exists { XCTAssertGreaterThan(line.frame.minY, counts.frame.minY, "the line is above the day's counts") }
        line.tap()
        XCTAssertTrue(app.navigationBars["Ideas for you"].waitForExistence(timeout: 5), "The line didn't open the ideas")
        XCTAssertTrue(app.buttons["Do It"].firstMatch.waitForExistence(timeout: 5), "The deck isn't there")
        app.navigationBars["Ideas for you"].buttons.firstMatch.tap()   // Back
        XCTAssertTrue(app.buttons["today.ideas"].waitForExistence(timeout: 5), "Back didn't come back to Today")
    }
}
