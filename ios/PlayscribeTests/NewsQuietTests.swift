import Foundation
import Testing
@testable import Playscribe

/// s-news-quiet-01/04 (Iris 24 Dec, words for Ezra).
@Suite struct NewsQuietTests {
    let now = Date(timeIntervalSince1970: 1_798_070_400)  // 24 Dec 2026
    func story(_ daysAgo: Double) -> NewsItem {
        NewsItem(title: "t\(daysAgo)", date: now.addingTimeInterval(-daysAgo * 86_400), url: URL(string: "https://example.com/\(daysAgo)")!)
    }

    @Test func noStoriesIsNever() {
        #expect(NewsQuiet.state(items: [], newestAt: nil, now: now) == .never)
        #expect(NewsQuiet.line(.never, game: "Ghost of Yōtei") == "No stories about Ghost of Yōtei found yet.")
    }

    @Test func sixtyDaysIsTheLine() {
        #expect(NewsQuiet.state(items: [story(59)], newestAt: nil, now: now) == .normal)
        if case .quiet = NewsQuiet.state(items: [story(61)], newestAt: nil, now: now) {} else { Issue.record("61 days is quiet") }
    }

    @Test func newestAtWinsOverRowOrder() {
        // Ranking can put an older story first; the feed's newestAt says how long the game has been quiet.
        #expect(NewsQuiet.state(items: [story(90)], newestAt: now.addingTimeInterval(-10 * 86_400), now: now) == .normal)
    }

    @Test func lineNamesTheUTCDayUnsplit() {
        let d = Date(timeIntervalSince1970: 1_786_492_800)  // 12 Aug 2026 00:00 UTC
        #expect(NewsQuiet.line(.quiet(since: d), game: "God of War Ragnarök") == "Nothing new about God of War Ragnarök since 12\u{00A0}Aug\u{00A0}2026.")
        #expect(NewsQuiet.line(.normal, game: "x") == nil)
    }

    @Test func quietCapsAtTen() {
        #expect(NewsQuiet.cap(.quiet(since: now)) == 10)
        #expect(NewsQuiet.cap(.normal) == 20)
    }

    // s-news-quiet-03
    func series(_ n: Int, name: String = "God of War") -> NewsSeries {
        NewsSeries(name: name, items: (0..<n).map { i in
            NewsSeries.Item(gameId: "g\(i)", gameName: "Game \(i)", title: "s\(i)", date: now, url: URL(string: "https://example.com/s\(i)")!, verification: "reported")
        })
    }

    @Test func seriesShowsOnlyWhenQuietOrEmpty() {
        #expect(NewsQuiet.showsSeries(.quiet(since: now), series: series(3)))
        #expect(NewsQuiet.showsSeries(.never, series: series(3)))
        #expect(!NewsQuiet.showsSeries(.normal, series: series(3)))
        #expect(!NewsQuiet.showsSeries(.quiet(since: now), series: nil))
        #expect(!NewsQuiet.showsSeries(.quiet(since: now), series: series(0)))
        #expect(!NewsQuiet.showsSeries(.quiet(since: now), series: series(2, name: "")))
    }

    @Test func seriesShowsFiveThenShowAll() {
        let s = series(11)
        let folded = NewsQuiet.seriesRows(s, expanded: false)
        #expect(folded.rows.map(\.title) == ["s0", "s1", "s2", "s3", "s4"])
        #expect(folded.more == 11)
        #expect(NewsQuiet.showAll(11) == "Show all 11")
        #expect(NewsQuiet.showAllSpoken(11) == "Show all 11 stories")
        let open = NewsQuiet.seriesRows(s, expanded: true)
        #expect(open.rows.count == 11 && open.more == nil)
        #expect(NewsQuiet.seriesRows(series(5), expanded: false).more == nil)
    }

    @Test func seriesHeadingWords() {
        #expect(NewsQuiet.seriesHeading("God of War") == "From the God of War series")
    }

    @Test func seriesDecodesAndSkipsABadRow() throws {
        let json = #"{"name":"Call of Duty","items":[{"gameId":"cod-mw4","gameName":"Call of Duty: Modern Warfare 4","title":"A","date":"2026-12-20T00:00:00Z","url":"https://example.com/a","verification":"reported"},{"gameName":"broken"}]}"#
        let s = try JSONCoding.decoder.decode(NewsSeries.self, from: Data(json.utf8))
        #expect(s.name == "Call of Duty")
        #expect(s.items.count == 1)
        #expect(s.items[0].story.tagText == "Reported")
    }
}
