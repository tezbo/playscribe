import Foundation

/// s-news-quiet-01/04 (Iris's design, 24 Dec; words for Ezra): thin news reads as honest, not broken. A game whose newest story
/// (feed `newestAt`) is more than 60 days old opens its News with one dated line, then its own stories under "Older stories",
/// at most 10. A game with no stories at all says so by name. Under 60 days News is unchanged.
nonisolated enum NewsQuiet {
    static let quietDays = 60
    static let olderCap = 10
    static let normalCap = 20
    static let olderHeading = "Older stories"
    static let looksLine = "Playscribe looks for news every time it checks for updates."

    enum State: Equatable {
        case normal
        case quiet(since: Date)
        case never
    }

    static func state(items: [NewsItem], newestAt: Date?, now: Date = .now) -> State {
        if items.isEmpty { return .never }
        guard let newest = newestAt ?? items.compactMap(\.date).max() else { return .normal }
        return now.timeIntervalSince(newest) > Double(quietDays) * 86_400 ? .quiet(since: newest) : .normal
    }

    /// "Nothing new about God of War Ragnarök since 12 Aug 2026." (the UTC day, glued with non-breaking spaces), or
    /// "No stories about <Game> found yet."; nil when News is unchanged.
    static func line(_ s: State, game: String) -> String? {
        switch s {
        case .normal: return nil
        case .quiet(let d): return "Nothing new about \(game) since \(day(d))."
        case .never: return "No stories about \(game) found yet."
        }
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = .gmt; f.dateFormat = "d MMM yyyy"
        return f.string(from: d).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    static func cap(_ s: State) -> Int { if case .quiet = s { return olderCap } else { return normalCap } }

    // s-news-quiet-03: "From the <Series> series", stories of the last 60 days about the game's other series games (feed
    // `series`, s-news-quiet-02). Only when News is quiet or empty, under the line and above "Older stories", never mixed with them.
    static let seriesCap = 5
    static func seriesHeading(_ name: String) -> String { "From the \(name) series" }
    static func showAll(_ n: Int) -> String { "Show all \(n)" }
    /// VoiceOver says what the n are (Ezra, 24 Dec).
    static func showAllSpoken(_ n: Int) -> String { "Show all \(n) stories" }
    static func showsSeries(_ s: State, series: NewsSeries?) -> Bool {
        guard let series, !series.items.isEmpty, !series.name.isEmpty else { return false }
        return s != .normal
    }
    /// The rows to show: 5, then all of them once "Show all n" is pressed. No button when 5 or fewer.
    static func seriesRows(_ series: NewsSeries, expanded: Bool) -> (rows: [NewsSeries.Item], more: Int?) {
        if expanded || series.items.count <= seriesCap { return (series.items, nil) }
        return (Array(series.items.prefix(seriesCap)), series.items.count)
    }
}

/// The feed's `series` block on `news/<id>.json` (docs/api.md): newest first, at most 20, each row naming its game.
nonisolated struct NewsSeries: Codable, Hashable {
    var name: String
    var items: [Item]
    struct Item: Codable, Hashable, Identifiable {
        var gameId: String?
        var gameName: String
        var title: String
        var date: Date?
        var url: URL
        var verification: String?
        var id: String { url.absoluteString }
        var story: NewsItem { NewsItem(title: title, date: date, url: url, verification: verification) }
    }
    init(name: String, items: [Item]) { self.name = name; self.items = items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        // One malformed row never costs the block.
        var out: [Item] = []
        if var list = try? c.nestedUnkeyedContainer(forKey: .items) {
            while !list.isAtEnd { if let i = try? list.decode(Item.self) { out.append(i) } else { _ = try? list.decode(Skip.self) } }
        }
        items = out
    }
    private struct Skip: Decodable {}
    enum CodingKeys: String, CodingKey { case name, items }
}
