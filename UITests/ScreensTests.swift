import XCTest

final class ScreensTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        app.launchArguments = ["-demo"]
        app.launch()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 3)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testHomeAndPlaying() {
        XCTAssertTrue(app.staticTexts["Trending movies"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["For you"].waitForExistence(timeout: 60), "Suggestions made from the library")
        XCTAssertTrue(app.staticTexts["43% watched"].exists)
        shot("1-Home")
        app.swipeUp()
        shot("2-Home-lower")
        app.swipeDown()
        app.buttons["Breaking Bad"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Play S2 E4 on TV"].waitForExistence(timeout: 30))
        shot("3-Series")
        app.buttons["Play S2 E4 on TV"].tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad S2 E4 is open in Nuvio"].waitForExistence(timeout: 10))
        shot("4-Playing")
        app.swipeUp()
        app.swipeUp()
        shot("5-Episodes")
    }

    func testSearch() {
        app.tabBars.buttons["Search"].tap()
        shot("6-Search")
        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("dune")
        XCTAssertTrue(app.buttons["poster"].firstMatch.waitForExistence(timeout: 30))
        shot("7-Results")
        app.buttons["Clear text"].firstMatch.tap()
        field.typeText("https://www.imdb.com/title/tt0133093/")
        XCTAssertTrue(app.staticTexts["The Matrix"].waitForExistence(timeout: 30), "A link opens its title")
        shot("8-Link")
    }

    func testLibraryRemoteAndSettings() {
        XCTAssertTrue(app.staticTexts["43% watched"].waitForExistence(timeout: 60))
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["Next: S2 E4 · 10 of 62"].waitForExistence(timeout: 10))
        app.buttons["History"].tap()
        shot("9-Library")
        app.tabBars.buttons["Remote"].tap()
        shot("A-Remote")
        app.buttons["Settings"].firstMatch.tap()
        shot("B-Settings")
        app.swipeUp()
        shot("C-Settings-lower")
    }
}
