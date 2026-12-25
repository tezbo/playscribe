import Foundation
import Testing
@testable import Playscribe

/// bug-173 (Jun, Leah, beta 5; Iris): the comeback page makes the case to return. It leads with what each update brings, whatever the
/// break reason; "See what’s new" opens the newest update without touching the play status; "I’m playing again" can be undone; the
/// reminder offers tonight or this weekend; and Simulate update has a kind with fixes in it.
@MainActor
struct ComebackCaseTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z") ?? .distantPast }

    private static func rel(_ id: String, _ day: String, headline: String?, keyChanges: [String]) -> Release {
        Release(id: id, gameID: "g", displayName: id, kind: .major, kindBasis: .studio, announcedAt: at(day), notes: [], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live, verification: .official)],
                headline: headline, summary: nil, keyChanges: keyChanges)
    }

    @Test("An update with no categorised notes still says what it brings: its headline and key changes")
    func bringsWithoutCategories() {
        let r = Self.rel("Update 2.0", "2026-12-10", headline: "New Game+ and a new region",
                         keyChanges: ["New Game+ and a new region", "a photo mode", "faster loading"])
        let s = ComebackSummary(releases: [r], since: Self.at("2026-12-01"))
        let b = s.brings(lead: .fixes)
        #expect(b.count == 1)
        #expect(b.first?.headline == "New Game+ and a new region")
        #expect(b.first?.changes == ["a photo mode", "faster loading"], "the headline is not repeated as a change")
        #expect(s.groups(lead: .fixes).isEmpty, "no categorised lines: the groups are empty, so the brings block is the case")
        #expect(ComebackView.bringsHeading(1) == "What this update brings")
        #expect(ComebackView.bringsHeading(2) == "What these updates bring")
        #expect(ComebackView.sentence("a photo mode") == "A photo mode")
    }

    @Test("For a bug break, crash, freeze and save changes come first inside each update's list (Iris)")
    func bugBreakPutsUrgentFirst() {
        let r = Self.rel("Patch 3", "2026-12-10", headline: "Winter event",
                         keyChanges: ["a winter event", "new skins", "fixed a crash on the map screen", "fixed lost saves"])
        let s = ComebackSummary(releases: [r], since: Self.at("2026-12-01"))
        #expect(s.brings(lead: .fixes).first?.changes == ["fixed a crash on the map screen", "fixed lost saves", "a winter event"])
        #expect(s.brings(lead: .new).first?.changes == ["a winter event", "new skins", "fixed a crash on the map screen"])
    }

    @Test("Newest first, at most three updates, and one with neither headline nor changes is left out")
    func atMostThree() {
        let rs = (1...5).map { Self.rel("U\($0)", "2026-12-0\($0)", headline: "Headline \($0)", keyChanges: []) }
            + [Self.rel("Empty", "2026-12-09", headline: nil, keyChanges: [])]
        let b = ComebackSummary(releases: rs, since: Self.at("2026-11-30")).brings(lead: .new)
        #expect(b.map(\.title) == ["U5", "U4", "U3"], "Empty says nothing, so it is skipped and the next one fills its place")
    }

    @Test("This weekend is the next Saturday or Sunday at 10 am, at least an hour away")
    func weekendReminder() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Australia/Melbourne"))
        func d(_ day: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h)) ?? .distantPast }
        // 17 Dec 2026 is a Thursday; 19 Dec Saturday, 20 Dec Sunday.
        let thuEvening = d(17, 20), satNine = d(19, 9).addingTimeInterval(1800), satNoon = d(19, 12), sunNoon = d(20, 12), thuNoon = d(17, 12)
        let thuLate = d(17, 23)
        let sat10 = d(19, 10), sun10 = d(20, 10), mon10 = d(21, 10), thu7pm = d(17, 19), fri7pm = d(18, 19)
        #expect(ComebackReminder.fireDate(.weekend, now: thuEvening, calendar: cal) == sat10)
        #expect(ComebackReminder.fireDate(.weekend, now: satNine, calendar: cal) == sun10, "Saturday: tomorrow morning")
        #expect(ComebackReminder.fireDate(.weekend, now: satNoon, calendar: cal) == sun10)
        #expect(ComebackReminder.fireDate(.weekend, now: sunNoon, calendar: cal) == mon10, "Sunday: tomorrow morning, never a past time")
        #expect(ComebackReminder.fireDate(.tonight, now: thuNoon, calendar: cal) == thu7pm)
        #expect(ComebackReminder.fireDate(.tonight, now: thuLate, calendar: cal) == fri7pm, "after 10 pm: tomorrow evening")
        // Ezra: the chips' words follow the clock, and the confirmation repeats them.
        let thuNoonWeekend = ComebackReminder.When.weekend.label(now: thuNoon, calendar: cal)
        let sunNoonWeekend = ComebackReminder.When.weekend.label(now: sunNoon, calendar: cal)
        let lateTonight = ComebackReminder.When.tonight.label(now: thuLate, calendar: cal)
        let noonTonight = ComebackReminder.When.tonight.label(now: thuNoon, calendar: cal)
        let lateConfirm = ComebackReminder.When.tonight.confirmation(now: thuLate, calendar: cal)
        let weekendConfirm = ComebackReminder.When.weekend.confirmation(now: thuNoon, calendar: cal)
        #expect(thuNoonWeekend == "This weekend")
        #expect(sunNoonWeekend == "Tomorrow morning")
        #expect(noonTonight == "Tonight")
        #expect(lateTonight == "Tomorrow evening")
        #expect(lateConfirm == "Reminder set for tomorrow evening")
        #expect(weekendConfirm == "Reminder set for this weekend")
        #expect(ComebackReminder.body == "You asked for a reminder.")
    }

    @Test("See what’s new opens the newest update in range and leaves the play status alone")
    func seeWhatsNewKeepsTheBreak() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-case-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first { e in
            m.releases(e.gameID).contains { $0.platforms.contains { $0.platform == .ps5 && $0.status == .live } && $0.ps4 != true }
        }?.gameID)
        m.setStatus(id, .owned)
        let status = PlayStatus.onBreak(reason: .bug, since: Date(timeIntervalSince1970: 0))
        m.setPlayStatus(id, status)
        m.openGame(id, chapter: .updates)
        m.openComeback(id)
        let newest = try #require(m.comebackPage?.summary.updates.first?.id)
        m.comebackSeeWhatsNew(id)
        #expect(m.nav.comebackOpen == nil)
        #expect(m.nav.selected?[id] == newest, "the newest update in range is the one shown")
        #expect(m.playStatus(id) == status, "a tap on the primary action is not a return (Jun)")
    }

    @Test("Simulate update's Update with fixes carries categorised new and fixed lines")
    func mixedStandIn() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-sim-\(UUID().uuidString).json"))
        m.resetDemo()
        let r = m.simulatedRelease(gameID: "dawnwalker", kind: .mixed, arrives: .now)
        let cats = r.notes.flatMap(\.items).compactMap(\.category)
        #expect(cats.filter { $0 == "new" }.count == 3)
        #expect(cats.filter { $0 == "fixed" }.count == 3)
        #expect(AppModel.SimKind.mixed.label == "Update with fixes")
        let s = ComebackSummary(releases: [r], since: Date.now.addingTimeInterval(-86_400))
        #expect(s.fixedCount == 3 && s.newCount == 3)
    }

    @Test("bug-214 (R-7): an update that arrives after the break page opened is counted on it")
    func lateHistoryReachesTheOpenPage() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-late-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = "dawnwalker"
        m.setStatus(id, .owned)
        m.setPlayStatus(id, .onBreak(reason: .stuck, since: PlayStatus.openEnded))
        m.openGame(id, chapter: .updates)
        m.openComeback(id)
        let before = try #require(m.comebackPage?.summary.updates.count)
        let late = m.simulatedRelease(gameID: id, kind: .major, arrives: .now.addingTimeInterval(-3_600))
        m.gameReleases[id] = (m.gameReleases[id] ?? []) + [late]
        #expect(m.comebackPage?.summary.updates.count == before + 1, "the page re-counts when the history lands")
        #expect(m.comebackPage?.summary.since == PlayStatus.openEnded, "the same break, not a new one")
    }
}
