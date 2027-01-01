import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The free database behind Wikipedia. It knows who made a title, what else they made, and what came out when.
public struct Wikidata: Sendable {
    private let http: HTTPLoading
    public init(http: HTTPLoading) { self.http = http }

    private static let series = "wd:Q5398426 wd:Q1259759 wd:Q581714 wd:Q63952888 wd:Q117467246"
    private static let films = "wd:Q11424 wd:Q202866 wd:Q29168811 wd:Q20650540 wd:Q506240"
    private static let names = #"SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". }"#

    /// The directors, or creators of a series, then the best known of the cast, then the studios.
    public func makers(imdb: String, kind: Title.Kind) async throws -> [Maker] {
        guard imdb.wholeMatch(of: /tt\d+/) != nil else { return [] }
        let lead = kind == .movie ? "wdt:P57" : "wdt:P170"
        let rows = try await ask("""
        SELECT ?role ?who ?whoLabel ?photo ?n WHERE { ?f wdt:P345 "\(imdb)".
        { ?f wdt:P272 ?who. BIND("studio" AS ?role) OPTIONAL { ?who wdt:P154 ?photo } }
        UNION { ?f \(lead) ?who. BIND("lead" AS ?role) OPTIONAL { ?who wdt:P18 ?photo } }
        UNION { ?f wdt:P161 ?who. BIND("cast" AS ?role) OPTIONAL { ?who wdt:P18 ?photo } }
        OPTIONAL { ?who wikibase:sitelinks ?n } \(Self.names) }
        """)
        var seen = Set<String>()
        let all = rows.sorted { ($0["n"].flatMap(Int.init) ?? 0) > ($1["n"].flatMap(Int.init) ?? 0) }.compactMap { row -> (String, Maker)? in
            // Someone without an English name comes with only their number.
            guard let role = row["role"], let who = row["who"]?.split(separator: "/").last.map(String.init), let name = row["whoLabel"], name != who,
                  seen.insert("\(role) \(who)").inserted else { return nil }
            let title = role == "lead" ? (kind == .movie ? "Director" : "Creator") : role == "cast" ? "Cast" : nil
            return (role, Maker(role == "studio" ? .studio : .person, name: name, role: title, photo: Self.picture(row["photo"]), wikidata: who))
        }
        return ["lead", "cast", "studio"].flatMap { role in all.filter { $0.0 == role }.prefix(role == "cast" ? 24 : 8).map(\.1) }
    }

    /// Everything someone made, the best known first. Single episodes have entries of their own there and are left out.
    public func titles(by maker: Maker) async throws -> [Title] {
        guard let id = maker.wikidata, id.wholeMatch(of: /Q\d+/) != nil else { return [] }
        let link = maker.kind == .studio ? "wdt:P272" : "wdt:P57|wdt:P58|wdt:P161|wdt:P170|wdt:P1431"
        let rows = try await ask("""
        SELECT ?f ?fLabel ?imdb ?n ?day ?series WHERE { { SELECT ?f ?imdb ?n (MIN(?d) AS ?day) (COUNT(?s) AS ?series) WHERE {
        ?f \(link) wd:\(id). ?f wdt:P345 ?imdb; wikibase:sitelinks ?n.
        FILTER NOT EXISTS { ?f wdt:P31 wd:Q21191270 }
        OPTIONAL { ?f wdt:P577|wdt:P580 ?d } OPTIONAL { ?f wdt:P31 ?s. VALUES ?s { \(Self.series) } } }
        GROUP BY ?f ?imdb ?n ORDER BY DESC(?n) LIMIT 150 } \(Self.names) } ORDER BY DESC(?n)
        """)
        return titles(rows) { ($0["series"].flatMap(Int.init) ?? 0) > 0 ? .series : .movie }
    }

