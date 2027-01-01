import XCTest
@testable import CompanionKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class BrowseTests: XCTestCase {
    private static let horror = #"""
    [{"title":"Clayface","ids":{"simkl_id":1,"imdb":"tt34890576"},"release_date":"10/19/2026","watched":4245,"ratings":{"imdb":{"rating":7.3,"votes":96960}},"country":"us","network":null},
    {"title":"Evil Dead II","ids":{"simkl_id":2,"imdb":"tt0092991"},"release_date":"03/13/1987","watched":15,"ratings":{"imdb":{"rating":7.6,"votes":143148}},"country":"us"},
    {"title":"Ring","ids":{"simkl_id":3,"imdb":"tt0178868"},"release_date":"01/31/1998","watched":16,"ratings":{"imdb":{"rating":7.2,"votes":88741}},"country":"jp"},
    {"title":"Nobody rated it","ids":{"simkl_id":4,"imdb":"tt4"},"release_date":"01/01/2020","watched":9,"ratings":{"imdb":{"rating":9.9,"votes":12}},"country":"us"}]
    """#
    private let genre = Genre(name: "Horror", slug: "horror", count: 500)

    func testSortingAndFilteringOnThePhone() async throws {
        let web = FakeWeb { _ in json(Self.horror) }
        let all = try await Simkl(clientID: "", http: web, store: MemoryTokens()).popular(.movies, genre: genre)
        XCTAssertEqual(web.paths(), ["/discover/trending/movies/genre/horror_month_500.json"])
        func names(_ browse: Browse) -> [String] { browse.apply(to: all).map(\.title.name) }
        XCTAssertEqual(names(Browse(type: .movies, sort: .rating)), ["Evil Dead II", "Clayface", "Ring"])
        XCTAssertEqual(names(Browse(type: .movies, sort: .newest)).first, "Clayface")
        XCTAssertEqual(names(Browse(type: .movies, sort: .oldest)).first, "Evil Dead II")
        XCTAssertEqual(names(Browse(type: .movies, years: .decade(1990))), ["Ring"])
        XCTAssertEqual(names(Browse(type: .movies, country: "jp")), ["Ring"])
        XCTAssertEqual(names(Browse(type: .movies, years: .year(1987), minimum: 7)), ["Evil Dead II"])
        XCTAssertEqual(Browse.hiddenGems(in: all).map(\.title.name), ["Evil Dead II", "Clayface", "Ring"])
    }

    func testTheWholeCatalog() async throws {
        let web = FakeWeb { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer t")
            XCTAssertEqual(query(request, "page"), "2")
            return json(#"[{"title":"Interstellar","year":2014,"date":"2014-11-05T00:00:00-05:00","poster":"20/a","ids":{"simkl_id":250822,"tmdb":"157336"},"rank":1,"ratings":{"imdb":{"rating":8.7,"votes":2000000}}}]"#)
        }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let found = try await simkl.browse(Browse(type: .movies, genre: genre, sort: .rating, years: .decade(2010), country: "us"), page: 2)
        XCTAssertEqual(web.paths(), ["/movies/genres/horror/movies/us/2010s/rank"])
        XCTAssertEqual(found.first?.released, Day(2014, 11, 5))
        XCTAssertEqual(found.first?.title.nuvioID, "tmdb:157336")
        XCTAssertEqual(Browse(type: .shows, years: .year(2022)).path, "/tv/genres/all/all/all/all/2022/popular-all-time")
        XCTAssertEqual(Browse(type: .anime).path, "/anime/genres/all/all/all/all/popular-this-month")
    }

    func testGenres() async throws {
        let web = FakeWeb { _ in json(#"[{"name":"Action","slug":"action","count":500},{"name":"Erotica","slug":"erotica","count":199},{"name":"Tiny","slug":"tiny","count":2}]"#) }
        let found = try await Simkl(clientID: "", http: web, store: MemoryTokens()).genres(.movies)
        XCTAssertEqual(found.map(\.name), ["Action"])
    }

    func testBiggestOfAMonth() async throws {
        func month(_ watched: Int) -> String {
            let list = (1...12).map { #""\#($0)":{"title":"M\#($0)","ids":{"simkl_id":\#($0),"imdb":"tt\#($0)"},"release_date":"2026-05-0\#($0 % 9 + 1)T00:00:00Z","watched":\#(watched),"ratings":{"imdb":{"rating":5,"votes":\#($0 * 100)}}}"# }
            return #"{"calendar":[],"metadata":{"99":{"title":"Shown again","ids":{"simkl_id":99,"imdb":"tt99"},"release_date":"2014-05-20T00:00:00Z","watched":900,"ratings":{"imdb":{"rating":7,"votes":900000}}},\#(list.joined(separator: ","))}}"#
        }
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/calendar/v2/2026/5/movie_release.json": json(month(500))
            case "/calendar/v2/2025/3/movie_release.json": json(month(3))
            default: nil
            }
        }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let new = try await simkl.biggest(.movies, in: Month(2026, 5))
        XCTAssertEqual(new?.count, 12)
        XCTAssertEqual(new?.first?.title.name, "M12")
        let sparse = try await simkl.biggest(.movies, in: Month(2025, 3))
        XCTAssertNil(sparse, "A calendar month without the known movies isn't used")
        let old = try await simkl.biggest(.movies, in: Month(2014, 11))
        XCTAssertNil(old)
    }

    func testWikidata() async throws {
        let web = FakeWeb { request in
            let text = query(request, "query") ?? ""
            if text.contains("?role") {
                return json(##"{"results":{"bindings":[{"role":{"value":"cast"},"who":{"value":"http://www.wikidata.org/entity/Q1"},"whoLabel":{"value":"Ann Lee"},"n":{"value":"9"},"photo":{"value":"http://commons.wikimedia.org/wiki/Special:FilePath/Ann%20Lee.jpg"}},{"role":{"value":"cast"},"who":{"value":"http://www.wikidata.org/entity/Q5"},"whoLabel":{"value":"Star"},"n":{"value":"90"}},{"role":{"value":"cast"},"who":{"value":"http://www.wikidata.org/entity/Q6"},"whoLabel":{"value":"Q6"}},{"role":{"value":"lead"},"who":{"value":"http://www.wikidata.org/entity/Q2"},"whoLabel":{"value":"Cy Dao"}},{"role":{"value":"studio"},"who":{"value":"http://www.wikidata.org/entity/Q3"},"whoLabel":{"value":"Legendary"}}]}}"##)
            }
            return json(#"{"results":{"bindings":[{"f":{"value":"http://www.wikidata.org/entity/Q7"},"fLabel":{"value":"Breaking Bad"},"imdb":{"value":"tt0903747"},"series":{"value":"2"},"day":{"value":"2008-01-20T00:00:00Z"}},{"f":{"value":"http://www.wikidata.org/entity/Q8"},"fLabel":{"value":"Argo"},"imdb":{"value":"tt1024648"},"series":{"value":"0"},"day":{"value":"2012-08-31T00:00:00Z"}}]}}"#)
        }
        let wikidata = Wikidata(http: web)
        let more = try await wikidata.makers(imdb: "tt1160419", kind: .movie)
        XCTAssertEqual(more.map(\.name), ["Cy Dao", "Star", "Ann Lee", "Legendary"])
        XCTAssertEqual(more[2].photo?.absoluteString, "https://commons.wikimedia.org/wiki/Special:FilePath/Ann%20Lee.jpg?width=330")
        let all = Maker.merge([Maker(.person, name: "Cy Dao", role: "Director"), Maker(.person, name: "Ann Lee", role: "Cast"), Maker(.person, name: "Di Fu", role: "Writer")], more)
        XCTAssertEqual(all.map(\.name), ["Cy Dao", "Ann Lee", "Star", "Di Fu", "Legendary"], "The leading role stays first")
        XCTAssertEqual(all[1].wikidata, "Q1")
        let work = try await wikidata.titles(by: all[0])
        XCTAssertEqual(work.map(\.kind), [.series, .movie])
        XCTAssertEqual(work.first?.year, "2008")
        XCTAssertTrue(query(web.asked().last!, "query")!.contains("NOT EXISTS { ?f wdt:P31 wd:Q21191270 }"), "No single episodes")
        _ = try await wikidata.biggest(.movie, in: Month(1994, 6))
        let asked = query(web.asked().last!, "query") ?? ""
        XCTAssertTrue(asked.contains(#"?d >= "1994-06-01T00:00:00Z"^^xsd:dateTime && ?d < "1994-07-01T00:00:00Z"^^xsd:dateTime"#), asked)
        XCTAssertTrue(asked.contains(#"?e < "1994-03-01T"#))
        let before = web.asked().count
        let year = try await wikidata.biggest(.movie, year: 2014)
        XCTAssertEqual(web.asked().count - before, 12)
        XCTAssertEqual(year.count, 2, "Each title once")
    }

    func testNetworks() {
        var browse = Browse(type: .shows, network: "Netflix")
        XCTAssertEqual(browse.path, "/tv/genres/all/all/all/netflix/all/popular-this-month")
        XCTAssertTrue(browse.isInCatalog)
        browse.network = "FX"
        XCTAssertFalse(browse.isInCatalog, "Simkl would answer with every network")
        let list = [Found(title: Title(kind: .series, ids: .init(imdb: "tt1"), name: "A"), network: "FX"), Found(title: Title(kind: .series, ids: .init(imdb: "tt2"), name: "B"), network: "AMC")]
        XCTAssertEqual(browse.apply(to: list).map(\.title.name), ["A"])
    }

    func testMakers() async throws {
        let web = FakeWeb { _ in json(#"{"meta":{"id":"tt1","name":"X","cast":["Ann Lee","Bo O&apos;Yi"],"director":["Cy Dao"],"writer":"Cy Dao, Di Fu"}}"#) }
        let details = try await Cinemeta(http: web).details(.movie, imdb: "tt1")
        XCTAssertEqual(details?.makers.map(\.name), ["Cy Dao", "Ann Lee", "Bo O'Yi", "Di Fu"])
        XCTAssertEqual(details?.makers.map(\.role), ["Director", "Cast", "Cast", "Writer"])
    }

    // MARK: The cache

    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testAnswersAreKeptThenRenewed() async throws {
        var body = "one"
        var fails = false
        final class Clock: @unchecked Sendable { var time = Date(timeIntervalSince1970: 1_800_000_000) }
        let clock = Clock()
        let web = FakeWeb { _ in fails ? nil : json(body) }
        let cache = CachingLoader(web, folder: folder(), now: { clock.time })
        func ask(_ id: String) async throws -> String {
            String(decoding: try await cache.load(URLRequest(url: URL(string: "https://data.simkl.in/a.json?client_id=\(id)")!)).body, as: UTF8.self)
        }
        var got = try await ask("x")
        XCTAssertEqual(got, "one")
        body = "two"
        got = try await ask("y")
        XCTAssertEqual(got, "one", "Kept, whoever asks")
        XCTAssertEqual(web.asked().count, 1)
        clock.time += 3700
        got = try await ask("x")
        XCTAssertEqual(got, "two")
        clock.time += 3700
        fails = true
        got = try await ask("x")
        XCTAssertEqual(got, "two", "An old copy is better than none")
    }

    func testAccountsAreNeverKept() {
        func kept(_ url: String, _ method: String = "GET") -> Bool {
            var request = URLRequest(url: URL(string: url)!)
            request.httpMethod = method
            return CachingLoader.lifetime(of: request) != nil
        }
        XCTAssertFalse(kept("https://api.simkl.com/sync/all-items/shows"))
        XCTAssertFalse(kept("https://api.simkl.com/sync/activities"))
        XCTAssertFalse(kept("https://api.simkl.com/oauth2/token", "POST"))
        XCTAssertFalse(kept("https://api.simkl.com/oauth/pin/AB12C"))
        XCTAssertTrue(kept("https://api.simkl.com/movies/12"))
        XCTAssertTrue(kept("https://api.simkl.com/movies/genres/all/movies/all/2019/voted"))
    }
}
