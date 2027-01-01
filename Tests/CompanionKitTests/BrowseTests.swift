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
            case "/movies/genres/all/movies/all/2025/voted", "/movies/genres/all/movies/all/2014/voted":
                json(#"[{"title":"Interstellar","date":"2014-11-05T00:00:00-05:00","ids":{"simkl_id":4,"tmdb":"4"},"ratings":{}},{"title":"Mickey 17","date":"2025-03-07T00:00:00-05:00","ids":{"simkl_id":5,"tmdb":"5"},"ratings":{}}]"#)
            default: nil
            }
        }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let new = try await simkl.biggest(.movies, in: Month(2026, 5))
        XCTAssertEqual(new.count, 12)
        XCTAssertEqual(new.first?.title.name, "M12")
        let sparse = try await simkl.biggest(.movies, in: Month(2025, 3))
        XCTAssertEqual(sparse.map(\.title.name), ["Mickey 17"], "A calendar month without the known movies isn't used")
        let old = try await simkl.biggest(.movies, in: Month(2014, 11))
        XCTAssertEqual(old.map(\.title.name), ["Interstellar"])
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
        let web = FakeWeb { _ in json(#"{"meta":{"id":"tt1","name":"X","cast":["Ann Lee","Bo Yi"],"director":["Cy Dao"],"writer":"Cy Dao, Di Fu"}}"#) }
        let details = try await Cinemeta(http: web).details(.movie, imdb: "tt1")
        XCTAssertEqual(details?.makers.map(\.name), ["Cy Dao", "Ann Lee", "Bo Yi", "Di Fu"])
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
