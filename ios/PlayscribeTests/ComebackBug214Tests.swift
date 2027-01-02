import Testing
import Foundation
@testable import Playscribe

/// bug-214 (Jun's Aiko, beta 8): the break page hears "got stuck", counts every update for "A year or more", and uses the
/// same PS5 state words as every other screen.
struct ComebackBug214Tests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z")! }
    private static let now = at("2026-12-24")

    private static func item(_ text: String, _ category: String) -> NoteItem {
        var i = NoteItem(text: text, spoiler: nil)
        i.category = category
        return i
    }

    private static func rel(_ id: String, _ day: String, _ items: [NoteItem], ver: Verification = .official) -> Release {
        let d = at(day)
        let live = Field(value: d, verification: .official, sourceID: "s", checkedAt: d)
        // A PC row seen live, as for a Steam post, so an assumed update 30 days old reads "Out on PC" and not "Announced".
        return Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: d,
                notes: [NoteSection(title: "Changes", items: items)], sourceIDs: [],
                platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official),
                            PlatformRelease(platform: .ps5, status: .live, liveAt: ver == .official ? live : nil, verification: ver)])
    }

    // 1. The reasons

    @Test func theReasonsAreOfferedInTheAgreedOrderWithTheAgreedWords() {
        #expect(BreakReason.allCases.map(\.label) == ["A bug or crash", "Waiting for new content", "Got stuck or found it too hard", "Just drifted off", "Something else"])
        #expect(BreakReason.stuck.comebackLine == "You got stuck or found it too hard.")
        #expect(BreakReason.other.comebackLine == nil && BreakReason.drifted.comebackLine == nil)
        #expect(BreakReason.stuck.sentence == "getting stuck" && BreakReason.other.sentence == nil)
        let oct = Self.at("2026-10-05")
        #expect(PlayStatus.onBreak(reason: .stuck, since: oct).ownedLine() == "Owned, taking a break since Oct 2026, after getting stuck")
        #expect(PlayStatus.onBreak(reason: .other, since: oct).ownedLine() == "Owned, taking a break since Oct 2026")
    }

    @Test func storedReasonsStillDecode() throws {
        for raw in ["bug", "waitingForContent", "drifted"] {
            #expect(BreakReason(rawValue: raw) != nil, "\(raw) was stored by earlier builds")
        }
    }

    @Test func stuckLeadsWithBalanceThenNew() {
        let rs = [Self.rel("Patch 2", "2026-12-10", [
            Self.item("Fixed the lighting in the harbour at night time", "fixed"),
            Self.item("Added a new boss fight in the sunken temple", "new"),
            Self.item("Reduced the health of the second boss by ten percent", "balance"),
        ])]
        let s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        let g = s.groups(lead: .balance)
        #expect(g.map(\.heading) == ["Balance since your break", "New since your break", "Fixes since your break"])
        #expect(g[0].countLine == "Lists 1 balance change")
        #expect(g[0].lines.map(\.text) == ["Reduced the health of the second boss by ten percent"])
        #expect(g[2].lines.isEmpty, "Fixed follows as a count line only")
        #expect(s.countLine(lead: .balance) == "Patch 2 lists 1 balance change.", "the stage counts them, with the update as its subject (bug-229)")
    }

    @Test func stuckWithNoBalanceLinesLeadsAsEveryOtherReason() {
        let rs = [Self.rel("Patch 2", "2026-12-10", [Self.item("Added a new boss fight in the sunken temple", "new"),
                                                      Self.item("Fixed the lighting in the harbour at night time", "fixed")])]
        let s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.groups(lead: .balance) == s.groups(lead: .new), "no filler heading")
        #expect(s.countLine(lead: .balance) == s.countLine(lead: .new), "no extra count either")
    }

    // 2. A year or more

    @Test func aYearOrMoreCountsTheLastYearOnly() {
        let old = Self.rel("Patch 0", "2025-10-14", [Self.item("Added a bench beside the lake in the north", "new")])
        let inYear = Self.rel("Patch 1", "2026-01-14", [Self.item("Added a bench beside the river in the south", "new")])
        let newer = Self.rel("Patch 2", "2026-03-16", [Self.item("Added a new language option to the menu", "new")])
        let status = PlayStatus.onBreak(reason: nil, since: Self.at("2026-12-24")).choosing(.yearOrMore, now: Self.now)
        #expect(status.since == PlayStatus.openEnded)
        let s = ComebackSummary(releases: [old, inYear, newer], since: status.since!, now: Self.now)
        #expect(s.updates.map(\.id) == ["Patch 2", "Patch 1"], "an update older than a year is not something a player who left a year ago has had (Marcus, c689dd1a)")
        #expect(s.stageLine == "2 PS5 updates in the last year", "no 1970 date is printed, and the words name the year that is counted (bug-316)")
        #expect(ComebackSummary(releases: [old], since: status.since!, now: Self.now).isEmpty, "nothing in the last year: no page, as with any break")
    }

    /// Marcus, Hogwarts Legacy: "8 updates since your break" and "Lists 496 fixes" for 2023 to Jan 2025 updates, three of them filed under PC updates.
    @Test func anUpdateTheGamePageFilesUnderPCUpdatesIsNeverCounted() {
        let pc = Self.rel("PC patch", "2026-09-01", [Self.item("Fixed the lighting in the harbour at night time", "fixed")], ver: .assumed)
        let s = ComebackSummary(releases: [pc], since: Self.at("2026-08-01"), now: Self.now)
        #expect(pc.staleLikely(now: Self.now) != nil, "30 days old and only assumed: a PC update on the page")
        #expect(s.isEmpty && s.fixedCount == 0, "so the break page does not count it")
    }

    @Test func theYearChipStaysChosenAndSaysItInWords() {
        let status = PlayStatus.onBreak(reason: nil, since: Self.now).choosing(.yearOrMore, now: Self.now)
        #expect(status.stopEstimate(now: Self.now.addingTimeInterval(40 * 86_400)) == .yearOrMore, "still chosen days later")
        #expect(status.ownedLine() == "Owned, taking a break for over a year")
        #expect(status.choosing(.yearOrMore, now: Self.now).since == Self.now, "tapping it again clears it")
        #expect(PlayStatus.finished(since: Self.now).choosing(.yearOrMore, now: Self.now).ownedLine() == "Owned, finished over a year ago")
    }

    // 3. One PS5 state rule on the break page

    @Test func anOldAssumedUpdateReadsAsOnEveryOtherScreen() {
        let old = Self.rel("Patch 1.0", "2026-03-16", [Self.item("Added a bench beside the lake in the north", "new")], ver: .assumed)
        let week = Self.rel("Patch 1.1", "2026-12-10", [Self.item("Added a new boss fight in the sunken temple", "new")], ver: .assumed)
        let fresh = Self.rel("Patch 1.2", "2026-12-23", [Self.item("Added a new region to explore in the north", "new")], ver: .assumed)
        let s = ComebackSummary(releases: [old, week, fresh], since: Self.at("2026-01-01"), now: Self.now)
        #expect(s.updates.count == 2, "the 30-day-old assumed update is a PC update on the page, so the break page does not count it")
        #expect(ComebackSummary.caption(old, now: Self.now) == "Patch 1.0, PC update 16 Mar 2026", "the 30-day flip, not 'likely on PS5'")
        #expect(ComebackSummary.caption(week, now: Self.now) == "Patch 1.1, likely on PS5")
        #expect(PS5StatusLines.unconfirmedNote(week, now: Self.now) == "Not confirmed by the publisher.", "from day 7")
        #expect(PS5StatusLines.unconfirmedNote(fresh, now: Self.now) == nil)
        #expect(PS5StatusLines.unconfirmedNote(old, now: Self.now) == nil, "after day 30 the PC words stand alone")
    }

    /// Jun's Silksong, final candidate: three assumed updates in the last year, one of them 287 days old. The count says 2, so the page says
    /// what it left out (R-7); a game with nothing left out says nothing.
    @Test func theBreakPageSaysWhenItLeftOutAnOlderPCUpdate() {
        let old = Self.rel("Patch 1.0.30000", "2026-03-16", [Self.item("Fixed a crash when loading a save file", "fixed")], ver: .assumed)
        let a = Self.rel("Patch 1.1.33404", "2026-12-14", [Self.item("Fixed a crash when loading a save file", "fixed")], ver: .assumed)
        let b = Self.rel("Patch 1.1.33502", "2026-12-23", [Self.item("Fixed a gap in the wall near the bench", "fixed")], ver: .assumed)
        let s = ComebackSummary(releases: [old, a, b], since: PlayStatus.openEnded, now: Self.now)
        #expect(s.updates.count == 2 && s.pcOnlyLeftOut == 1)
        #expect(s.leftOutLine == "1 update seen on PC only isn’t in this count.")
        let none = ComebackSummary(releases: [a, b], since: PlayStatus.openEnded, now: Self.now)
        #expect(none.leftOutLine == nil)
    }

    /// bug-324: Dawnwalker's update of 21 September 2026 is known only from press reports. It isn't counted (bug-178), and the page says so.
    @Test func theBreakPageSaysWhenItLeftOutAnUpdateKnownOnlyFromReports() {
        func reported(_ day: String) -> Release {
            var r = Self.rel("PS5 update", day, [], ver: .reported)
            r.platforms.removeAll { $0.platform == .pc }   // no post on Steam either
            return r
        }
        let counted = Self.rel("Update 1.2", "2026-11-17", [Self.item("Added a new region to explore in the north", "new")])
        let pc = Self.rel("Patch 1.0", "2026-03-16", [Self.item("Added a bench beside the lake in the north", "new")], ver: .assumed)
        func line(_ rs: [Release], since: Date = PlayStatus.openEnded) -> String? { ComebackSummary(releases: rs, since: since, now: Self.now).leftOutLine }
        #expect(reported("2026-09-21").isPressOnlyPS5)
        #expect(ComebackSummary(releases: [counted, reported("2026-09-21")], since: PlayStatus.openEnded, now: Self.now).updates.count == 1)
        #expect(line([counted, reported("2026-09-21")]) == "1 update known only from reports isn’t in this count.")
        #expect(line([counted, reported("2026-09-21"), reported("2026-10-09")]) == "2 updates known only from reports aren’t in this count.")
        #expect(line([counted, reported("2026-09-21"), pc])
                == "1 update seen on PC only isn’t in this count. 1 update known only from reports isn’t in this count.")
        #expect(line([counted, reported("2026-09-21")], since: Self.at("2026-10-01")) == nil, "from before the break")
        #expect(line([reported("2026-09-21")]) == nil, "no count, so nothing left out of it")
        var ps4 = reported("2026-09-21")
        ps4.ps4 = true
        #expect(line([counted, ps4]) == nil, "a PS4 update is no PS5 update at all")
    }
}
