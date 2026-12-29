import XCTest

@MainActor final class ControlLabUITests: XCTestCase {
    func testTrialAndReport() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["media"].waitForExistence(timeout: 10))
        if !app.buttons["mark"].isHittable { app.swipeUp() }
        app.buttons["mark"].tap()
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
}
