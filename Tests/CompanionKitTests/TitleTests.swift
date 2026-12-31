import XCTest
@testable import CompanionKit

final class TitleTests: XCTestCase {
    func testLinksFromOtherSites() {
        XCTAssertEqual(SharedLink.find(in: "https://www.imdb.com/title/tt0120737/?ref_=ext_shr_lnk"), .imdb("tt0120737"))
        XCTAssertEqual(SharedLink.find(in: "Look at this! https://m.imdb.com/es/title/tt0903747/ so good"), .imdb("tt0903747"))
        XCTAssertEqual(SharedLink.find(in: "tt0903747"), .imdb("tt0903747"))
        XCTAssertEqual(SharedLink.find(in: "https://www.themoviedb.org/tv/1396-breaking-bad?language=en"), .tmdb("1396", .series))
        XCTAssertEqual(SharedLink.find(in: "https://simkl.com/anime/2829490/black-clover-2nd-season"), .simkl(2829490, anime: true, kind: .series))
        XCTAssertEqual(SharedLink.find(in: "https://trakt.tv/movies/the-matrix-1999"), .name("the matrix"))
        XCTAssertEqual(SharedLink.find(in: "https://letterboxd.com/film/parasite-2019/"), .name("parasite"))
        XCTAssertNil(SharedLink.find(in: "breaking bad"))
        XCTAssertNil(SharedLink.find(in: "https://example.com/title/tt0903747"))
        XCTAssertNil(SharedLink.find(in: "https://notimdb.com/title/tt0903747"))
    }

    func testCatalogReadsWhatCinemetaSends() async throws {
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/meta/series/tt0903747.json":
                return json(#"{"meta":{"id":"tt0903747","name":"Breaking Bad","moviedb_id":1396,"imdbRating":"9.5","releaseInfo":"2008–2013","runtime":"49 min","genres":["Crime"],"director":null,"videos":[{"season":1,"episode":2,"number":2,"name":"Cat's in the Bag...","released":"2008-01-28T05:00:00.000Z"},{"season":1,"number":1,"name":"Pilot"},{"name":"No numbers"},{"season":0,"number":1,"name":"Special"}]}}"#)
            case "/meta/movie/tt0903747.json": return HTTPResponse(status: 307, body: Data())
            default: return nil
            }
        }
        let details = try await Cinemeta(http: web).details(imdb: "tt0903747")
        XCTAssertEqual(details?.title.name, "Breaking Bad")
        XCTAssertEqual(details?.title.ids, .init(imdb: "tt0903747", tmdb: "1396"))
        XCTAssertEqual(details?.title.rating, "9.5")
        XCTAssertEqual(details?.episodes.map(\.code), ["S0 E1", "S1 E1", "S1 E2"])
        XCTAssertNotNil(details?.episodes.last?.released)
    }

    func testSearchMixesMoviesAndSeriesAndEscapesWords() async throws {
        let web = FakeWeb { request in
            let kind = request.url!.path.contains("/movie/") ? "m" : "s"
            let id = kind == "m" ? "tt000001" : "tt000002"
            return json(#"{"metas":[{"id":"\#(id)1","name":"\#(kind)1"},{"id":"kitsu:1","name":"skipped"},{"id":"\#(id)2","name":"\#(kind)2"}]}"#)
        }
        let found = try await Cinemeta(http: web).search("  fast & furious/2 ")
        XCTAssertEqual(found.map(\.name), ["m1", "s1", "m2", "s2"])
        XCTAssertTrue(web.asked()[0].url!.absoluteString.hasSuffix("search=fast%20%26%20furious%2F2.json"), "\(web.asked()[0].url!)")
    }

    func testNuvioLinksAndCommands() {
        let movie = Title(kind: .movie, ids: .init(imdb: "tt0120737", tmdb: "120"), name: "It's here; reboot")
        XCTAssertEqual(Nuvio.link(for: movie), "nuvio://movie/tt0120737")
        XCTAssertEqual(Nuvio.link(for: Title(kind: .series, ids: .init(tmdb: "1396"), name: "x")), "nuvio://tmdb/series/1396")
        XCTAssertNil(Nuvio.link(for: Title(kind: .series, ids: .init(simkl: 1), name: "x")))

        let command = Nuvio.playCommand(movie, episode: nil, component: "com.nuvio.app/com.nuvio.tv.MainActivity")!
        XCTAssertTrue(command.contains(#"--es name 'It'\''s here; reboot'"#), command)
        XCTAssertTrue(command.contains("--es videoId 'tt0120737'"), command)

        let show = Title(kind: .series, ids: .init(imdb: "tt0903747"), name: "Breaking Bad")
        let episode = Nuvio.playCommand(show, episode: Episode(season: 2, number: 4), component: "a/b")!
        XCTAssertTrue(episode.contains("--es videoId 'tt0903747:2:4' --ei season 2 --ei episode 4"), episode)
        // Without an episode there are no streams to go to: the series' page.
        XCTAssertTrue(Nuvio.playCommand(show, episode: nil, component: "a/b")!.contains("-d 'nuvio://series/tt0903747'"))
    }

    func testFindsNuvioAmongTheTVsApps() {
        XCTAssertEqual(Nuvio.component(in: "2 activities found:\n  Activity #0:\n    priority=0 preferredOrder=0\n    com.other/.Main\n    com.nuvio.app/com.nuvio.tv.MainActivity\n"),
                       "com.nuvio.app/com.nuvio.tv.MainActivity")
        XCTAssertEqual(Nuvio.component(in: "com.nuvio.tv/.MainActivity\r\n"), "com.nuvio.tv/com.nuvio.tv.MainActivity")
        XCTAssertNil(Nuvio.component(in: "No activities found\n"))
    }

    func testRecommendationsLeaveOutWhatWasSeen() {
        func title(_ n: Int) -> Title { Title(kind: .movie, ids: .init(imdb: "tt000000\(n)"), name: "\(n)") }
        func item(_ n: Int, _ rating: Int? = nil, _ status: SimklStatus = .completed) -> SavedTitle {
            SavedTitle(title: title(n), type: .movies, status: status, lastWatchedAt: Date(timeIntervalSince1970: Double(1000 - n)), userRating: rating)
        }
        let library = SimklLibrary(items: [item(1), item(2, 3), item(3), item(4, nil, .dropped), item(9, 10)],
                                   paused: [PausedItem(title: title(0), episode: nil, percent: 40, pausedAt: nil)])
        let seeds = Recommendations.seeds(from: library, limit: 4)
        XCTAssertEqual(seeds.map(\.name), ["1", "3", "9"])

        let made = Recommendations.make(seeds: [title(1), title(3)], related: [[title(3), title(0), title(5), title(6), title(7), title(8)], [title(6), title(4)]], library: library)
        XCTAssertEqual(made.forYou.first?.name, "6", "Suggested by both")
        XCTAssertEqual(Set(made.forYou.map(\.name)), ["5", "6", "7", "8"])
        XCTAssertEqual(made.rows.map(\.because.name), ["1"])
    }
}
