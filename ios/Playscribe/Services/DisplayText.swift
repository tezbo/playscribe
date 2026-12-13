import Foundation

/// The one formatter for text that comes from data (the feed, the catalogue), so it reads like the text in code:
/// curly apostrophes and quote marks, never straight ones (copy-lint-feed-strings; #800 did genres). Web addresses inside the text
/// are left exactly as they are, because changing them would break the link.
nonisolated enum DisplayText {
    static func curly(_ s: String) -> String {
        guard s.contains("'") else { return s }
        var out = ""; out.reserveCapacity(s.utf8.count)
        var rest = Substring(s)
        while let r = rest.range(of: #"https?://[^\s)\]]+"#, options: .regularExpression) {
            out += marks(rest[..<r.lowerBound])
            out += rest[r]
            rest = rest[r.upperBound...]
        }
        out += marks(rest)
        return out
    }

    /// A ' at the start of a word that a later ' closes on the same line opens a quote (‘Hardcore’). Every other ' is an
    /// apostrophe (’): inside or after a word (Assassin’s, players’), and elisions even at a word start (’em, ’n’, ’90s, ’til).
    /// Iris on #851.
    private static func marks(_ text: Substring) -> String {
        let c = Array(text)
        func isWord(_ i: Int) -> Bool { i >= 0 && i < c.count && (c[i].isLetter || c[i].isNumber) }
        func closesLater(after i: Int) -> Bool {
            var j = i + 1
            while j < c.count, !c[j].isNewline {
                if c[j] == "'" && j > 0 && !c[j - 1].isWhitespace && !isWord(j + 1) { return true }
                j += 1
            }
            return false
        }
        func elision(at i: Int) -> Bool {
            if i + 1 < c.count, c[i + 1].isNumber { return true }
            let next = String(c[(i + 1)...].prefix(while: { $0.isLetter })).lowercased()
            return ["em", "n", "til", "tis", "twas", "cause", "bout", "round"].contains(next)
        }
        var out = ""
        for (i, ch) in c.enumerated() {
            guard ch == "'" else { out.append(ch); continue }
            let opensWord = !isWord(i - 1) && isWord(i + 1)
            out += opensWord && !elision(at: i) && closesLater(after: i) ? "\u{2018}" : "\u{2019}"
        }
        return out
    }
    static func curly(_ s: String?) -> String? { s.map { curly($0) } }
    static func curly(_ a: [String]?) -> [String]? { a?.map { curly($0) } }

    /// Search text with apostrophes folded, so "assassin's" finds "Assassin’s" and the other way round.
    /// The form every in-app search compares: case, accents and apostrophes dropped, other marks as spaces, so a name typed
    /// without its punctuation still matches ("assassins creed", "pokemon", "marvels spider man", bug-115). Same as the catalogue's.
    static func searchKey(_ s: String) -> String { PS5Index.fold(s) }
}
