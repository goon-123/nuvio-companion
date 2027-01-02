import XCTest
@testable import CompanionKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class EndlessTests: XCTestCase {
    private func title(_ id: Int) -> Title { Title(kind: .movie, ids: .init(imdb: "tt\(id)", simkl: id), name: "\(id)") }

    func testPopularGoesOnInTheOtherCatalog() async throws {
        var fails = true
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/discover/trending/movies/month_500.json":
                return json(#"[{"title":"1","ids":{"simkl_id":1,"imdb":"tt1"}},{"title":"2","ids":{"simkl_id":2,"imdb":"tt2"}}]"#)
            case "/catalog/movie/top.json": return json(#"{"metas":[{"id":"tt2","name":"2"},{"id":"tt3","name":"3"}]}"#)
            case "/catalog/movie/top/skip=50.json":
                if fails { fails = false; return json("", 500) }
                return json(#"{"metas":[{"id":"tt4","name":"4"}]}"#)
            case "/catalog/movie/top/skip=100.json": return json(#"{"metas":[]}"#)
            default: return nil
            }
        }
        let list = Endless(.popular([.movies]), after: [title(1)], simkl: Simkl(clientID: "", http: web, store: MemoryTokens()), catalog: Cinemeta(http: web))
        func next() async throws -> [String] { try await list.next().map(\.name) }
        var names = try await next()
        XCTAssertEqual(names, ["2"], "1 was there already")
        names = try await next()
        XCTAssertEqual(names, ["3"])
        do { _ = try await next(); XCTFail("The catalog didn't answer") } catch {}
        names = try await next()
        XCTAssertEqual(names, ["4"], "Trying again goes on where it stopped")
        names = try await next()
        XCTAssertEqual(names, [])
        let isDone = await list.isDone
        XCTAssertTrue(isDone)
    }

    func testLikeFollowsWhatItFinds() async throws {
        let related = ["/movies/1": [2, 3], "/movies/2": [1, 4], "/movies/3": [], "/movies/4": [2]]
        let web = FakeWeb { request in
            related[request.url!.path].map { ids in
                json(#"{"similar":["# + ids.map { #"{"title":"\#($0)","type":"movie","ids":{"simkl":\#($0),"imdb":"tt\#($0)"}}"# }.joined(separator: ",") + "]}")
            }
        }
        let list = Endless(.like([title(1)]), after: [title(1)], simkl: Simkl(clientID: "", http: web, store: MemoryTokens()), catalog: Cinemeta(http: web))
        var found: [String] = []
        for _ in 0..<9 { found += try await list.next().map(\.name) }
        XCTAssertEqual(found, ["2", "3", "4"])
        let isDone = await list.isDone
        XCTAssertTrue(isDone)
    }
}
