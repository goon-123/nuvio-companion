import Foundation

/// Someone, or a company, that made a title. Tapping one shows what else they made.
public struct Maker: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case person, studio }
    public var kind: Kind
    public var name: String
    /// "Director", "Writer" or the part played.
    public var role: String?
    public var photo: URL?

    public init(_ kind: Kind, name: String, role: String? = nil, photo: URL? = nil) {
        self.kind = kind
        self.name = name
        self.role = role
        self.photo = photo
    }

    public var id: String { "\(kind.rawValue):\(name)" }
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
        all = all.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
