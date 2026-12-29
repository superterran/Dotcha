import XCTest

@MainActor final class ControlLabUITests: XCTestCase {
    func testTrialAndReport() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["media"].waitForExistence(timeout: 10))
        if !app.buttons["mark"].isHittable { app.swipeUp() }
        app.buttons["mark"].tap()
        if !app.staticTexts["counts"].exists || !app.staticTexts["counts"].isHittable { app.swipeDown() }
        XCTAssertEqual(app.staticTexts["counts"].label, "Media 0  ·  Meta 0  ·  CallKit 0")
        app.buttons["events"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Trying · Single tap")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["done"].tap()
        if !app.buttons["media"].isHittable { app.swipeDown() }
        app.buttons["media"].tap()
        XCTAssertTrue(app.buttons["stopAudio"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["timer"].label.hasPrefix("Playing"))
        app.buttons["toggle"].tap()
        XCTAssertTrue(app.buttons["Resume melody"].waitForExistence(timeout: 3) || app.buttons["toggle"].label == "Resume melody")
        app.buttons["toggle"].tap()
        XCTAssertEqual(app.staticTexts["counts"].label, "Media 0  ·  Meta 0  ·  CallKit 0")
        app.buttons["stopAudio"].tap()
        XCTAssertTrue(app.buttons["media"].waitForExistence(timeout: 5))
    }

    func testGestureGuide() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["guide"].waitForExistence(timeout: 10))
        app.buttons["guide"].tap()
        XCTAssertTrue(app.staticTexts["guideIntro"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["guideIntro"].label.contains("No glasses gesture"))
        for (tab, word) in [("Media", "melody"), ("Buttons", "firmware"), ("Switch", "audio")] {
            app.buttons[tab].tap()
            XCTAssertTrue(app.staticTexts["guideIntro"].label.contains(word))
        }
        app.buttons["guideDone"].tap()
        XCTAssertTrue(app.buttons["media"].waitForExistence(timeout: 4))
        let smart = app.switches["smartTaps"].firstMatch
        if !smart.exists || !smart.isHittable { app.swipeUp() }
        smart.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        app.swipeDown()
        XCTAssertTrue(app.buttons["guide"].waitForExistence(timeout: 4))
        app.buttons["guide"].tap()
        XCTAssertTrue(app.staticTexts["guideIntro"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["guideIntro"].label.contains("Smart taps is on"))
    }

    func testPairedLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["--paired-log", "--smart-taps", "--check-session"]
        app.launch()
        XCTAssertTrue(app.buttons["events"].waitForExistence(timeout: 10))
        if !app.staticTexts["sessionSummary"].exists { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["sessionSummary"].label.contains("CallKit"))
        if !app.buttons["events"].exists { app.swipeDown() }
        app.buttons["events"].tap()
        let logging = app.switches["pairedLog"].firstMatch
        XCTAssertTrue(logging.waitForExistence(timeout: 5))
        XCTAssertEqual(logging.value as? String, "1")
        logging.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        XCTAssertEqual(logging.value as? String, "0")
    }
}
