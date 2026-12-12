import XCTest

/// An MCP tool's own screen under the reply that called it (MCP Apps, 2026-12-11), on the lab's
/// counter (`-echo.demoMcpApp`): the page gets the call's input and result, calls its server's
/// tool, sends a message in the chat, and goes full screen and back as the same page.
@MainActor
final class McpAppUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func any(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testAToolsScreenRunsUnderItsReply() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoMcpApp", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()

        let add = app.buttons["Add one"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "The tool's screen wasn't drawn")
        for _ in 0 ..< 6 where !add.isHittable { app.windows.firstMatch.swipeUp() }
        XCTAssertTrue(any(app, "Count: 3").waitForExistence(timeout: 5), "The screen didn't get the call's result")
        XCTAssertTrue(any(app, "Lab counter").exists, "The card isn't named for the tool")
        add.tap()
        XCTAssertTrue(any(app, "Count: 4").waitForExistence(timeout: 5), "The screen's call of its own tool didn't come back")
        shot(app, "mcp-app-inline")

        app.buttons["Tell the agent"].tap()
        XCTAssertTrue(any(app, "Sent").waitForExistence(timeout: 5), "The screen's message wasn't taken")
        XCTAssertTrue(any(app, "The lab counter is at 4.").waitForExistence(timeout: 5), "The screen's message isn't in the chat")

        let big = app.buttons["Full screen"]
        for _ in 0 ..< 6 where !big.isHittable { app.windows.firstMatch.swipeDown() }
        big.tap()
        let done = app.buttons["mcpApp.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The screen didn't go full screen")
        XCTAssertTrue(any(app, "Count: 4").exists, "Full screen isn't the same page")
        shot(app, "mcp-app-full-screen")
        done.tap()
        XCTAssertTrue(app.buttons["Add one"].waitForExistence(timeout: 5), "The screen didn't come back to the reply")
        XCTAssertTrue(any(app, "Count: 4").exists, "The page started over coming back")
    }
}
