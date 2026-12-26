import Testing
import Foundation
@testable import Playscribe

/// bug-235 (Jun's Aiko, item 4; Iris): once "When did you stop?" is answered on the Add sheet, the play questions fold into one row
/// so the search box and the list keep their room. The row's words come from the answers, whole, and only once every question is answered.
struct AddBreakSummaryTests {
    let now = ISO8601DateFormatter().date(from: "2026-12-26T12:00:00Z")!

    @Test func aBreakWithAReasonAndAYearOrMoreReadsWhole() {
        let p = PlayStatus.unset.toggling(.onBreak, now: now).choosing(.stuck).choosing(.yearOrMore, now: now)
        #expect(p.answeredSummary(now: now) == "Taking a break, after getting stuck, a year or more")
    }

    @Test func aBreakWithNoReasonSkipsIt() {
        let p = PlayStatus.unset.toggling(.onBreak, now: now).choosing(.threeMonths, now: now)
        #expect(p.answeredSummary(now: now) == "Taking a break, about 3 months ago")
    }

    @Test func finishedReadsItsWhen() {
        let p = PlayStatus.unset.toggling(.finished, now: now).choosing(.month, now: now)
        #expect(p.answeredSummary(now: now) == "Finished, about a month ago")
    }

    @Test func nothingFoldsUntilWhenIsAnswered() {
        #expect(PlayStatus.unset.answeredSummary(now: now) == nil)
        #expect(PlayStatus.playing.answeredSummary(now: now) == nil)
        let onBreak = PlayStatus.unset.toggling(.onBreak, now: now).choosing(.stuck)
        #expect(onBreak.answeredSummary(now: now) == nil)
    }
}
