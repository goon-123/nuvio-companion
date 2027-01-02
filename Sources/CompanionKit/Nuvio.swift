import Foundation

/// How Nuvio on the TV is told what to open.
public enum Nuvio {
    /// Nuvio's own link. It opens the title's page; it can't name an episode.
    public static func link(for title: Title) -> String? {
        let kind = title.kind == .movie ? "movie" : "series"
        if let imdb = title.ids.imdb { return "nuvio://\(kind)/\(imdb)" }
        if let tmdb = title.ids.tmdb { return "nuvio://tmdb/\(kind)/\(tmdb)" }
        return nil
    }

    // MARK: Over USB debugging

    static let activity = "com.nuvio.tv.MainActivity"
    public static let findCommand = "cmd package query-activities --brief -a android.intent.action.VIEW -d nuvio://open"

    /// The app's screen that opens Nuvio links, from what `findCommand` printed. Nuvio's builds and forks have
    /// different package names, so it's looked up.
    public static func component(in output: String) -> String? {
        let found = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.wholeMatch(of: /[A-Za-z0-9_.]+\/[A-Za-z0-9_.$]+/) != nil }
            .map { line -> String in
                let parts = line.split(separator: "/", maxSplits: 1).map(String.init)
                return parts[1].hasPrefix(".") ? "\(parts[0])/\(parts[0])\(parts[1])" : line
            }
        return found.first { $0.hasSuffix("/" + activity) } ?? found.first
    }

    /// Opens the title's streams, with what Nuvio's own "Continue Watching" cards on the home screen send. If
    /// Nuvio's Auto Stream Selection is on, it starts playing from there.
    public static func playCommand(_ title: Title, episode: Episode?, component: String) -> String? {
        guard let imdb = title.ids.imdb, title.kind == .movie || episode != nil else { return openCommand(title, component: component) }
        // NEW_TASK | CLEAR_TOP | CLEAR_TASK: Nuvio starts over with this title, whatever it was showing.
        var parts = ["am start -n \(quote(component)) -f 0x14008000", "--es launchMode stream", "--es contentId \(quote(imdb))"]
        if let episode, title.kind == .series {
            parts += ["--es contentType series", "--es videoId \(quote("\(imdb):\(episode.season):\(episode.number)"))",
                      "--ei season \(episode.season)", "--ei episode \(episode.number)"]
            if let name = episode.name, !name.isEmpty { parts.append("--es episodeTitle \(quote(name))") }
        } else {
            parts += ["--es contentType movie", "--es videoId \(quote(imdb))"]
        }
        parts.append("--es name \(quote(title.name))")
        if let poster = title.poster { parts.append("--es poster \(quote(poster.absoluteString))") }
        if let background = title.background { parts.append("--es backdrop \(quote(background.absoluteString))") }
        return parts.joined(separator: " ")
    }

    /// Opens the title's page.
    public static func openCommand(_ title: Title, component: String) -> String? {
        link(for: title).map { "am start -n \(quote(component)) -f 0x14008000 -a android.intent.action.VIEW -d \(quote($0))" }
    }

    /// Plays a trailer in the TV's YouTube app.
    public static func trailerCommand(_ trailer: Trailer) -> String {
        "am start -f 0x10000000 -a android.intent.action.VIEW -d \(quote(trailer.link))"
    }

    public static let wakeCommand = "input keyevent 224"

    static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''").replacingOccurrences(of: "\n", with: " ") + "'"
    }
}
