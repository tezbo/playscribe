import Foundation
import Testing
@testable import Playscribe

/// Upcoming games that share a release date keep one order from launch to launch (bug-upcoming-same-date-order, caught by the
/// screen diffs on #485): by date, then by name, then by id, whatever order they arrive in.
@MainActor
struct UpcomingOrderTests {
    private func game(_ id: String, _ name: String, _ date: String?) -> CatalogGame {
        CatalogGame(id: id, name: name, platforms: [.ps5], releaseDate: date, releasePrecision: date == nil ? .tbd : .day, coverage: .none)
    }

    private var games: [CatalogGame] {
        [game("c", "Cronos", "2026-12-04"), game("a", "astro rally", "2026-12-04"), game("b", "Big Game", "2026-12-04"),
         game("e", "Earlier", "2026-11-20"), game("t", "Undated", nil), game("d2", "Big Game", "2026-12-04")]
    }

    @Test func sameDateGamesSortByNameThenID() {
        let expected = ["e", "a", "b", "d2", "c", "t"]
        for seed in 0..<50 {
            var rng = SeededRandom(seed: UInt64(seed))
            let shuffled = games.shuffled(using: &rng)
            #expect(shuffled.sorted { CatalogGame.upcomingOrder($0, $1) }.map(\.id) == expected)
        }
    }

    /// bug-259 (Terry, build 33): a year and a quarter are both stored as the period's last day, so every "Coming 2026" and "Coming Q4 2026"
    /// game tied on 31 Dec and the list read A to Z. The narrower date goes first; a day or month before either.
    @Test func aNarrowerDateComesBeforeAVaguerOneOnTheSameDay() {
        func vague(_ id: String, _ name: String, _ date: String?, _ p: DatePrecision) -> CatalogGame {
            CatalogGame(id: id, name: name, platforms: [.ps5], releaseDate: date, releasePrecision: p, coverage: .none)
        }
        let list = [vague("y1", "AlterMage", "2026-12-31", .year), vague("q1", "Blue Bite", "2026-12-31", .quarter),
                    vague("y2", "Baradroid", "2026-12-31", .year), vague("q2", "Aegis Force", "2026-12-31", .quarter),
                    vague("m", "Zed", "2026-12-31", .month), vague("d", "Yak", "2026-12-31", .day), vague("n", "Nameless", nil, .tbd)]
        #expect(list.sorted { CatalogGame.upcomingOrder($0, $1) }.map(\.id) == ["d", "m", "q2", "q1", "y1", "y2", "n"])
    }

    /// bug-259: early access reads "Early access" in place of a date, so it ranks last with the undated, by name.
    @Test func earlyAccessGamesRankLastWithTheUndated() {
        var ea = CatalogGame(id: "ea", name: "Aegis Force", platforms: [.ps5], releaseDate: "2026-12-31", releasePrecision: .quarter, coverage: .none)
        ea.earlyAccess = true
        let q = CatalogGame(id: "q", name: "Blue Bite", platforms: [.ps5], releaseDate: "2026-12-31", releasePrecision: .quarter, coverage: .none)
        let y = CatalogGame(id: "y", name: "AlterMage", platforms: [.ps5], releaseDate: "2026-12-31", releasePrecision: .year, coverage: .none)
        let n = CatalogGame(id: "n", name: "Zero", platforms: [.ps5], coverage: .none)
        #expect([n, ea, y, q].sorted { CatalogGame.upcomingOrder($0, $1) }.map(\.id) == ["q", "y", "ea", "n"])
    }

    /// Iris (#1153): each date sorts by the end of the period it names (15 Dec before Q4 before the year before the next year), then early
    /// access, then undated, whatever order the games arrive in.
    @Test func exactMonthQuarterYearEarlyAccessAndUndatedSortInThatOrder() {
        func g(_ id: String, _ date: String?, _ p: DatePrecision, ea: Bool = false) -> CatalogGame {
            var x = CatalogGame(id: id, name: id, platforms: [.ps5], releaseDate: date, releasePrecision: p, coverage: .none)
            x.earlyAccess = ea ? true : nil
            return x
        }
        let expected = ["a-day", "b-month", "c-quarter", "d-year", "e-next", "f-early", "g-undated"]
        let list = [g("a-day", "2026-12-15", .day), g("b-month", "2026-12-31", .month), g("c-quarter", "2026-12-31", .quarter),
                    g("d-year", "2026-12-31", .year), g("e-next", "2027-01-08", .day), g("f-early", "2026-12-31", .quarter, ea: true),
                    g("g-undated", nil, .tbd)]
        for seed in 0..<30 {
            var rng = SeededRandom(seed: UInt64(seed))
            #expect(list.shuffled(using: &rng).sorted { CatalogGame.upcomingOrder($0, $1) }.map(\.id) == expected)
        }
    }

    private struct SeededRandom: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}
