import XCTest

/// Removing a saved server asks first (2026-11-13): it deletes the server's keys and passwords too.
@MainActor
final class ServerRemoveUITests: XCTestCase {
    private let spare = "UITest Spare"

    func testRemovingAServerAsksFirst() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.straightToChat + ["-echo.demo", "-echo.spareServer", spare, "-echo.screen", "servers"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Servers"].waitForExistence(timeout: 15), "The Servers screen didn't open")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", spare)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The spare server isn't listed")

        // Asked, and Cancel keeps it.
        row.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        let question = app.staticTexts["Remove “\(spare)”?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "Removing a server didn't ask first")
        XCTAssertTrue(app.text(containing: "keys and passwords are deleted").exists, "The question doesn't say what goes")
        // iOS 26 shows the question as a popover with no Cancel: a tap outside it cancels.
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable { cancel.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap() }
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.exists, "Cancel removed the server anyway")

        // Asked again, and Remove takes it out.
        row.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        let confirm = app.buttons.matching(identifier: "Remove").allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(confirm, "No Remove in the question")
        confirm?.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Remove left the server behind")
    }

    private func openServers() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.straightToChat + ["-echo.demo", "-echo.spareServer", spare, "-echo.screen", "servers"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Servers"].waitForExistence(timeout: 15), "The Servers screen didn't open")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", spare)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The spare server isn't listed")
        return (app, row)
    }

    /// With a mouse there's no swipe (asked 2026-12-11): right-clicking a row on the Mac (touching
    /// and holding it here) has Remove.
    func testARowsMenuHasRemove() {
        continueAfterFailure = false
        let (app, row) = openServers()
        row.press(forDuration: 1.2)
        let menuRemove = app.buttons["Remove"].firstMatch
        XCTAssertTrue(menuRemove.waitForExistence(timeout: 5), "The row's menu has no Remove")
        menuRemove.tap()
        XCTAssertTrue(app.staticTexts["Remove “\(spare)”?"].waitForExistence(timeout: 5), "Remove in the row's menu didn't ask first")
    }

    /// And Remove server…, under Add server…, asks which of the servers this device isn't on.
    func testRemoveServerAsksWhichOne() {
        continueAfterFailure = false
        let (app, row) = openServers()
        let remove = app.buttons["servers.remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "No Remove server… button")
        remove.tap()
        XCTAssertTrue(app.staticTexts["Remove which server?"].waitForExistence(timeout: 5), "Remove server… didn't ask which")
        XCTAssertTrue(app.text(containing: "keys and passwords are deleted").exists, "The question doesn't say what goes")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "servers-remove-which"
        shot.lifetime = .keepAlways
        add(shot)
        let pick = app.buttons.matching(identifier: spare).allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(pick, "The spare server isn't offered")
        pick?.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Picking it left the server behind")
        XCTAssertFalse(app.buttons["servers.remove"].exists, "With only the server in use left, there's nothing to remove")
    }
}
