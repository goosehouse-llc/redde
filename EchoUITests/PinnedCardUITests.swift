import XCTest

/// A pinned card comes off Lists without a swipe (asked 2026-12-11, a Mac with a mouse):
/// right-clicking its row (touching and holding it here) has Unpin.
@MainActor
final class PinnedCardUITests: XCTestCase {
    func testAPinnedCardUnpinsFromItsMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Pinned cards are kept on Lists, beside the to-do lists.
        app.launchArguments = ["-echo.demo", "-echo.demoPin", "-echo.drawerPage", "lists"] + XCUIApplication.straightToChat
        app.launch()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Beach packing'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "The pinned card isn't on Lists")
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "pinned-row"
        before.lifetime = .keepAlways
        add(before)
        row.press(forDuration: 1.2)
        let unpin = app.buttons["Unpin"].firstMatch
        XCTAssertTrue(unpin.waitForExistence(timeout: 5), "The pinned card's menu has no Unpin")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "pinned-card-menu"
        shot.lifetime = .keepAlways
        add(shot)
        unpin.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Unpin left the card on Lists")
    }
}
