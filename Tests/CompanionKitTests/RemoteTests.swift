import XCTest
@testable import CompanionKit

final class RemoteTests: XCTestCase {
    func testSwiping() {
        var pad = SwipeSteps(step: 60)
        XCTAssertEqual(pad.move(x: 30, y: 4), [])
        XCTAssertEqual(pad.move(x: 130, y: 20), [.dpadRight, .dpadRight])
        XCTAssertEqual(pad.move(x: 130, y: 70), [], "The slant of the swipe isn't a step down")
        XCTAssertEqual(pad.move(x: 130, y: 85), [.dpadDown], "Turning without lifting the finger works")
        XCTAssertNil(pad.end(x: 130, y: 85), "It moved already")
        XCTAssertEqual(pad.end(x: 2, y: -3), .dpadCenter, "A tap")
        XCTAssertEqual(pad.end(x: 3, y: -30), .dpadUp, "A short flick")
        XCTAssertEqual(pad.move(x: 0, y: -60), [.dpadUp], "The next swipe starts over")
    }

    func testMarks() {
        func title(_ kind: Title.Kind = .movie, imdb: String? = nil, simkl: Int? = nil, tmdb: String? = nil) -> Title {
            Title(kind: kind, ids: .init(imdb: imdb, tmdb: tmdb, simkl: simkl), name: "x")
        }
        let marks = LibraryMarks(SimklLibrary(items: [
            SavedTitle(title: title(imdb: "tt1", simkl: 1), type: .movies, status: .completed),
            SavedTitle(title: title(imdb: "tt2", tmdb: "7"), type: .movies, status: .plantowatch),
            SavedTitle(title: title(.series, imdb: "tt3", simkl: 31), type: .anime, status: .completed),
            SavedTitle(title: title(.series, imdb: "tt3", simkl: 32), type: .anime, status: .watching),
        ], paused: [PausedItem(title: title(imdb: "tt2"), episode: nil, percent: 43, pausedAt: nil),
                    PausedItem(title: title(imdb: "tt4"), episode: nil, percent: 0.2, pausedAt: nil)]))
        XCTAssertEqual(marks[title(imdb: "tt1")], .completed)
        XCTAssertEqual(marks[title(simkl: 1)], .completed)
        XCTAssertEqual(marks[title(imdb: "tt2")], .watching, "Stopped partway")
        XCTAssertEqual(marks[title(tmdb: "7")], .plantowatch)
        XCTAssertNil(marks[title(.series, tmdb: "7")], "A series with a movie's number")
        XCTAssertEqual(marks[title(.series, imdb: "tt3", simkl: 31)], .completed, "This season")
        XCTAssertEqual(marks[title(.series, imdb: "tt3")], .watching, "The whole anime")
        XCTAssertNil(marks[title(imdb: "tt4")])
        XCTAssertNil(marks[title()])
    }

    func testOnePersonWrittenTwoWays() {
        let photo = URL(string: "https://example.com/b.jpg")
        let all = Maker.merge([Maker(.person, name: "Bong Joon Ho", role: "Director"), Maker(.person, name: "Pedro Almodóvar", role: "Director")],
                              [Maker(.person, name: "Bong Joon-ho", role: "Director", photo: photo, wikidata: "Q1"), Maker(.person, name: "Pedro Almodovar", role: "Director", wikidata: "Q2")])
        XCTAssertEqual(all.map(\.name), ["Bong Joon Ho", "Pedro Almodóvar"])
        XCTAssertEqual(all.first?.photo, photo)
        XCTAssertEqual(all.map(\.wikidata), ["Q1", "Q2"])
    }
}
