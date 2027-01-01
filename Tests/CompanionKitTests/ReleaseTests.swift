import XCTest
@testable import CompanionKit

final class ReleaseTests: XCTestCase {
    func testDays() {
        XCTAssertEqual(Day("2026-12-18T05:00:00Z"), Day(2026, 12, 18))
        XCTAssertEqual(Day("2/5/2027"), Day(2027, 2, 5))
        XCTAssertNil(Day("soon"))
        XCTAssertEqual(Day(2026, 12, 31).adding(1), Day(2027, 1, 1))
        XCTAssertEqual(Day(2026, 12, 18).days(until: Day(2027, 1, 1)), 14)
        XCTAssertEqual(Day(2027, 1, 1).weekday, 6, "A Friday")
        XCTAssertEqual(Month(2026, 11).adding(3), Month(2027, 2))
        XCTAssertEqual(Month(2027, 1).adding(-1), Month(2026, 12))
        XCTAssertEqual(Month(2028, 2).days.count, 29)
    }

    private static let movies = #"""
    {"calendar":[{"simkl_id":1,"date":"2027-01-13T05:00:00Z","has_time":false,"finale_type":null},{"simkl_id":2,"date":"2027-01-15T05:00:00Z","has_time":false,"finale_type":null},{"simkl_id":3,"date":"2027-01-20T05:00:00Z","has_time":false,"finale_type":null}],
    "metadata":{"1":{"title":"The Beekeeper 2","poster":"1/a","ids":{"simkl_id":1,"imdb":"tt35935357"},"release_date":"2027-01-13T17:00:00Z","dvd_date":"01/13/2028","plan_to_watch":1174,"watched":null,"ratings":{"imdb":{"rating":null}},"trailer":null},
    "2":{"title":"The Take","ids":{"simkl_id":2,"imdb":"tt12455636"},"release_date":"2027-01-15T17:00:00Z","dvd_date":"01/15/2027","plan_to_watch":1746},
    "3":{"title":"Hardly known","ids":{"simkl_id":3,"imdb":"tt1"},"plan_to_watch":3}}}
    """#

    func testMoviesOfAMonth() async throws {
        let web = FakeWeb { request in
            XCTAssertEqual(request.url!.host, "data.simkl.in")
            return request.url!.path == "/calendar/v2/2027/1/movie_release.json" ? json(Self.movies) : nil
        }
        let found = try await Simkl(clientID: "", http: web, store: MemoryTokens()).movies(in: Month(2027, 1))
        XCTAssertEqual(found.map(\.title.name), ["The Take", "The Beekeeper 2"])
        XCTAssertEqual(found[0].dates.home, Day(2027, 1, 15), "Out at home the same day")
        XCTAssertTrue(found[0].dates.skipsTheaters)
        XCTAssertFalse(found[1].dates.skipsTheaters)
        XCTAssertNil(found[1].dates.home, "A year after opening means no one knows yet")
        XCTAssertEqual(found[1].title.year, "2027")
    }

    func testDatesAreForTheCountry() async throws {
        let web = FakeWeb { request in
            request.url!.path == "/movies/9" ? json(#"{"released":"2026-12-15","release_dates":[{"iso_3166_1":"FR","results":[{"type":3,"release_date":"2026-12-16"}]},{"iso_3166_1":"US","results":[{"type":1,"release_date":"2026-12-02"},{"type":3,"release_date":"2026-12-18"},{"type":4,"release_date":"2027-02-02"}]}],"trailers":[{"name":"Final Trailer","youtube":"uJqaGLmZpGo","type":"trailer"},{"name":"Interview","youtube":"abcdefghijk","type":"featurette"},{"name":"Bad","youtube":"\"><script>","type":"trailer"}]}"#) : nil
        }
        let simkl = Simkl(clientID: "", http: web, store: MemoryTokens())
        let dune = Title(kind: .movie, ids: .init(simkl: 9), name: "Dune: Part Three")
        let here = try await simkl.facts(of: dune, country: "US")
        XCTAssertEqual(here?.dates, MovieDates(theaters: Day(2026, 12, 18), home: Day(2027, 2, 2)))
        XCTAssertEqual(here?.trailers.map(\.name), ["Final Trailer"])
        XCTAssertTrue(here!.dates.isInTheaters(on: Day(2027, 1, 1)))
        XCTAssertFalse(here!.dates.isInTheaters(on: Day(2027, 2, 2)), "Out at home")
        XCTAssertTrue(here!.dates.isComing(after: Day(2026, 12, 1)))
        let elsewhere = try await simkl.facts(of: dune, country: "JP")
        XCTAssertEqual(elsewhere?.dates.theaters, Day(2026, 12, 15))
        XCTAssertEqual(elsewhere?.isLocal, false)
    }

    func testEpisodesOfAMonth() async throws {
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/calendar/v2/2027/1/tv.json": json(#"{"calendar":[{"simkl_id":5,"date":"2027-01-04T01:00:00Z","has_time":true,"finale_type":null,"episode":{"season":1,"episode":3,"title":"Three"}},{"simkl_id":5,"date":"2027-01-11T05:00:00Z","has_time":false,"finale_type":2,"episode":{"season":1,"episode":4,"title":"Four"}},{"simkl_id":6,"date":"2027-01-05T01:00:00Z","has_time":true,"finale_type":null,"episode":{"season":1,"episode":1,"title":"Not mine"}}],"metadata":{"5":{"title":"Harry Potter","ids":{"simkl_id":5,"imdb":"tt13918446"},"release_date":"2026-12-27T02:00:00Z"},"6":{"title":"Other","ids":{"simkl_id":6,"imdb":"tt2"}}}}"#)
            case "/calendar/v2/2027/1/anime.json": json(#"{"calendar":[{"simkl_id":7,"date":"2026-12-31T15:00:00Z","has_time":false,"finale_type":null,"episode":{"episode":12,"title":"Twelve"}}],"metadata":{"7":{"title":"Anime","ids":{"simkl_id":7,"imdb":"tt3"}}}}"#)
            default: nil
            }
        }
        let found = try await Simkl(clientID: "", http: web, store: MemoryTokens())
            .airings(of: [.shows: [5], .anime: [7]], in: Month(2027, 1), zone: TimeZone(identifier: "America/New_York")!)
        XCTAssertEqual(found.map(\.code), ["Episode 12", "S1 E3", "S1 E4"])
        XCTAssertEqual(found.map(\.day), [Day(2027, 1, 1), Day(2027, 1, 3), Day(2027, 1, 11)], "The evening before in New York, and days stay days")
        XCTAssertNil(found[2].time)
        XCTAssertTrue(found[2].isSeasonFinale)
    }

    func testNewAtHome() async throws {
        let web = FakeWeb { _ in json(#"[{"title":"Cliff Booth","ids":{"simkl_id":1,"imdb":"tt1"},"release_date":"11/24/2026","dvd_date":"12/23/2026","watched":500}]"#) }
        let found = try await Simkl(clientID: "", http: web, store: MemoryTokens()).newAtHome()
        XCTAssertEqual(found.first?.dates.home, Day(2026, 12, 23))
        XCTAssertEqual(web.paths(), ["/discover/dvd/releases_100.json"])
    }

    // MARK: Marking

    private func body(_ request: URLRequest, _ key: String) throws -> [String: Any] {
        let all = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: [[String: Any]]]
        return try XCTUnwrap(all[key]?.first)
    }

    func testMarkingEpisodes() async throws {
        let web = FakeWeb { $0.url!.path == "/redirect" ? HTTPResponse(status: 301, body: Data(), headers: ["location": "https://simkl.com/tv/11121/breaking-bad"]) : json("{}", 201) }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let show = Title(kind: .series, ids: .init(imdb: "tt0903747"), name: "Breaking Bad")
        try await simkl.mark([Episode(season: 2, number: 2), Episode(season: 1, number: 1), Episode(season: 2, number: 1)], of: show, watched: true)
        let sent = try XCTUnwrap(web.asked().last)
        XCTAssertEqual(sent.url!.path, "/sync/history")
        let entry = try body(sent, "shows")
        let seasons = entry["seasons"] as! [[String: Any]]
        XCTAssertEqual(seasons.map { $0["number"] as? Int }, [1, 2])
        XCTAssertEqual((seasons[1]["episodes"] as? [[String: Int]])?.map { $0["number"] }, [1, 2])
        XCTAssertNil(entry["use_tvdb_anime_seasons"])

        try await simkl.mark([Episode(season: 2, number: 2)], of: show, watched: false)
        XCTAssertEqual(web.paths().last, "/sync/history/remove")
        XCTAssertNotNil(try body(web.asked().last!, "shows")["seasons"], "Without episodes this would take the whole show off the list")
        let count = web.asked().count
        try await simkl.mark([], of: show, watched: false)
        XCTAssertEqual(web.asked().count, count, "No episodes, nothing sent")
    }

    func testMarkingAnimeUsesEveryoneElsesNumbers() async throws {
        let web = FakeWeb { $0.url!.path == "/redirect" ? HTTPResponse(status: 301, body: Data(), headers: ["location": "https://simkl.com/anime/40/x"]) : json("{}", 201) }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        try await simkl.mark([Episode(season: 5, number: 1)], of: Title(kind: .series, ids: .init(imdb: "tt7441658"), name: "Black Clover"), watched: true)
        XCTAssertEqual(try body(web.asked().last!, "shows")["use_tvdb_anime_seasons"] as? Bool, true)
    }

    func testWholeTitlesAndRatings() async throws {
        let web = FakeWeb { _ in json("{}", 201) }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let show = Title(kind: .series, ids: .init(simkl: 1), name: "Show"), movie = Title(kind: .movie, ids: .init(simkl: 2), name: "Movie")
        try await simkl.markWatched(show)
        XCTAssertEqual(try body(web.asked()[0], "shows")["status"] as? String, "completed")
        try await simkl.markWatched(movie)
        XCTAssertNil(try body(web.asked()[1], "movies")["status"])
        try await simkl.rate(movie, 9)
        XCTAssertEqual(try body(web.asked()[2], "movies")["rating"] as? Int, 9)
        XCTAssertEqual(web.paths(), ["/sync/history", "/sync/history", "/sync/ratings"])
    }

    func testATitleSimklDoesNotKnowIsAnError() async {
        let web = FakeWeb { _ in json(#"{"added":{"movies":0},"not_found":{"movies":[{"title":"Movie"}],"shows":[]}}"#, 201) }
        await assertThrows(ServiceError("Simkl doesn't know Movie.")) {
            try await Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t"))).markWatched(Title(kind: .movie, ids: .init(imdb: "tt1"), name: "Movie"))
        }
    }

    func testChangesShowRightAway() {
        var library = SimklLibrary()
        let heat = Title(kind: .movie, ids: .init(imdb: "tt0113277"), name: "Heat")
        library.apply(heat, status: .plantowatch)
        library.apply(heat, status: .completed, rating: 9)
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.item(for: heat)?.status, .completed)
        XCTAssertEqual(library.history.first?.userRating, 9)
        library.forgetUnconfirmed()
        XCTAssertTrue(library.items.isEmpty)
    }

    func testAnOlderSavedLibraryIsReadAgain() async throws {
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/sync/activities": json(#"{"all":"A"}"#)
            case "/sync/all-items/shows": json(#"{"shows":[{"status":"watching","show":{"title":"Breaking Bad","ids":{"simkl":11121,"imdb":"tt0903747"}},"seasons":[{"number":2,"episodes":[{"number":1},{"number":2}]}]}]}"#)
            default: json("null")
            }
        }
        let old = try JSONDecoder().decode(SimklLibrary.self, from: Data(#"{"items":[],"paused":[],"watermark":"A","removals":{}}"#.utf8))
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let new = try await simkl.sync(old)
        XCTAssertEqual(new.watchedEpisodes(of: Title(kind: .series, ids: .init(imdb: "tt0903747"), name: "")), ["2:1", "2:2"])
        let count = web.asked().count
        _ = try await simkl.sync(new)
        XCTAssertEqual(web.asked().count, count + 1, "Once")
    }
}
