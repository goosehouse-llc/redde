import XCTest

/// Cooking mode and units (asked 2026-12-11), on the demo pasta (`-echo.demoCards recipe`):
/// US | Metric on the card changes the amounts; Start Cooking goes a step at a time, each step
/// with the ingredients it uses and a timer for its time, Back and Next between them.
@MainActor
final class CookingModeUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func any(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testACardGoesMetricAndCooksAStepAtATime() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-echo.demoCards", "recipe", "-openToVoiceScreen", "NO", "-listenOnOpen", "NO", "-requireBiometrics", "NO",
                               "-linkPreviews", "NO"]
        app.launch()
        if app.buttons["Skip"].waitForExistence(timeout: 4) { app.buttons["Skip"].tap() }
        XCTAssertTrue(app.text(containing: "about 30 minutes").waitForExistence(timeout: 20), "The demo reply didn't appear")
        let cook = app.buttons["recipe.cook"]
        for _ in 0 ..< 6 where !cook.isHittable { app.windows.firstMatch.swipeDown() }

        // US | Metric: the spaghetti's 12 oz in grams.
        let metric = app.buttons["Metric"].firstMatch
        for _ in 0 ..< 6 where !metric.isHittable { app.windows.firstMatch.swipeDown() }
        XCTAssertTrue(metric.waitForExistence(timeout: 5), "No US | Metric on the card")
        XCTAssertTrue(any(app, "12 oz spaghetti").exists, "The card isn't in the recipe's own units at first")
        metric.tap()
        XCTAssertTrue(any(app, "340 g spaghetti").waitForExistence(timeout: 5), "Metric didn't change the amounts")
        shot(app, "recipe-metric")

        // Cooking mode, a step at a time.
        for _ in 0 ..< 6 where !cook.isHittable { app.windows.firstMatch.swipeUp() }
        XCTAssertTrue(cook.waitForExistence(timeout: 5), "No Start Cooking")
        cook.tap()
        let step = app.staticTexts["cooking.step"]
        XCTAssertTrue(step.waitForExistence(timeout: 5), "Cooking mode didn't open")
        XCTAssertTrue(step.label.hasPrefix("Bring a large pot"), "It didn't start at the first step")
        XCTAssertTrue(any(app, "340 g spaghetti").exists, "The step doesn't show the spaghetti it uses, in the units chosen")
        XCTAssertFalse(app.buttons["cooking.back"].isEnabled, "Back on the first step")
        shot(app, "cooking-step-1")

        app.buttons["cooking.next"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'cooking.step' AND label BEGINSWITH 'Meanwhile'")).firstMatch
            .waitForExistence(timeout: 5), "Next didn't go to step 2")
        let timer = app.buttons["cooking.timer"].firstMatch
        XCTAssertTrue(timer.exists && timer.label.contains("1 minute"), "Step 2's minute isn't a timer")
        shot(app, "cooking-step-2")

        app.buttons["cooking.back"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'cooking.step' AND label BEGINSWITH 'Bring'")).firstMatch
            .waitForExistence(timeout: 5), "Back didn't go to step 1")

        for _ in 0 ..< 4 { app.buttons["cooking.next"].tap() }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'cooking.step' AND label BEGINSWITH 'Tear in the basil'")).firstMatch
            .waitForExistence(timeout: 5), "It didn't reach the last step")
        XCTAssertEqual(app.buttons["cooking.next"].label, "Done", "The last step's Next isn't Done")
        app.buttons["cooking.next"].tap()
        XCTAssertTrue(step.waitForNonExistence(timeout: 5), "Done didn't close cooking mode")
        XCTAssertTrue(cook.waitForExistence(timeout: 5), "Back at the card")
    }
}
