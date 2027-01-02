import XCTest

final class ScreensTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        app.launchArguments = ["-demo"]
        app.launch()
    }

    private func shot(_ name: String, after seconds: Double = 3) {
        Thread.sleep(forTimeInterval: seconds)
        // A picture of the app alone is cut off when an iPad is held sideways. Drawing it again turns it upright.
        let screen = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = screen.scale
        let picture = XCTAttachment(image: UIGraphicsImageRenderer(size: screen.size, format: format).image { _ in screen.draw(at: .zero) })
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Scrolls until something is on screen, and a little more so it isn't under the tab bar.
    private func scroll(to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<14 {
            if element.exists, element.isHittable, element.frame.maxY < app.frame.height * 0.75 { return }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(element.exists, "Never scrolled to \(element)", file: file, line: line)
    }

    func testHome() {
        XCTAssertTrue(app.staticTexts["Keep watching"].waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["Top 10 movies"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["43% watched"].exists)
        shot("01-Home", after: 5)
        app.swipeLeft()
        shot("01b-Home-next")
        for (index, name) in ["Top 10 shows", "In theaters now", "This week", "Opening soon", "Your library"].enumerated() {
            scroll(to: app.staticTexts[name])
            shot("0\(index + 2)-Home-\(name)")
        }
    }

    /// Scrolls far past what the page starts with.
    private func checkEndless(_ name: String, atLeast count: Int) {
        XCTAssertTrue(app.buttons["poster"].firstMatch.waitForExistence(timeout: 60))
        var seen = Set<String>()
        for _ in 0..<40 where seen.count < count {
            seen.formUnion(app.buttons.matching(identifier: "poster").allElementsBoundByIndex.map(\.label))
            app.swipeUp(velocity: .fast)
        }
        XCTAssertGreaterThanOrEqual(seen.count, count, name)
    }

    func testEndless() {
        XCTAssertTrue(app.buttons["Documentaries"].waitForExistence(timeout: 90))
        app.buttons["Documentaries"].tap()
        checkEndless("Documentaries", atLeast: 130)
        shot("70-Endless")
    }

    func testTopTenAndTheaters() {
        XCTAssertTrue(app.staticTexts["Top 10 movies"].waitForExistence(timeout: 90))
        scroll(to: app.staticTexts["Top 10 movies"])
        app.staticTexts["Top 10 movies"].tap()
        XCTAssertTrue(app.staticTexts["10"].waitForExistence(timeout: 10))
        shot("10-TopTen")
        app.buttons["Past"].tap()
        XCTAssertTrue(app.buttons["Earlier"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["10"].waitForExistence(timeout: 60), "Last month has ten known movies")
        shot("10b-TopTen-past")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '202'")).firstMatch.tap()
        app.buttons["2014"].tap()
        XCTAssertTrue(app.staticTexts["10"].waitForExistence(timeout: 60), "So does a month long ago")
        shot("10c-TopTen-2014")
        app.navigationBars.buttons.firstMatch.tap()
        scroll(to: app.staticTexts["In theaters now"])
        let all = app.buttons.matching(identifier: "See all").allElementsBoundByIndex.min { abs($0.frame.midY - app.staticTexts["In theaters now"].frame.midY) < abs($1.frame.midY - app.staticTexts["In theaters now"].frame.midY) }
        all?.tap()
        XCTAssertTrue(app.buttons["Trailer"].firstMatch.waitForExistence(timeout: 20))
        shot("11-Theaters")
        app.staticTexts["Dune: Part Three"].firstMatch.exists ? app.buttons["Dune: Part Three"].firstMatch.tap() : app.buttons["Trailer"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Tell me when it's home"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Release dates"].waitForExistence(timeout: 20))
        shot("12-InTheaters")
        app.buttons["Tell me when it's home"].tap()
        XCTAssertTrue(app.buttons["You'll get a reminder"].waitForExistence(timeout: 5))
        app.buttons["Trailer"].firstMatch.tap()
        shot("13-Trailer", after: 9)
        app.buttons["Done"].tap()
        scroll(to: app.staticTexts["At home"])
        shot("14-Dates")
    }

    func testShowAndMarking() {
        XCTAssertTrue(app.buttons["Breaking Bad"].firstMatch.waitForExistence(timeout: 90))
        scroll(to: app.buttons["Breaking Bad"].firstMatch)
        app.buttons["Breaking Bad"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Play S2 E4 on TV"].waitForExistence(timeout: 30))
        shot("20-Show")
        app.buttons["Play S2 E4 on TV"].tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad S2 E4 is open in Nuvio"].waitForExistence(timeout: 10))
        shot("21-Playing", after: 0)
        app.buttons["Page on TV"].tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad's page is open in Nuvio"].waitForExistence(timeout: 10))
        app.buttons["Trailer on TV"].tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad's trailer is on in Nuvio"].waitForExistence(timeout: 10))
        app.buttons["Trailer"].firstMatch.tap()
        XCTAssertTrue(app.buttons["YouTube on TV"].waitForExistence(timeout: 10))
        shot("24-Trailer-sheet")
        app.buttons["YouTube on TV"].tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad's trailer is on in YouTube"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["3 of 13 watched"].exists || app.buttons.containing(NSPredicate(format: "label CONTAINS '3 of 13 watched'")).firstMatch.exists)
        scroll(to: app.buttons["Mark S2 E4 watched"])
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Mark S2 E4 watched"].tap()
        XCTAssertTrue(app.buttons["Unmark S2 E4"].waitForExistence(timeout: 5))
        shot("22-Episodes")
        for _ in 0..<5 where !app.buttons["Mark watched"].isHittable { app.swipeDown() }
        XCTAssertTrue(app.buttons["Play S2 E5 on TV"].exists, "Goes on from the one just ticked")
        app.buttons["Mark watched"].tap()
        XCTAssertTrue(app.staticTexts["How much have you seen?"].waitForExistence(timeout: 5))
        app.buttons["Rate 9 of 10"].tap()
        shot("23-Mark")
        app.buttons["Mark show as completed"].tap()
        XCTAssertTrue(app.buttons["Seen · 9/10"].waitForExistence(timeout: 10))
    }

    func testExplore() {
        app.tabBars.buttons["Explore"].tap()
        XCTAssertTrue(app.buttons["Horror"].waitForExistence(timeout: 90))
        shot("30-Explore")
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("dune")
        XCTAssertTrue(app.buttons["poster"].firstMatch.waitForExistence(timeout: 30))
        shot("31-Results")
        for (name, mark) in [("interstellar", "Watched"), ("heat", "In your list"), ("breaking bad", "Watching")] {
            app.buttons["Clear text"].firstMatch.tap()
            field.tap()
            field.typeText(name)
            let marked = app.buttons.matching(NSPredicate(format: "identifier == 'poster' AND label CONTAINS %@", mark)).firstMatch
            XCTAssertTrue(marked.waitForExistence(timeout: 30), "\(name) is marked \(mark)")
            shot("33-Mark-\(name)")
        }
        app.buttons["Clear text"].firstMatch.tap()
        field.tap()
        field.typeText("https://www.imdb.com/title/tt0133093/")
        XCTAssertTrue(app.staticTexts["The Matrix"].waitForExistence(timeout: 30), "A link opens its title")
        shot("32-Link")
    }

    func testBrowsing() {
        app.tabBars.buttons["Explore"].tap()
        XCTAssertTrue(app.buttons["Horror"].waitForExistence(timeout: 90))
        scroll(to: app.staticTexts["Hidden gems"])
        shot("50-Explore-more")
        scroll(to: app.staticTexts["By decade"])
        shot("51-Explore-end")
        for _ in 0..<8 where !app.buttons["Horror"].isHittable { app.swipeDown() }
        app.buttons["Horror"].tap()
        XCTAssertTrue(app.buttons["Most watched"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["poster"].firstMatch.waitForExistence(timeout: 40))
        XCTAssertTrue(app.buttons["Shows"].waitForExistence(timeout: 20), "Horror has shows too")
        shot("52-Horror")
        app.buttons["Most watched"].tap()
        app.buttons["Best rated"].tap()
        XCTAssertTrue(app.buttons["Clear filters"].waitForExistence(timeout: 10))
        app.buttons["Any year"].tap()
        shot("53-Years", after: 1)
        app.buttons["2025"].tap()
        XCTAssertTrue(app.buttons["poster"].firstMatch.waitForExistence(timeout: 40))
        shot("54-Filtered")
        app.buttons["poster"].firstMatch.tap()
        let person = app.buttons["maker"].firstMatch
        XCTAssertTrue(person.waitForExistence(timeout: 30))
        scroll(to: person)
        shot("55-Cast")
        person.tap()
        XCTAssertTrue(app.buttons["Best known"].waitForExistence(timeout: 30))
        shot("56-Person")
    }

    func testCalendarLibraryRemoteAndSettings() {
        XCTAssertTrue(app.staticTexts["43% watched"].waitForExistence(timeout: 90))
        app.tabBars.buttons["Calendar"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'your shows'")).firstMatch.waitForExistence(timeout: 40))
        shot("40-Calendar")
        app.buttons["Next month"].tap()
        shot("41-Calendar-next")
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["Up next S2 E4"].waitForExistence(timeout: 10))
        shot("42-Library")
        app.tabBars.buttons["Remote"].tap()
        shot("43-Remote")
        app.buttons["Settings"].firstMatch.tap()
        shot("44-Settings")
    }

    // MARK: iPad

    private func openTab(_ name: String) {
        let inBar = app.tabBars.buttons[name].firstMatch
        (inBar.exists ? inBar : app.buttons[name].firstMatch).tap()
    }

    func testPad() {
        XCTAssertTrue(app.staticTexts["43% watched"].waitForExistence(timeout: 90))
        openTab("Remote")
        XCTAssertTrue(app.staticTexts["Nothing sent yet"].waitForExistence(timeout: 10))
        shot("60-Pad-empty")
        openTab("Home")
        scroll(to: app.buttons["Play Breaking Bad on TV"].firstMatch)
        app.buttons["Play Breaking Bad on TV"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Breaking Bad S2 E4 is open in Nuvio"].waitForExistence(timeout: 10))
        app.buttons["Open the remote"].tap()
        XCTAssertTrue(app.buttons["Close the remote"].waitForExistence(timeout: 5))
        shot("61-Pad-side")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("62-Pad-side-sideways")
        app.buttons["Close the remote"].tap()
        XCTAssertTrue(app.buttons["Open the remote"].waitForExistence(timeout: 5))
        openTab("Remote")
        XCTAssertFalse(app.buttons["Open the remote"].exists, "The Remote tab has the big one")
        XCTAssertTrue(app.staticTexts["Last sent to your TV"].waitForExistence(timeout: 5))
        shot("63-Pad-sideways")
        app.buttons["Swipe"].tap()
        XCTAssertTrue(app.buttons["Swipe pad"].waitForExistence(timeout: 5))
        shot("64-Pad-sideways-swipe")
        XCUIDevice.shared.orientation = .portrait
        shot("65-Pad-swipe")
        app.buttons["Arrows"].tap()
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 5))
        for key in ["Up", "Down", "Left", "Right", "OK", "Back", "TV home", "Mute", "Volume up", "Volume down", "Play or pause", "Rewind", "Fast forward", "Power"] {
            XCTAssertTrue(app.buttons[key].firstMatch.isHittable, "\(key) can be pressed")
        }
        shot("66-Pad")
        app.textFields.firstMatch.tap()
        shot("67-Pad-typing")
    }
}
