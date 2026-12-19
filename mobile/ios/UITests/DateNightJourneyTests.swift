import XCTest

final class DateNightJourneyTests: XCTestCase {
    func testNewIdeaStaysUnderSelectedFilter() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--preview-fixture"]
        app.launch()
        let days = app.buttons["Our days"].firstMatch
        XCTAssertTrue(days.waitForExistence(timeout: 15))
        days.tap()
        let movie = app.buttons["🎬 Movie"].firstMatch
        for _ in 0..<4 {
            if movie.exists && movie.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(movie.isHittable)
        movie.tap()
        let spin = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Spin")).firstMatch
        let addButtons = app.buttons.matching(NSPredicate(format: "label IN %@", ["Add date idea", "Add", "plus", "Plus"])).allElementsBoundByIndex
            .filter { abs($0.frame.midY - spin.frame.midY) < 20 && $0.frame.minX > spin.frame.midX }
        try XCTUnwrap(addButtons.first).tap()
        let editor = app.navigationBars["New date idea"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let title = app.textFields.firstMatch
        title.tap()
        title.typeText("Movie night")
        editor.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Movie night"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(spin.isEnabled)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Date-night-filtered"; shot.lifetime = .keepAlways; add(shot)
    }
}
