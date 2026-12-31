import XCTest
@testable import CompanionKit

final class SimklTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testNewSignIn() async throws {
        var approved = false
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/oauth2/device":
                XCTAssertEqual(form(request)["scope"], "media:read media:write")
                return json(#"{"device_code":"dev","user_code":"ABCD-EFGH","verification_uri":"https://simkl.com/pin","verification_uri_complete":"https://simkl.com/pin/ABCD-EFGH","expires_in":900,"interval":5}"#)
            case "/oauth2/token":
                XCTAssertEqual(form(request)["device_code"], "dev")
                return approved ? json(#"{"access_token":"a1","refresh_token":"r1","expires_in":604800}"#) : json(#"{"error":"authorization_pending"}"#, 400)
            default: return nil
            }
        }
        let tokens = MemoryTokens()
        let simkl = Simkl(clientID: "id", http: web, store: tokens, now: { [start] in start })
        let code = try await simkl.startSignIn()
        XCTAssertEqual(code.code, "ABCD-EFGH")
        XCTAssertEqual(code.page.absoluteString, "https://simkl.com/pin/ABCD-EFGH")
        let early = try await simkl.checkSignIn(code)
        XCTAssertFalse(early)
        approved = true
        let done = try await simkl.checkSignIn(code)
        XCTAssertTrue(done)
        XCTAssertEqual(tokens.token, SimklToken(access: "a1", refresh: "r1", expiresAt: start.addingTimeInterval(604_800)))
    }

    func testOlderClientIDsUseTheFirstSignIn() async throws {
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/oauth2/device": return json(#"{"error":"invalid_client"}"#, 401)
            case "/oauth/pin": return json(#"{"result":"OK","device_code":"DEVICE_CODE","user_code":"AB12C","verification_url":"https://simkl.com/pin/","expires_in":900,"interval":5}"#)
            case "/oauth/pin/AB12C": return json(#"{"result":"OK","access_token":"old"}"#)
            default: return nil
            }
        }
        let tokens = MemoryTokens()
        let simkl = Simkl(clientID: "id", http: web, store: tokens)
        let done = try await simkl.checkSignIn(try await simkl.startSignIn())
        XCTAssertTrue(done)
        XCTAssertEqual(tokens.token, SimklToken(access: "old"))
    }

    func testWrongClientIDIsNamed() async {
        let web = FakeWeb { $0.url!.path == "/oauth/pin" ? json(#"{"error":"client_id_failed"}"#, 412) : json(#"{"error":"invalid_client"}"#, 401) }
        await assertThrows(SimklError.unknownClientID) { try await Simkl(clientID: "x", http: web, store: MemoryTokens()).startSignIn() }
        await assertThrows(SimklError.noClientID) { try await Simkl(clientID: "", http: web, store: MemoryTokens()).startSignIn() }
    }

    private static let shows = #"{"shows":[{"status":"watching","last_watched_at":"2026-12-30T20:00:00Z","last_watched":"S02E03","next_to_watch":"S02E04","watched_episodes_count":10,"total_episodes_count":62,"user_rating":null,"show":{"title":"Breaking Bad","year":2008,"poster":"97/978264e8bbc2303","ids":{"simkl":11121,"imdb":"tt0903747","tmdb":"1396"}}}]}"#
    private static let anime = #"{"anime":[{"status":"watching","last_watched_at":"2026-12-31T20:00:00Z","next_to_watch":"E03","anime_type":"tv","show":{"title":"Black Clover Second Season","ids":{"simkl":2829490,"imdb":"tt7441658"}},"seasons":[{"number":1,"episodes":[{"number":1,"tvdb":{"season":5,"episode":1}},{"number":2,"tvdb":{"season":5,"episode":2}}]}]},{"status":"completed","anime_type":"movie","show":{"title":"Your Name","ids":{"simkl":5,"imdb":"tt5311514"}}}]}"#

    func testFirstSyncThenOnlyChanges() async throws {
        var stage = 0
        let web = FakeWeb { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer t")
            switch request.url!.path {
            case "/sync/activities":
                return json(stage < 2 ? #"{"all":"A","tv_shows":{"removed_from_list":"1"}}"# : #"{"all":"B","tv_shows":{"removed_from_list":"2"}}"#)
            case "/sync/all-items/shows": return json(Self.shows)
            case "/sync/all-items/anime": return json(Self.anime)
            case "/sync/all-items/movies": return json("null")
            case "/sync/playback":
                return json(#"[{"progress":43.2,"paused_at":"2026-12-31T21:00:00Z","type":"movie","movie":{"title":"Heat","ids":{"simkl":7,"imdb":"tt0113277"}}},{"progress":10,"episode":{"title":"No number"},"show":{"title":"x","ids":{"simkl":8}}}]"#)
            case "/sync/all-items" where query(request, "extended") == "simkl_ids_only":
                return json(#"{"anime":[{"show":{"ids":{"simkl":2829490}}},{"show":{"ids":{"simkl":5}}}]}"#)
            case "/sync/all-items":
                XCTAssertEqual(query(request, "date_from"), "A")
                return json("[]")
            default: return nil
            }
        }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        let first = try await simkl.sync(SimklLibrary())
        XCTAssertEqual(first.items.count, 3)
        XCTAssertEqual(first.items.first { $0.title.name == "Your Name" }?.title.kind, .movie)
        XCTAssertEqual(first.items(.watching).map(\.title.name), ["Black Clover Second Season", "Breaking Bad"])
        XCTAssertEqual(first.items(.watching)[0].next?.code, "S5 E3", "Counted on from the season other catalogs use")
        XCTAssertEqual(first.items(.watching)[1].next?.code, "S2 E4")
        XCTAssertEqual(first.upNext.map(\.title.name), ["Heat", "Black Clover Second Season", "Breaking Bad"])

        stage = 1
        let count = web.asked().count
        let same = try await simkl.sync(first)
        XCTAssertEqual(web.asked().count, count + 1, "Nothing changed: one request")
        XCTAssertEqual(same.items.count, 3)

        stage = 2
        let later = try await simkl.sync(first)
        XCTAssertEqual(Set(later.items.map(\.title.name)), ["Black Clover Second Season", "Your Name"], "Breaking Bad was taken off the list")
        XCTAssertEqual(later.watermark, "B")

        // Survives being saved.
        let saved = try JSONDecoder().decode(SimklLibrary.self, from: JSONEncoder().encode(later))
        XCTAssertEqual(saved.items, later.items)
    }

    func testRenewsTheSignInOnceAndNoticesWhenItEnds() async throws {
        let web = FakeWeb { request in
            if request.url!.path == "/oauth2/token" { return json(#"{"access_token":"new","expires_in":604800}"#) }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer new" ? json(#"{"all":"A"}"#) : json("{}", 401)
        }
        let tokens = MemoryTokens(.init(access: "old", refresh: "r", expiresAt: start.addingTimeInterval(30 * 86_400)))
        let simkl = Simkl(clientID: "id", http: web, store: tokens, now: { [start] in start })
        _ = try await simkl.sync(SimklLibrary(watermark: "A"))
        XCTAssertEqual(tokens.token?.access, "new")
        XCTAssertEqual(tokens.token?.refresh, "r", "Simkl may leave out the one that stays the same")

        let ended = MemoryTokens(.init(access: "old"))
        await assertThrows(SimklError.signedOut) { try await Simkl(clientID: "id", http: web, store: ended).sync(SimklLibrary()) }
        XCTAssertNil(ended.token)

        let used = FakeWeb { _ in json(#"{"error":"user_limit_exceeded"}"#, 429) }
        await assertThrows(SimklError.dailyLimit) { try await Simkl(clientID: "id", http: used, store: MemoryTokens(.init(access: "t"))).sync(SimklLibrary()) }
    }

    func testTrendingAndRelated() async throws {
        let web = FakeWeb { request in
            switch request.url!.path {
            case "/discover/trending/tv/week_100.json":
                XCTAssertEqual(request.url!.host, "data.simkl.in")
                return json(#"[{"title":"Harry Potter","poster":"21/2147497789b8818986","fanart":null,"ids":{"simkl_id":2140963,"imdb":"tt13918446","tmdb":"224377"},"release_date":"12/26/2026","ratings":{"imdb":{"rating":8.1}},"runtime":"55m"},{"title":"No ids Nuvio knows","ids":{"simkl_id":1}}]"#)
            case "/redirect":
                return HTTPResponse(status: 301, body: Data(), headers: ["location": "https://simkl.com/tv/11121/breaking-bad"])
            case "/tv/11121":
                return json(#"{"users_recommendations":[{"title":"Dexter","type":"tv","ids":{"simkl":2,"imdb":"tt0773262"}}],"similar":[{"title":"Dexter","type":"tv","ids":{"simkl":2,"imdb":"tt0773262"}},{"title":"El Camino","type":"movie","ids":{"simkl":3,"imdb":"tt9243946"}}]}"#)
            default: return nil
            }
        }
        let simkl = Simkl(clientID: "", http: web, store: MemoryTokens())
        let trending = try await simkl.trending(.shows)
        XCTAssertEqual(trending.map(\.name), ["Harry Potter"])
        XCTAssertEqual(trending[0].year, "2026")
        XCTAssertEqual(trending[0].poster?.absoluteString, "https://simkl.in/posters/21/2147497789b8818986_m.webp")
        let related = try await simkl.related(to: Title(kind: .series, ids: .init(imdb: "tt0903747"), name: "Breaking Bad"))
        XCTAssertEqual(related.map(\.name), ["Dexter", "El Camino"])
        XCTAssertEqual(related.map(\.kind), [.series, .movie])
    }

    func testAddingToAList() async throws {
        let web = FakeWeb { _ in json("{}") }
        let simkl = Simkl(clientID: "id", http: web, store: MemoryTokens(.init(access: "t")))
        try await simkl.add(Title(kind: .movie, ids: .init(imdb: "tt0113277"), name: "Heat"), to: .plantowatch)
        let sent = web.asked()[0]
        XCTAssertEqual(sent.url!.path, "/sync/add-to-list")
        let body = try JSONSerialization.jsonObject(with: sent.httpBody!) as! [String: [[String: Any]]]
        XCTAssertEqual(body["movies"]?[0]["to"] as? String, "plantowatch")
        XCTAssertEqual((body["movies"]?[0]["ids"] as? [String: String])?["imdb"], "tt0113277")
    }
}
