import Foundation

extension Release {
    /// Whole minutes to read the notes at 220 words a minute (rounded up, at least 1); nil with no
    /// notes. PC-only lines are not counted.
    var readMinutes: Int? {
        var hasher = Hasher()
        for item in notes.flatMap(\.items) { hasher.combine(item.text); hasher.combine(item.isPCOnly) }
        let key = "\(id):\(hasher.finalize())" as NSString
        if let hit = Self.readCache.object(forKey: key) { return hit.intValue < 0 ? nil : hit.intValue }
        let value = computeReadMinutes()
        Self.readCache.setObject(NSNumber(value: value ?? -1), forKey: key)
        return value
    }

    nonisolated(unsafe) private static let readCache = NSCache<NSString, NSNumber>()

    private func computeReadMinutes() -> Int? {
        // bug-099 (Jun, beta 1): a line the page shows twice (the What's new bullet and its group) is read once.
        var seen = Set<String>()
        let words = notes.flatMap(\.items).filter { !$0.isPCOnly }
            .map { LinkedText.clean($0.text) }
            .filter { seen.insert($0.lowercased()).inserted }
            .reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
        return words == 0 ? nil : max(1, Int((Double(words) / 220).rounded(.up)))
    }

    /// Words the page shows before any notes section is opened: the headline and the What’s new lines (bug-083).
    func wordsBeforeExpanding(ps5Page: Bool) -> Int {
        let lines = [ps5Page ? ps5Headline : headline].compactMap { $0 } + (ps5Page ? ps5KeyChanges : (keyChanges ?? []))
        return lines.reduce(0) { $0 + LinkedText.clean($1).split(whereSeparator: \.isWhitespace).count }
    }

    /// bug-083: the notes sections start closed, so a long update can show three short lines over "38 min read" (Minecraft
    /// 26.60: 625 items, 8,378 words). When the full notes take more than twice as long as what shows before opening a
    /// section, the read time says it is for the full notes.
    func readTimeIsForFullNotes(ps5Page: Bool) -> Bool {
        guard let minutes = readMinutes else { return false }
        let shown = max(1, Int((Double(wordsBeforeExpanding(ps5Page: ps5Page)) / 220).rounded(.up)))
        return minutes > 2 * shown
    }

    /// The read time as shown and as spoken, or nil with no notes. Every place a read time shows uses this, so one update
    /// never carries two labels (Iris). A no-break space keeps "38 min" whole when the line wraps at AX5.
    func readTimeLabel(ps5Page: Bool) -> (text: String, spoken: String)? {
        guard let m = readMinutes else { return nil }
        let unit = "minute\(m == 1 ? "" : "s")"
        return readTimeIsForFullNotes(ps5Page: ps5Page)
            ? ("\(m)\u{00A0}min read in full", "About \(m) \(unit) to read the full notes")
            : ("\(m)\u{00A0}min read", "About \(m) \(unit) to read")
    }
}
