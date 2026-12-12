import XCTest

/// A React component in a reply is drawn live, as Claude's artifacts are (2026-12-11), and what
/// it saves (`window.storage`) is still there when the app is opened again.
@MainActor
final class ReactArtifactUITests: XCTestCase {
    private func launch(fresh: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoReact", "-echo.clearDrafts"]
            + (fresh ? ["-echo.demoReactFresh"] : []) + XCUIApplication.straightToChat
        app.launch()
        return app
    }

    func testAComponentRunsAndKeepsWhatItSaves() {
        continueAfterFailure = false
        var app = launch(fresh: true)
        let addOne = app.buttons["Add one"]
        XCTAssertTrue(addOne.waitForExistence(timeout: 20), "The counter wasn't drawn")
        XCTAssertTrue(app.staticTexts["Count: 0"].waitForExistence(timeout: 5), "The counter didn't start at 0")
        addOne.tap()
        addOne.tap()
        XCTAssertTrue(app.staticTexts["Count: 2"].waitForExistence(timeout: 5), "Tapping didn't count")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "react-artifacts"
        shot.lifetime = .keepAlways
        add(shot)
        // The chart beside it was drawn too: its title is the component's own text.
        XCTAssertTrue(app.staticTexts["Steps this week"].exists, "The chart wasn't drawn")

        app.terminate()
        app = launch(fresh: false)
        XCTAssertTrue(app.staticTexts["Count: 2"].waitForExistence(timeout: 20), "The saved count wasn't there after opening again")
    }
}
