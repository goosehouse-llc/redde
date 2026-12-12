import XCTest

/// Pages in a reply that load their libraries from a CDN, as agents write them, drawn from the
/// app's copies (`WebLibraries`, 2026-12-11): a Chart.js chart that answers a finger, D3, React
/// with Babel, and a module's import.
@MainActor
final class ChartPagesUITests: XCTestCase {
    private func find(_ element: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 15) -> Bool {
        if element.waitForExistence(timeout: timeout) { return true }
        for _ in 0..<5 {
            app.swipeDown()
            if element.waitForExistence(timeout: 3) { return true }
        }
        return false
    }

    func testChartsFromACDNAreDrawnAndAnswerTouch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoCharts", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()

        // The last reply first, at the bottom: the module, React with Babel, D3.
        XCTAssertTrue(find(app.staticTexts["Module import works: 6"], in: app), "The module's import of D3 didn't run")
        let likes = app.buttons["Liked 0 times"]
        XCTAssertTrue(find(likes, in: app), "React with Babel wasn't drawn")
        likes.tap()
        XCTAssertTrue(app.buttons["Liked 1 times"].waitForExistence(timeout: 5), "Tapping the React button did nothing")
        XCTAssertTrue(find(app.staticTexts["D3 drew 5 bars"], in: app), "D3 wasn't drawn")

        // The chart: a finger on it picks a day.
        let prompt = app.staticTexts["Tap a bar"]
        XCTAssertTrue(find(prompt, in: app), "The Chart.js page wasn't drawn")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "chart-pages"
        shot.lifetime = .keepAlways
        add(shot)
        prompt.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 160, dy: 130)).tap()
        let picked = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Picked '")).firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 5), "Touching the chart didn't reach Chart.js")
    }
}
