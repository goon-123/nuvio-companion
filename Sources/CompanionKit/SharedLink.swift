import Foundation

/// A title's page on another site, as shared from its app or copied from a browser.
public enum SharedLink: Equatable, Sendable {
    case imdb(String)
    case tmdb(String, Title.Kind)
    case simkl(Int, anime: Bool, kind: Title.Kind)
    /// The site's address has only the title's name in it.
    case name(String)

    /// Finds the first link this app understands. Apps often share a sentence with the link inside.
    public static func find(in text: String) -> SharedLink? {
        for word in text.split(whereSeparator: \.isWhitespace) {
            if let match = String(word).wholeMatch(of: /tt\d{6,10}/) { return .imdb(String(match.0)) }
            guard let start = word.range(of: "http", options: .caseInsensitive), let url = URL(string: String(word[start.lowerBound...])),
                  let link = SharedLink(url) else { continue }
            return link
        }
        return nil
    }

    public init?(_ url: URL) {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        func on(_ site: String) -> Bool { host == site || host.hasSuffix("." + site) }

        if on("imdb.com") {
            guard let id = path.first(where: { $0.wholeMatch(of: /tt\d{6,10}/) != nil }) else { return nil }
            self = .imdb(id)
        } else if on("themoviedb.org"), path.count >= 2 {
            // "movie/120-the-lord-of-the-rings", sometimes with a language in front.
            guard let index = path.firstIndex(where: { $0 == "movie" || $0 == "tv" }), index + 1 < path.count,
                  let id = path[index + 1].prefixMatch(of: /\d+/) else { return nil }
            self = .tmdb(String(id.0), path[index] == "movie" ? .movie : .series)
        } else if on("simkl.com"), path.count >= 2, let id = Int(path[1]) {
            switch path[0] {
            case "movies": self = .simkl(id, anime: false, kind: .movie)
            case "tv": self = .simkl(id, anime: false, kind: .series)
            case "anime": self = .simkl(id, anime: true, kind: .series)
            default: return nil
            }
        } else if on("trakt.tv"), path.count >= 2, path[0] == "movies" || path[0] == "shows" {
            self = .name(Self.words(path[1]))
        } else if on("letterboxd.com"), let index = path.firstIndex(of: "film"), index + 1 < path.count {
            self = .name(Self.words(path[index + 1]))
        } else {
            return nil
        }
    }

    /// "the-matrix-1999" → "the matrix": the year at the end isn't in the name.
    static func words(_ slug: String) -> String {
        var parts = slug.split(separator: "-").map(String.init)
        if parts.count > 1, let last = parts.last, last.wholeMatch(of: /(19|20)\d\d/) != nil { parts.removeLast() }
        return parts.joined(separator: " ")
    }
}
