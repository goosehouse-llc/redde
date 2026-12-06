import XCTest

/// A design the agent made, in its reply: drawn, a side at a time with Flip, and a menu to keep it
/// (2026-11-30: an adventure ticket with the fish and squid on the back).
@MainActor
final class DesignCardUITests: XCTestCase {
    func testATicketFlipsAndCanBeKept() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demoDesign"] + XCUIApplication.straightToChat
        app.launch()
        let flip = app.buttons["Flip"].firstMatch
        XCTAssertTrue(flip.waitForExistence(timeout: 20), "The ticket has no Flip button")
        // The pages above it settle to their drawn heights first: a tap mid-move lands elsewhere.
        settled(flip)
        keep("1-front")
        XCTAssertEqual(flip.value as? String, "Front")
        flip.tap()
        sleep(2)
        keep("2-back")
        XCTAssertEqual(flip.value as? String, "Back")
        XCTAssertTrue(app.buttons["Source"].firstMatch.exists, "The SVG block isn't drawn")
        let menu = app.buttons["Save or Print"].firstMatch
        XCTAssertTrue(menu.exists, "No menu to keep it")
        menu.tap()
        XCTAssertTrue(app.buttons["Save as PDF…"].waitForExistence(timeout: 5), "The menu has no Save as PDF")
        XCTAssertTrue(app.buttons["Print…"].exists)
        keep("3-menu")
        app.buttons["Open Full Screen"].tap()
        sleep(4)
        keep("4-full-screen")
        // Closed again (Done, or a swipe down on the phone), then the ticket printed.
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() } else { app.swipeDown() }
        sleep(2)
        let ticketMenu = app.buttons.matching(identifier: "Save or Print").element(boundBy: 1)
        XCTAssertTrue(ticketMenu.waitForExistence(timeout: 5), "The ticket has no menu")
        settled(ticketMenu)
        ticketMenu.tap()
        XCTAssertTrue(app.buttons["Print…"].waitForExistence(timeout: 5))
        app.buttons["Print…"].tap()
        sleep(4)
        keep("5-print")
    }

    /// Waits until the element has stayed put for a second (at most 15).
    private func settled(_ element: XCUIElement) {
        var last = element.frame
        var still = 0
        for _ in 0..<30 {
            usleep(500_000)
            let now = element.frame
            still = now == last ? still + 1 : 0
            last = now
            if still >= 2 { return }
        }
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
