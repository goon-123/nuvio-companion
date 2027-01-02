import Foundation

/// What's on the TV's screen, as Android describes it to apps that read the screen aloud.
struct TVScreen {
    struct Item: Equatable {
        var label: String
        var left, top, right, bottom: Int
        var isFocused, isFocusable: Bool
        var midX: Int { (left + right) / 2 }
        var midY: Int { (top + bottom) / 2 }
        var height: Int { bottom - top }
        func contains(_ other: Item) -> Bool { (left...right).contains(other.midX) && (top...bottom).contains(other.midY) }
    }

    enum Step: Equatable { case left(Int), right(Int), press, notThere }

    static let readCommand = "uiautomator dump /data/local/tmp/companion.xml >/dev/null 2>&1 && cat /data/local/tmp/companion.xml; rm -f /data/local/tmp/companion.xml"

    /// "Trailer" in the languages Nuvio writes it in, without accents.
    static let trailerWords = ["trailer", "trejler", "bande-annonce", "elozetes", "zwiastun", "anonsa", "napovednik", "fragman", "трейл", "треил", "τρειλερ",
                               "إعلان", "اعلان", "ট্রেইলার", "ट्रेलर", "טריילר", "予告", "预告", "預告", "ட்ரெய்லர்"]

    let items: [Item]

    init(_ xml: String) {
        items = xml.matches(of: /<node [^>]*>/).compactMap { match in
            let node = String(match.output)
            func value(_ name: String) -> String {
                guard let start = node.range(of: " \(name)=\"") else { return "" }
                return String(node[start.upperBound...].prefix { $0 != "\"" })
            }
            let edges = value("bounds").split { !$0.isNumber && $0 != "-" }.compactMap { Int($0) }
            guard edges.count == 4, edges[2] > edges[0], edges[3] > edges[1] else { return nil }
            let description = value("content-desc")
            return Item(label: description.isEmpty ? value("text") : description, left: edges[0], top: edges[1], right: edges[2], bottom: edges[3],
                        isFocused: value("focused") == "true", isFocusable: value("focusable") == "true")
        }
    }

    /// How to get from the selected button to the one in the same row that says one of these words.
    func step(to words: [String]) -> Step {
        func isInside(_ a: Item, _ b: Item) -> Bool { a.right - a.left < b.right - b.left }
        guard let here = items.filter(\.isFocused).min(by: isInside) else { return .notThere }
        let row = items.filter { $0.isFocusable && abs($0.midY - here.midY) < here.height / 2 && $0.height < here.height * 2 }
        let named = items.filter { item in
            let label = item.label.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.contains { label.contains($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
        }
        guard let goal = named.lazy.compactMap({ name in row.filter { $0.contains(name) }.min(by: isInside) }).first else { return .notThere }
        if goal == here { return .press }
        let low = min(goal.midX, here.midX), high = max(goal.midX, here.midX)
        let count = Set(row.map(\.midX).filter { $0 > low && $0 < high }).count + 1
        return goal.midX > here.midX ? .right(count) : .left(count)
    }
}
