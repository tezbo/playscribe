import Foundation

/// The one formatter for text that comes from data (the feed, the catalogue), so it reads like the text in code:
/// curly apostrophes, never straight ones (copy-lint-feed-strings; #800 did genres). Web addresses inside the text
/// are left exactly as they are, because changing them would break the link.
enum DisplayText {
    static func curly(_ s: String) -> String {
        guard s.contains("'") else { return s }
        var out = ""; out.reserveCapacity(s.utf8.count)
        var rest = Substring(s)
        while let r = rest.range(of: #"https?://[^\s)\]]+"#, options: .regularExpression) {
            out += rest[..<r.lowerBound].replacingOccurrences(of: "'", with: "\u{2019}")
            out += rest[r]
            rest = rest[r.upperBound...]
        }
        out += rest.replacingOccurrences(of: "'", with: "\u{2019}")
        return out
    }
    static func curly(_ s: String?) -> String? { s.map { curly($0) } }
    static func curly(_ a: [String]?) -> [String]? { a?.map { curly($0) } }

    /// Search text with apostrophes folded, so "assassin's" finds "Assassin’s" and the other way round.
    static func searchKey(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
    }
}
