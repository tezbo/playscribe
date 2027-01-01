import Foundation
import SwiftUI
import Testing
@testable import Playscribe

/// bug-235 (Jun's Aiko, item 4; Iris): once "When did you stop?" is answered on the Add sheet, the play questions fold into one row
/// so the search box and the list keep their room. The row's words come from the answers, whole, and only once every question is answered.
struct AddBreakSummaryTests {
    let now = ISO8601DateFormatter().date(from: "2026-12-26T12:00:00Z")!

    /// Every row the sheet can show (Ezra's finals, 1 Jan).
    @Test func breaksReadWhenThenWhy() {
        let whens: [(PlayStatus.StopEstimate, String)] = [(.month, "Taking a break for about a month"), (.threeMonths, "Taking a break for about 3 months"),
                                                          (.sixMonths, "Taking a break for about 6 months"), (.yearOrMore, "Taking a break for a year or more")]
        let whys: [(BreakReason, String)] = [(.bug, ", after a bug or crash"), (.waitingForContent, ", waiting for new content"),
                                                        (.stuck, ", after getting stuck"), (.drifted, ", drifted off"), (.other, "")]
        let onBreak = PlayStatus.unset.toggling(.onBreak, now: now)
        for (e, when) in whens {
            #expect(onBreak.choosing(e, now: now).answeredSummary(now: now) == when, "no reason given")
            for (r, why) in whys { #expect(onBreak.choosing(r).choosing(e, now: now).answeredSummary(now: now) == when + why) }
        }
    }

    @Test func finishedReadsItsWhen() {
        let finished = PlayStatus.unset.toggling(.finished, now: now)
        for (e, words) in [(PlayStatus.StopEstimate.month, "Finished about a month ago"), (.threeMonths, "Finished about 3 months ago"),
                           (.sixMonths, "Finished about 6 months ago"), (.yearOrMore, "Finished a year or more ago")] {
            #expect(finished.choosing(e, now: now).answeredSummary(now: now) == words)
        }
    }

    @Test func nothingFoldsUntilWhenIsAnswered() {
        #expect(PlayStatus.unset.answeredSummary(now: now) == nil)
        let onBreak = PlayStatus.unset.toggling(.onBreak, now: now).choosing(.stuck)
        #expect(onBreak.answeredSummary(now: now) == nil)
    }

    /// Extended by Iris, 28 Dec: at accessibility sizes the three stacked answers push the games two flicks down.
    @Test func playingNowFoldsOnlyAtAccessibilitySizes() {
        #expect(PlayStatusRows.foldedSummary(.playing, size: .accessibility1, now: now) == "Playing now")
        #expect(PlayStatusRows.foldedSummary(.playing, size: .xxxLarge, now: now) == nil)
        let finished = PlayStatus.unset.toggling(.finished, now: now).choosing(.month, now: now)
        #expect(PlayStatusRows.foldedSummary(finished, size: .large, now: now) != nil, "finished has a second question, so it folds at every size")
    }
}
