import Foundation
import Testing
@testable import Playscribe

/// bug-105 (Jun as Takashi, 0.7.0 beta 1): "ea sports fc" listed FC 26 above FC 27. A series search puts the newest released
/// edition first, for every yearly series in the bundled index, not only FC.
struct SeriesSearchTests {
    /// Pinned so the test does not change when an edition comes out: 7 Dec 2026, after FC 27, NBA 2K27, Madden 27 and NHL 27.
    static let now = ISO8601DateFormatter().date(from: "2026-12-07T00:00:00Z")!

    @Test("A yearly series search lists its released editions newest first, for every yearly series (bug-105)")
    func newestReleasedFirst() {
        for query in ["ea sports fc", "nba 2k", "madden", "mlb the show", "f1", "nhl", "wwe", "pga tour", "football manager"] {
            let hits = PS5Index.shared.search(query, limit: 30, now: Self.now)
            #expect(!hits.isEmpty, "\(query)")
            // Every series in the hits, its released editions in the order shown.
            var bySeries: [String: [String]] = [:]
            var firstSlot: [String: Int] = [:]
            for (i, g) in hits.enumerated() {
                guard let series = PS5Index.yearlySeries(PS5Index.fold(g.name)), let day = g.releaseDate?.prefix(10),
                      String(day) <= "2026-12-07", g.releasePrecision == .day else { continue }
                bySeries[series, default: []].append(String(day))
                if firstSlot[series] == nil { firstSlot[series] = i }
            }
            #expect(!bySeries.isEmpty, "\(query) found no yearly edition")
            for (series, days) in bySeries {
                #expect(days == days.sorted(by: >), "\(query): \(series) editions not newest first: \(hits.map(\.name))")
            }
        }
    }

    @Test("Takashi's search: FC 27 first, then 26, 25, 24 (bug-105)")
    func takashi() {
        let names = PS5Index.shared.search("ea sports fc", limit: 4, now: Self.now).map(\.name)
        #expect(names == ["EA Sports FC 27", "EA Sports FC 26", "EA Sports FC 25", "EA Sports FC 24"], "\(names)")
    }

    @Test("An edition not out yet comes after the released ones (bug-105)")
    func unreleasedAfterReleased() {
        let before = ISO8601DateFormatter().date(from: "2026-09-01T00:00:00Z")!
        let names = PS5Index.shared.search("ea sports fc", limit: 4, now: before).map(\.name)
        #expect(names.first == "EA Sports FC 26", "on 1 Sep 2026 FC 27 is not out: \(names)")
        #expect(names.last == "EA Sports FC 27", "\(names)")
    }

    @Test("Only a trailing year makes a yearly series; numbered sequels keep popularity order (bug-105)")
    func series() {
        #expect(PS5Index.yearlySeries("ea sports fc 27") == "ea sports fc")
        #expect(PS5Index.yearlySeries("nba 2k27") == "nba 2k")
        #expect(PS5Index.yearlySeries("football manager 2024") == "football manager")
        #expect(PS5Index.yearlySeries("resident evil 4") == nil)
        #expect(PS5Index.yearlySeries("grand theft auto v") == nil)
        #expect(PS5Index.yearlySeries("ea sports ufc 6") == nil)
        #expect(PS5Index.yearlySeries("cyberpunk 2077") == nil)
        #expect(PS5Index.yearlySeries("fc") == nil)
    }

    @Test("A search with no yearly series keeps its order (bug-105)")
    func othersUnchanged() {
        let names = PS5Index.shared.search("resident evil", limit: 4, now: Self.now).map(\.name)
        #expect(names.first == "Resident Evil Requiem", "\(names)")
        #expect(PS5Index.shared.search("dawnwalker", limit: 5, now: Self.now).first?.name.localizedCaseInsensitiveContains("dawnwalker") == true)
    }

    /// bug-122 (Jun, beta 2): "god of war" listed the unreleased God of War Laufey above Ragnarök. For any series query, among the
    /// hits whose names start with the query (one relevance tier), no game that is not out sits before one that is.
    @Test("A released game ranks above a not-yet-out one with a similar name, for ten series (bug-122)")
    func releasedBeforeUnreleasedInATier() {
        let today = "2026-12-07"
        for query in ["god of war", "assassin", "ea sports fc", "call of duty", "resident evil", "grand theft auto", "spider", "final fantasy", "the witcher", "dragon"] {
            let hits = PS5Index.shared.search(query, limit: 40, now: Self.now).filter { PS5Index.fold($0.name).hasPrefix(PS5Index.fold(query)) }
            var sawNotOut = false
            for g in hits {
                let notOut = g.releaseDate.map { String($0.prefix(10)) > today } ?? false
                #expect(!(sawNotOut && !notOut), "\(query): \(g.name) is out but follows one that is not: \(hits.map(\.name))")
                sawNotOut = sawNotOut || notOut
            }
        }
    }

    @Test("God of War: a released game leads and the unreleased Laufey follows it (bug-122)")
    func godOfWar() {
        let names = PS5Index.shared.search("god of war", limit: 12, now: Self.now).map(\.name)
        if let laufey = names.firstIndex(where: { $0.contains("Laufey") }), let rag = names.firstIndex(where: { $0.contains("Ragnar") }) {
            #expect(rag < laufey, "\(names)")
        }
    }
}
