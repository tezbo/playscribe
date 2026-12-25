import Testing
import Foundation
@testable import Playscribe

/// 0.9 idea-content-launches-on-break-page (sample data until the feed field is agreed): a launch since the break counts and sorts
/// newest first; one before the break is left out; a game with none behaves as before.
struct ContentLaunchTests {
    private static func launch(_ id: String, _ date: String, _ kind: ContentLaunch.Kind = .expansion) -> ContentLaunch {
        ContentLaunch(id: id, name: id, kind: kind, date: date)
    }
    private static let since = ISO8601DateFormatter().date(from: "2026-06-01T00:00:00Z")!

    @Test func aLaunchSinceTheBreakCountsNewestFirstAndAnOlderOneDoesNot() {
        let s = ComebackSummary(releases: [], since: Self.since,
                                launches: [Self.launch("old", "2026-05-20"), Self.launch("a", "2026-07-01"), Self.launch("b", "2026-09-01", .dlc)])
        #expect(s.launches.map(\.id) == ["b", "a"])
        #expect(!s.isEmpty, "a break with only a launch still has a page")
    }

    @Test func noLaunchesLeavesTheSummaryAsItWas() {
        let s = ComebackSummary(releases: [], since: Self.since)
        #expect(s.launches.isEmpty && s.isEmpty)
    }

    @Test func theFieldDecodesAndIsOptional() throws {
        let json = #"{"releases":[],"contentLaunches":[{"id":"sea","name":"Sea of Sorrow","kind":"free-update","date":"2026-11-12"}]}"#
        let h = try JSONDecoder().decode(FeedClient.GameHistory.self, from: Data(json.utf8))
        #expect(h.contentLaunches.first?.kind == .freeUpdate)
        let none = try JSONDecoder().decode(FeedClient.GameHistory.self, from: Data(#"{"releases":[]}"#.utf8))
        #expect(none.contentLaunches.isEmpty)
    }
}
