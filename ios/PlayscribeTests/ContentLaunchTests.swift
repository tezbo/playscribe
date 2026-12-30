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

    // mf-01: the page's words

    @Test func aLaunchRowNamesItAndItsKindWithTheDay() {
        let s = ComebackSummary(releases: [], since: Self.since, launches: [Self.launch("Sea of Sorrow", "2026-11-12", .freeUpdate)])
        #expect(s.launchRows.map(\.line) == ["Free update 12 Nov 2026"])
        #expect(s.launchRows.first?.spoken == "Sea of Sorrow, free update, 12 November 2026")
        #expect(ComebackSummary(releases: [], since: Self.since, launches: [Self.launch("x", "2026-07-01", .dlc)]).launchRows.first?.line == "DLC 1 Jul 2026")
    }

    @Test func aBreakWithOnlyALaunchCountsLaunchesNotUpdates() {
        let one = ComebackSummary(releases: [], since: Self.since, launches: [Self.launch("a", "2026-07-01")])
        #expect(one.stageLine == "1 piece of new content since your break" && one.addsSomething)
        let two = ComebackSummary(releases: [], since: Self.since, finished: true, launches: [Self.launch("a", "2026-07-01"), Self.launch("b", "2026-08-01")])
        #expect(two.stageLine == "2 pieces of new content since you finished")
    }

    @Test func aYearOrMoreCountsOnlyTheLastYearOfLaunches() {
        let now = ISO8601DateFormatter().date(from: "2026-12-28T00:00:00Z")!
        let s = ComebackSummary(releases: [], since: PlayStatus.openEnded, now: now,
                                launches: [Self.launch("old", "2024-05-20"), Self.launch("new", "2026-09-01")])
        #expect(s.launches.map(\.id) == ["new"])
    }

    /// Remy on #1156 and #1157, Iris's pass bar (e): a break whose only news is a launch has no counted update, so for every reason the
    /// count line is the new-content line and the reason line stands alone. No sentence about fixes, balance changes, unsorted notes or
    /// "These updates". (Before the guard in `reasonLine` a bug break read "These updates list no fixes." with no update behind it.)
    @Test func aLaunchOnlyBreakSaysNothingAboutUpdatesForAnyReason() {
        let s = ComebackSummary(releases: [], since: Self.since, launches: [Self.launch("a", "2026-07-01")])
        #expect(s.updates.isEmpty && !s.isEmpty)
        let bug = "You took a break because of a bug or crash."
        let stuck = "You took a break because you got stuck."
        let other = "You took a break to wait for new content."
        #expect(s.reasonLine(bug, lead: .fixes) == bug, "a bug break: no \"no fixes\"")
        #expect(s.reasonLine(stuck, lead: .balance) == stuck, "a stuck break: no \"no balance changes\"")
        #expect(s.reasonLine(other, lead: .new) == other)
        #expect(s.reasonLine(nil, lead: .fixes) == nil)
        for lead in [ComebackLead.fixes, .balance, .new] {
            #expect(s.countLine(lead: lead) == "1 piece of new content since your break", "the count line never counts updates for none")
            #expect(s.groups(lead: lead).isEmpty, "no fix, balance or new group for none")
        }
    }
}
