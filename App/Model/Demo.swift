import CompanionKit
import Foundation

/// For screenshots: the public catalogs are real, the Simkl library is made up.
struct DemoWeb: HTTPLoading {
    private let web = WebLoader()

    func load(_ request: URLRequest) async throws -> HTTPResponse {
        guard let path = request.url?.path, path.hasPrefix("/sync/") else { return try await web.load(request) }
        let body: String
        switch path {
        case "/sync/activities": body = #"{"all":"A"}"#
        case "/sync/all-items/shows": body = Self.shows
        case "/sync/all-items/movies": body = Self.movies
        case "/sync/playback": body = Self.paused
        default: body = "null"
        }
        return HTTPResponse(status: 200, body: Data(body.utf8))
    }

    private static let shows = """
    {"shows":[
    {"status":"watching","last_watched_at":"2026-12-30T21:00:00Z","last_watched":"S02E03","next_to_watch":"S02E04","watched_episodes_count":10,"total_episodes_count":62,"seasons":[{"number":1,"episodes":[{"number":1},{"number":2},{"number":3},{"number":4},{"number":5},{"number":6},{"number":7}]},{"number":2,"episodes":[{"number":1},{"number":2},{"number":3}]}],"show":{"title":"Breaking Bad","year":2008,"ids":{"simkl":11121,"imdb":"tt0903747","tmdb":"1396"}}},
    {"status":"watching","last_watched_at":"2026-12-28T21:00:00Z","last_watched":"S01E02","next_to_watch":"S01E03","watched_episodes_count":2,"total_episodes_count":8,"show":{"title":"Harry Potter","year":2026,"poster":"21/2147497789b8818986","ids":{"simkl":2140963,"imdb":"tt13918446","tmdb":"224377"}}},
    {"status":"watching","last_watched_at":"2026-12-27T21:00:00Z","last_watched":"S06E06","next_to_watch":"S06E07","watched_episodes_count":56,"total_episodes_count":60,"show":{"title":"Only Murders in the Building","year":2021,"ids":{"simkl":1578542,"imdb":"tt11691774"}}},
    {"status":"watching","last_watched_at":"2026-12-26T22:00:00Z","watched_episodes_count":1,"total_episodes_count":4,"show":{"title":"A Show Without a Cover","year":2026,"ids":{"simkl":99999999}}},
    {"status":"plantowatch","added_to_watchlist_at":"2026-12-26T21:00:00Z","show":{"title":"The Pitt","year":2025,"ids":{"simkl":2416005,"imdb":"tt31938062"}}},
    {"status":"completed","last_watched_at":"2026-12-20T21:00:00Z","last_watched":"S01E05","watched_episodes_count":5,"total_episodes_count":5,"user_rating":10,"show":{"title":"Chernobyl","year":2019,"ids":{"imdb":"tt7366338"}}}]}
    """
    private static let movies = """
    {"movies":[
    {"status":"completed","last_watched_at":"2026-12-28T21:00:00Z","user_rating":9,"movie":{"title":"Interstellar","year":2014,"ids":{"imdb":"tt0816692"}}},
    {"status":"plantowatch","added_to_watchlist_at":"2026-12-27T21:00:00Z","movie":{"title":"Heat","year":1995,"ids":{"imdb":"tt0113277"}}}]}
    """
    private static let paused = """
    [{"progress":43.2,"paused_at":"2026-12-31T00:00:00Z","type":"movie","movie":{"title":"Inception","year":2010,"ids":{"imdb":"tt1375666"}}}]
    """
}

final class DemoTokens: SimklTokenStore {
    func load() -> SimklToken? { SimklToken(access: "demo") }
    func save(_ token: SimklToken?) {}
}
