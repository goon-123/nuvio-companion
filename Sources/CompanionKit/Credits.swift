import Foundation

/// Someone, or a company, that made a title. Tapping one shows what else they made.
public struct Maker: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case person, studio }
    public var kind: Kind
    public var name: String
    /// "Director", "Writer" or the part played.
    public var role: String?
    public var photo: URL?
    /// Wikidata's number for them, like "Q25191".
    public var wikidata: String?

    public init(_ kind: Kind, name: String, role: String? = nil, photo: URL? = nil, wikidata: String? = nil) {
        self.kind = kind
        self.name = name
        self.role = role
        self.photo = photo
        self.wikidata = wikidata
    }

    public var id: String { "\(kind.rawValue):\(name)" }

    /// The two lists don't always write a name the same way: "Bong Joon Ho" and "Bong Joon-ho" are one person.
    private var key: String {
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).filter(\.isLetter)
        return "\(kind.rawValue):\(plain.isEmpty ? name : plain)"
    }

    /// The catalog has the leading roles in order but few of them; the other list has more, with photos.
    public static func merge(_ catalog: [Maker], _ more: [Maker]) -> [Maker] {
        let known = Dictionary(more.map { ($0.key, $0) }) { a, _ in a }
        let full = catalog.map { maker -> Maker in
            guard let found = known[maker.key] else { return maker }
            var maker = maker
            maker.photo = found.photo
            maker.wikidata = found.wikidata
            return maker
        }
        var seen = Set<String>()
        func named(_ role: String, _ list: [Maker]) -> [Maker] { list.filter { $0.role == role } }
        return (named("Director", full) + named("Director", more) + named("Creator", more) + named("Cast", full) + named("Cast", more)
            + named("Writer", full) + more.filter { $0.kind == .studio }).filter { seen.insert($0.key).inserted }
    }
}

/// Names, whether they come as a list, as one text or not at all.
struct Names: Decodable {
    var all: [String] = []
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let list = try? value.decode(Lossy<String>.self) {
            all = list.items
        } else if let text = try? value.decode(String.self) {
            all = text.split(separator: ",").map(String.init)
        }
        all = all.map { $0.replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
