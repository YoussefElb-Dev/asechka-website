import XCTest

final class PolishJourneyTests: XCTestCase {
    func testHeartFeedbackAndOfflineOutboxWithAnimationsPaused() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview-fixture", "-motion-paused", "YES", "-haptics", "NO"]
        app.launch()
        let heart = app.buttons["Send a heart to Youssef"]
        XCTAssertTrue(heart.waitForExistence(timeout:15))
        XCTAssertGreaterThanOrEqual(heart.frame.height, 44)
        heart.tap()
        let history = app.buttons["Our heart history"]
        let tick = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@", "Today · you 1"), object:history)
        XCTAssertEqual(XCTWaiter.wait(for:[tick],timeout:5), .completed)
        let queue = app.buttons["Connection and saved changes"]
        XCTAssertTrue(queue.waitForExistence(timeout:5))
        queue.tap()
        XCTAssertTrue(app.staticTexts["Heart"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Waiting for connection"].firstMatch.waitForExistence(timeout:5))
        app.buttons["Done"].tap()
        XCTAssertTrue(heart.waitForExistence(timeout:5))
    }
}
