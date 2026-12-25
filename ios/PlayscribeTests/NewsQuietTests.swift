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
}
