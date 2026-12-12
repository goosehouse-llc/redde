import XCTest

/// A map with several places (2026-12-11): a ```geojson block drawn as a trip, its stops
/// numbered and listed, and the plugin's map card with a stop on the way.
@MainActor
final class MapTripUITests: XCTestCase {
    private func find(_ element: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 15) -> Bool {
        if element.waitForExistence(timeout: timeout) { return true }
        for _ in 0..<5 {
            app.swipeDown()
            if element.waitForExistence(timeout: 3) { return true }
        }
        return false
    }

    func testATripIsDrawnWithItsStops() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demo", "-echo.demoShort", "-echo.demoMaps", "-echo.clearDrafts"] + XCUIApplication.straightToChat
        app.launch()

        // The card's trip, at the bottom: from Los Angeles through Pinnacles.
        XCTAssertTrue(find(app.staticTexts["Parks on the way back"], in: app), "The map card wasn't drawn")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pinnacles National Park'")).firstMatch.exists, "Its stop wasn't listed")

        // The geojson block's, above it: every stop in order, and its source a tap away.
        XCTAssertTrue(find(app.staticTexts["Coast drive"], in: app), "The geojson block wasn't drawn as a map")
        for stop in ["San Francisco", "Monterey", "Big Sur", "San Luis Obispo", "Los Angeles"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", stop)).firstMatch.exists, "\(stop) wasn't listed")
        }
        XCTAssertTrue(app.buttons["Directions"].firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "map-trip"
        shot.lifetime = .keepAlways
        add(shot)
        let source = app.buttons["Source"].firstMatch
        XCTAssertTrue(source.exists)
        source.tap()
        XCTAssertTrue(app.buttons["Map"].waitForExistence(timeout: 5), "Source didn't show the block's code")
    }
}