    /// The best known movies that came out in a month, or series that began in it.
    public func biggest(_ kind: Title.Kind, in month: Month) async throws -> [Title] {
        // One that came out well before somewhere else isn't new.
        titles(try await released(kind, in: month, after: month.adding(-3).first, atLeast: 5)) { _ in kind }
    }

    /// The same for a whole year. Asked at once it takes the database very long, so it's asked by month, a few at a time.
    public func biggest(_ kind: Title.Kind, year: Int) async throws -> [Title] {
        let rows = try await withThrowingTaskGroup(of: [[String: String]].self) { group in
            var out: [[String: String]] = []
            for month in 1...12 {
                if month > 4, let some = try await group.next() { out += some }
                group.addTask { try await released(kind, in: Month(year, month), after: Day(year, 1, 1), atLeast: kind == .movie ? 25 : 12) }
            }
            for try await some in group { out += some }
            return out
        }
        func count(_ row: [String: String]) -> Int { row["n"].flatMap(Int.init) ?? 0 }
        return titles(rows.sorted { count($0) > count($1) }) { _ in kind }
    }

    private func released(_ kind: Title.Kind, in month: Month, after: Day, atLeast links: Int) async throws -> [[String: String]] {
        func time(_ day: Day) -> String { String(format: "\"%04d-%02d-%02dT00:00:00Z\"^^xsd:dateTime", day.year, day.month, day.day) }
        let date = kind == .movie ? "wdt:P577" : "wdt:P580"
        return try await ask("""
        PREFIX hint: <http://www.bigdata.com/queryHints#>
        SELECT ?f ?fLabel ?imdb ?n ?day WHERE { { SELECT ?f ?imdb ?n (MIN(?d) AS ?day) WHERE {
        ?f \(date) ?d. hint:Prior hint:rangeSafe true. FILTER(?d >= \(time(month.first)) && ?d < \(time(month.adding(1).first)))
        ?f wikibase:sitelinks ?n. hint:Prior hint:rangeSafe true. FILTER(?n > \(links)) ?f wdt:P345 ?imdb.
        FILTER EXISTS { ?f wdt:P31 ?t. VALUES ?t { \(kind == .movie ? Self.films : Self.series) } }
        FILTER NOT EXISTS { ?f \(date) ?e. FILTER(?e < \(time(after))) } }
        GROUP BY ?f ?imdb ?n ORDER BY DESC(?n) LIMIT 30 } \(Self.names) } ORDER BY DESC(?n)
        """)
    }

    private func titles(_ rows: [[String: String]], _ kind: ([String: String]) -> Title.Kind) -> [Title] {
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let imdb = row["imdb"], imdb.hasPrefix("tt"), let name = row["fLabel"], name != row["f"]?.split(separator: "/").last.map(String.init),
                  seen.insert(imdb).inserted else { return nil }
            return Title(kind: kind(row), ids: .init(imdb: imdb), name: name, year: Day(row["day"]).map { String($0.year) })
        }
    }

    /// The file's page name with a width gives a small picture, also for a drawing.
    private static func picture(_ text: String?) -> URL? {
        text.flatMap { URL(string: $0.replacingOccurrences(of: "http://", with: "https://") + "?width=330") }
    }

    private func ask(_ query: String) async throws -> [[String: String]] {
        var parts = URLComponents(string: "https://query.wikidata.org/sparql")!
        parts.percentEncodedQuery = "query=" + Cinemeta.escape(query.split(separator: "\n").joined(separator: " "))
        var request = URLRequest(url: parts.url!)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue(WebLoader.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 40
        let response = try await http.load(request)
        guard response.status == 200 else { throw ServiceError("Wikidata answered \(response.status). Try again in a moment.") }
        struct Answer: Decodable {
            struct Results: Decodable { let bindings: [[String: Value]] }
            struct Value: Decodable { let value: String }
            let results: Results
        }
        return try JSONDecoder().decode(Answer.self, from: response.body).results.bindings.map { $0.mapValues(\.value) }
    }
}
