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
}
