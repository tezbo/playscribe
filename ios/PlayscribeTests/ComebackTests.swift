import Testing
import Foundation
@testable import Playscribe

/// s-09-comeback-page: what changed since a break, by the feed roll-up's rules (backend/test/rollup.test.ts mirrors these cases).
struct ComebackTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z")! }
    /// The clock these cases read, so "likely on PS5" stays inside its 30 days whatever day the tests run (bug-167).
    private static let now = at("2026-12-12")

    private static func item(_ text: String, _ category: String, pcOnly: Bool = false, spoiler: Bool? = nil) -> NoteItem {
        var i = NoteItem(text: text, spoiler: spoiler)
        i.category = category
        i.pcOnly = pcOnly
        return i
    }

    private static func rel(_ id: String, _ day: String, _ notes: [NoteSection], ver: Verification = .official,
                            status: PlatformStatus = .live, ps4: Bool = false) -> Release {
        var r = Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: at(day), notes: notes,
                        sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: status, verification: ver)])
        if ps4 { r.ps4 = true }
        return r
    }

    private static let releases: [Release] = [
        rel("Patch 3", "2026-12-10", [
            NoteSection(title: "Fixes", items: [
                item("Fixed the lighting in the harbour at night time", "fixed"),
                item("Fixed a crash when opening the map on a new save file", "fixed"),
                item("Fixed the shadows on the docks at sunset on PC", "fixed", pcOnly: true),
            ]),
            NoteSection(title: "New", items: [
                item("Added a new boss fight in the sunken temple", "new"),
                item("Added the secret ending cutscene to the finale", "new", spoiler: true),
            ]),
        ]),
        rel("Patch 2", "2026-12-05", [NoteSection(title: "Content", items: [item("A whole new region to explore in the frozen north", "new")])], ver: .assumed),
        rel("Patch 1", "2026-11-01", [NoteSection(title: "Fixes", items: [item("Fixed a crash when opening the map on a new save file", "fixed")])]),
        rel("PS4 patch", "2026-12-06", [NoteSection(title: "Fixes", items: [item("Fixed an issue with saving on the older console", "fixed")])], ps4: true),
        rel("Soon", "2026-12-07", [NoteSection(title: "Fixes", items: [item("Fixed an issue with the settings screen layout", "fixed")])], status: .announced),
        rel("Silent", "2026-12-08", [], ver: .assumed),
        rel("Mods", "2026-12-09", [NoteSection(title: ComebackSummary.creatorGroup, items: [item("Added a new scripting hook for map makers", "new")])]),
    ]

    @Test func countsOnlyLivePS5UpdatesSinceTheBreak() {
        let s = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.updates.map { $0.id } as [String] == ["Patch 3", "Mods", "Silent", "Patch 2"], "not the PS4 patch, the announced one or one before the day")
        #expect(s.confirmed == 2 && s.likely == 2, "assumed rows are counted apart")
        #expect(s.fixedCount == 2, "a PC-only line is not counted")
        #expect(s.newCount == 4, "spoiler and creator lines are counted, never quoted (as the roll-up)")
        #expect(s.withoutNotes == 1)
        #expect(s.stageLine == "4 updates since 1 Dec 2026", "assumed updates in range: not called PS5 updates (Iris)")
        #expect(ComebackSummary(releases: [Self.releases[0], Self.releases[6]], since: Self.at("2026-12-01"), now: Self.now).stageLine == "2 PS5 updates since 1 Dec 2026")
        #expect(s.eyebrow == "Since your break")
    }

    @Test func newLinesSkipSpoilersAndCreatorGroups() {
        let s = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.newLines.map { $0.text } as [String] == ["Added a new boss fight in the sunken temple", "A whole new region to explore in the frozen north"])
        #expect(s.newLines.map { $0.caption } as [String] == ["Patch 3", "Patch 2, likely on PS5"], "each line is captioned with its update; an assumed one carries the hedge")
    }

    @Test func aBugBreakLeadsWithFixesCrashFirst() {
        let s = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), now: Self.now)
        let g = s.groups(lead: .fixes)
        #expect(g.map { $0.heading } as [String] == ["Fixes since your break", "New since your break"])
        #expect(g[0].countLine == "Lists 2 fixes")
        #expect(g[0].lines.first?.text == "Fixed a crash when opening the map on a new save file", "crash, freeze and save fixes come first")
    }

    @Test func otherwiseNewLeadsAndFixesAreACount() {
        let s = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), finished: true, now: Self.now)
        let g = s.groups(lead: .new)
        #expect(g.map { $0.heading } as [String] == ["New since you finished", "Fixes since you finished"])
        #expect(g[1].lines.isEmpty && g[1].countLine == "Lists 2 fixes")
        #expect(s.eyebrow == "Since you finished")
        #expect(s.addsSomething)
    }

    @Test func oneUpdateIsNamedAndAnAssumedOneIsOnlyLikely() {
        let one = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-10"), now: Self.now)
        #expect(one.stageLine == "Patch 3 is out on PS5")
        let assumed = ComebackSummary(releases: [Self.releases[1]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(assumed.stageLine == "Patch 2 is likely on PS5", "never Out on PS5 for an assumed row (bug-141)")
    }

    /// bug-152 (Iris, 15 Dec): a pending row (the publisher's post doesn't name PS5 yet) joins assumed: counted as likely, its
    /// lines carry the hedge, and the stage never calls it a PS5 update.
    @Test func aPendingUpdateIsOnlyLikelyToo() {
        let pending = Self.rel("Patch 4", "2026-12-11", [NoteSection(title: "New", items: [Self.item("Added a lighthouse to climb on the cliffs", "new")])], ver: .pending)
        let one = ComebackSummary(releases: [pending], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.likely == 1 && one.confirmed == 0)
        #expect(one.stageLine == "Patch 4 is likely on PS5")
        #expect(one.newLines.map { $0.caption } as [String] == ["Patch 4, likely on PS5"])
        let two = ComebackSummary(releases: [Self.releases[0], pending], since: Self.at("2026-12-01"), now: Self.now)
        #expect(two.stageLine == "2 updates since 1 Dec 2026", "a pending update is not called a PS5 update")
    }

    @Test func aBugBreakLeadsTheCountWithFixesAndTheReasonLinesAreWorded() {
        let s = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.fixedCount == 2)
        #expect(s.countLine(lead: .fixes) == "The \(s.updates.count) \(s.likely == 0 ? "PS5 updates" : "updates") since your break list 2 fixes.", "bug-229: a subject and how many updates")
        #expect(s.countLine(lead: .new) == s.stageLine, "only a bug break leads with fixes")
        let none = ComebackSummary(releases: [Self.releases[1]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(none.fixedCount == 0 && none.countLine(lead: .fixes) == none.stageLine, "no fixes listed: the update count stays")
        let one = ComebackSummary(releases: [Self.rel("Solo", "2026-12-04", [NoteSection(title: "Fixes", items: [Self.item("Fixed a crash when opening the map on a new save file", "fixed")])])], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.fixedCount == 1 && one.countLine(lead: .fixes) == "Solo lists 1 fix.", "singular")
        #expect(one.countLine(lead: .fixes) != "Solo lists 1 fixes.")
        #expect(BreakReason.bug.comebackLine == "You took a break because of a bug or crash.")
        #expect(BreakReason.waitingForContent.comebackLine == "You were waiting for new content.")
        #expect(BreakReason.drifted.comebackLine == nil, "drifted off: no line at all")
    }

    /// bug-224 (Jun, v0.8 candidate): Hotfix 1.2.1's notes are one unsorted "7 changes" group, so the fix count was 0 and the page said "no
    /// fixes" above a crash fix. Unsorted notes say how many changes they list and never claim "no fixes".
    @Test func unsortedNotesNeverSayNoFixes() {
        let reason = "You took a break because of a bug or crash."
        var items: [NoteItem] = []
        for n in 1...7 { items.append(NoteItem(text: "Multiple optimization changes to reduce Out of Memory crashes \(n)", spoiler: nil)) }
        let unsorted = Self.rel("Hotfix", "2026-12-04", [NoteSection(title: "Changes", items: items)])
        let one = ComebackSummary(releases: [unsorted], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.fixedCount == 0 && one.unsortedCount == 7)
        #expect(one.reasonLine(reason, lead: .fixes) == reason + " This update lists 7 changes. The notes aren’t sorted, so a fix may be among them.")
        #expect(one.countLine(lead: .fixes) == "Hotfix lists 7 changes.")
        let two = ComebackSummary(releases: [unsorted, Self.releases[1]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(two.reasonLine(reason, lead: .fixes)?.contains("no fixes") == false, "a pair with unsorted notes claims nothing about fixes")
        // bug-319 (Ezra): only some are unsorted (the other update's one change is typed new), so the line says how many.
        #expect(two.changeCount == 8 && two.unsortedCount == 7)
        #expect(two.reasonLine(reason, lead: .fixes) == reason + " These updates list 8 changes. None is marked as a fix, but 7 aren’t sorted, so a fix may be among those.")
        // Mixed: sorted fixes count, and the unsorted update says more may be among its changes.
        let sortedFix = Self.rel("Fix", "2026-12-05", [NoteSection(title: "Fixes", items: [Self.item("Fixed a crash when opening the map on a new save file", "fixed")])])
        let mixed = ComebackSummary(releases: [unsorted, sortedFix], since: Self.at("2026-12-01"), now: Self.now)
        #expect(mixed.countLine(lead: .fixes) == "The 2 PS5 updates since your break list 1 fix.")
        #expect(mixed.reasonLine(reason, lead: .fixes) == reason + " 7 of the 8 changes aren’t sorted, so more fixes may be among those.")
        // The alert says the same, and "lists N fixes" only for sorted notes.
        #expect(ComebackAlertWords.body(label: "Dawnwalker Hotfix 1.2.1", ownFixed: 0, ownNew: 0, ownChanges: 7, hasNotes: true, count: 1,
                                        finished: false, reason: "bug") == "Dawnwalker Hotfix 1.2.1 lists 7 changes.")
    }

    /// bug-295 (Quinn; Nadia's call for 0.8.1): the page never says that an update lists a new difficulty setting or a Story mode. The first
    /// two are Dawnwalker's real notes; "Update 1.2 lists a new difficulty setting." was false.
    @Test func aStuckBreakClaimsNoNewDifficultyOrStoryMode() {
        let notes = [
            "You can access NG+ from the main menu \u{2013} after choosing your base save and difficulty option, it will start from the beginning of the game.",
            "Update to the Story mode: Pick between the Forgiving game difficulty (previously called Story) and a new Story mode with additional combat assist.",
            "Fixed issues that caused significant difficulty spikes during the \"Home Sweet Home\" quest.",
            "Fixed - Bridge ghost in Story mode",
            "Added a new Story Mode stage",
        ]
        for (i, text) in notes.enumerated() {
            let r = Self.rel("Update 1.\(i)", "2026-12-04", [NoteSection(title: "New", items: [Self.item(text, "new")])])
            let s = ComebackSummary(releases: [r], since: Self.at("2026-12-01"), now: Self.now)
            #expect(s.updates.count == 1, "SETUP: the update is counted")
            for lead in [ComebackLead.balance, .fixes, .new] { #expect(s.modeLine(lead: lead) == nil, "\(text)") }
        }
    }

    /// bug-224: the pushed alert is the fourth place the count speaks (page count line, page reason line and the stage line are the
    /// same two strings; VoiceOver reads them). Unsorted notes: "lists 7 changes"; sorted fixes: "lists N fixes"; neither: no claim.
    @Test func thePushedAlertCountsUnsortedChangesAndNeverClaimsNoFixes() {
        let snap = ComebackAlertSnapshot(games: ["g": .init(since: "2026-12-01", finished: false, reason: "bug", updates: [], addsSomething: true)])
        func body(_ digest: [String: Any]) -> String? {
            snap.body(userInfo: ["gameId": "g", "releaseId": "r", "label": "Dawnwalker Hotfix 1.2.1", "day": "2026-12-10", "digest": digest])
        }
        #expect(body(["new": 0, "fixed": 0, "unsorted": true, "other": 7]) == "Dawnwalker Hotfix 1.2.1 lists 7 changes.")
        #expect(body(["new": 0, "fixed": 0, "unsorted": true, "other": 1]) == "Dawnwalker Hotfix 1.2.1 lists 1 change.")
        #expect(body(["new": 0, "fixed": 3]) == "Dawnwalker Hotfix 1.2.1 lists 3 fixes.")
        #expect(body(["new": 0, "fixed": 0])?.contains("no fixes") == false)
    }

    @Test func aBugBreakWithNoFixCountedGivesTheChangesInTheRightNumber() {
        let reason = "You took a break because of a bug or crash."
        let one = ComebackSummary(releases: [Self.releases[1]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.reasonLine(reason, lead: .fixes) == reason + " This update lists 1 change. None is marked as a fix.")
        let two = ComebackSummary(releases: Self.releases.filter { ["Patch 2", "Mods"].contains($0.id) }, since: Self.at("2026-12-01"), now: Self.now)
        #expect(two.updates.count == 2 && two.fixedCount == 0)
        #expect(two.reasonLine(reason, lead: .fixes) == reason + " These updates list 2 changes. None is marked as a fix.")
        #expect(two.reasonLine(reason, lead: .new) == reason, "only a bug break adds the sentence")
        let withFixes = ComebackSummary(releases: Self.releases, since: Self.at("2026-12-01"), now: Self.now)
        #expect(withFixes.reasonLine(reason, lead: .fixes) == reason)
        #expect(one.reasonLine(nil, lead: .fixes) == nil)
    }

    @Test func nothingSinceTheDayIsEmptyAndAFinishedGameWithNothingNewGetsNoPage() {
        #expect(ComebackSummary(releases: Self.releases, since: Self.at("2027-01-01"), now: Self.now).isEmpty)
        let fixesOnly = ComebackSummary(releases: [Self.releases[2]], since: Self.at("2026-10-01"), finished: true, now: Self.now)
        #expect(!fixesOnly.addsSomething)
    }

    @Test func remindMeTonightIsSevenOrAnHourLater() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
        let seven = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 19))!
        #expect(ComebackReminder.fireDate(now: noon, calendar: cal) == seven)
        let late = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18, minute: 30))!
        #expect(ComebackReminder.fireDate(now: late, calendar: cal) == late.addingTimeInterval(3600), "after 6 pm: in 1 hour")
    }

    /// bug-224 (Quinn, 0454de88): the feed marks unsorted notes `other`, not a missing category; both count as unsorted.
    @Test func otherCategoryItemsCountAsUnsortedNextToSortedFixes() {
        let other = (1...5).map { Self.item("Multiple optimization changes to reduce crashes number \($0)", "other") }
        let rs = [Self.rel("Hotfix 1.2.1", "2026-12-10", [NoteSection(title: "Changes", items: other)]),
                  Self.rel("Patch 2", "2026-12-09", [NoteSection(title: "Fixes", items: [Self.item("Fixed the lighting in the harbour at night time", "fixed")])])]
        let s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.unsortedCount == 5 && s.unsortedUpdates == 1 && s.fixedCount == 1)
        #expect(s.reasonLine("You took a break because of a bug or crash.", lead: .fixes)?.contains("aren’t sorted, so more fixes may be among those") == true)
        let only = ComebackSummary(releases: [rs[0]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(only.reasonLine("x", lead: .fixes)?.contains("a fix may be among them") == true)
    }

    /// bug-233 and Jun's Leah (c689dd1a): the count under a heading counts the update's own items; the lines under it are the first of
    /// them, and "and N more" names the rest, so count == lines + more for every reason, spoilers and short lines included.
    @Test func theCountAndTheLinesComeFromOneSet() {
        let fixes = (1...8).map { Self.item("Fixed the lighting problem number \($0) in the harbour", "fixed") }
        let news = (1...3).map { Self.item("Added a brand new region number \($0) to explore", "new") }
        let balance = (1...2).map { Self.item("Reduced the health of boss number \($0) by ten percent", "balance") }
        let junk = [Self.item("Fixed a secret ending cutscene that spoils the finale", "fixed", spoiler: true),
                    Self.item("Fixed it", "fixed")]
        let rs = [Self.rel("Patch 2", "2026-12-10", [NoteSection(title: "All", items: fixes + news + balance + junk)])]
        let s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        for lead in [ComebackLead.fixes, .new, .balance] {
            for g in s.groups(lead: lead) where !g.lines.isEmpty {
                let counted = Int(g.countLine.split(separator: " ").dropFirst().first ?? "") ?? -1
                #expect(counted == g.lines.count + g.more, "\(g.heading): the count is the lines shown plus the more")
            }
        }
        let f = s.groups(lead: .fixes)[0]
        #expect(f.countLine == "Lists 10 fixes" && f.lines.count == ComebackSummary.shown && f.more == 5, "every fix item is counted; the rest is \"and 5 more\"")
        #expect(s.countLine(lead: .fixes) == "Patch 2 lists 10 fixes.", "the top line counts the same set")
        #expect(s.groups(lead: .balance)[0].countLine == "Lists 2 balance changes" && s.groups(lead: .balance)[0].more == 0)
    }

    /// Jun's Leah, c689dd1a, Valhalla Update 1.8.0: "lists 161 changes", the update's count line and "Lists 9 new changes" disagreed
    /// (the feed's line counted 3 items the app files as PC-only, and the group counted only the lines it quotes). One set now.
    @Test func everyCountOnTheBreakPageAddsUp() {
        func many(_ n: Int, _ cat: String, _ word: String) -> [NoteItem] { (1...n).map { Self.item("\(word) entry number \($0) in the notes", cat) } }
        var pc = Self.item("Fixed the shadows on the docks at sunset on PC", "other"); pc.pcOnly = true
        var r = Self.rel("Update 1.8.0", "2026-12-10", [NoteSection(title: "Changes", items:
            many(20, "new", "Added thing") + many(15, "balance", "Tuned stat") + many(126, "other", "Adjusted value") + [pc, pc, pc])])
        r.headline = "20 new things, 15 balance changes and 129 other changes"
        let s = ComebackSummary(releases: [r], since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.changeCount == 161 && s.newCount == 20 && s.balanceCount == 15)
        #expect(s.countLine(lead: .fixes) == "Update 1.8.0 lists 161 changes.")
        #expect(s.brings(lead: .fixes).first?.headline == "20 new things, 15 balance changes and 126 other changes", "20 + 15 + 126 = 161")
        let g = s.groups(lead: .fixes)
        #expect(g.first { $0.heading.hasPrefix("New") }?.countLine == "Lists 20 new changes", "the group counts the same 20, not the lines it quotes")
        #expect(g.first { $0.heading.hasPrefix("New") }?.more == 20 - ComebackSummary.shown)
        // A subtitle that is not a count line is left alone.
        r.headline = "Update 1.8.0: Ravensthorpe"
        #expect(ComebackSummary(releases: [r], since: Self.at("2026-12-01"), now: Self.now).brings(lead: .fixes).first?.headline == "Update 1.8.0: Ravensthorpe")
    }

    /// mf-04 (Remy on #1157): the weapon-animation line Leah saw was typed "fixed" by the feed, so the page cannot tell; backend #1148 fixes
    /// that typing. The page's own part: it quotes exactly the lines typed "fixed" and counts the unsorted ones in the caveat, never as
    /// example fixes. This passes on main too: it pins the rule and is not the change.
    @Test func aBugBreakQuotesOnlyLinesTypedFixed() {
        let rs = [Self.rel("Hotfix 1.2.1", "2026-12-10", [NoteSection(title: "Changes", items: [Self.item("Adjusted the speed of the weapon animations a little", "other")])]),
                  Self.rel("Patch 2", "2026-12-09", [NoteSection(title: "Fixes", items: [Self.item("Fixed the lighting in the harbour at night time", "fixed")])])]
        let s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        let fixes = s.groups(lead: .fixes).first
        #expect(fixes?.lines.map(\.text) == ["Fixed the lighting in the harbour at night time"])
        #expect(fixes?.more == 0, "the count and the lines are the same set")
        #expect(s.unsortedCount == 1)
    }

    /// bug-319 item 3 (Jun's Valhalla 1.8.0): 20 new things and 15 balance changes sorted, 126 not. The page said "The notes aren’t sorted"
    /// over a sorted breakdown. It says so of all the notes only when every change is unsorted, and otherwise how many are.
    @Test func theUnsortedLineMatchesHowManyAreUnsorted() {
        func rel(new: Int, balance: Int, other: Int) -> Release {
            var items: [NoteItem] = []
            for n in 0..<new { items.append(Self.item("Added a new region to explore, number \(n) of many", "new")) }
            for n in 0..<balance { items.append(Self.item("Reduced the health of enemy type \(n) by ten percent", "balance")) }
            for n in 0..<other { items.append(Self.item("Adjusted the speed of the weapon animations a little \(n)", "other")) }
            return Self.rel("Update 1.8.0", "2026-12-04", [NoteSection(title: "Changes", items: items)])
        }
        let bug = "You took a break because of a bug or crash."
        let stuck = "You took a break because you got stuck."
        let mixed = ComebackSummary(releases: [rel(new: 20, balance: 15, other: 126)], since: Self.at("2026-12-01"), now: Self.now)
        #expect(mixed.changeCount == 161 && mixed.unsortedCount == 126)
        #expect(mixed.reasonLine(bug, lead: .fixes) == bug + " This update lists 161 changes. None is marked as a fix, but 126 aren’t sorted, so a fix may be among those.")
        #expect(mixed.reasonLine(bug, lead: .fixes)?.contains("The notes aren’t sorted") == false, "part of the notes are sorted")
        let noBalance = ComebackSummary(releases: [rel(new: 20, balance: 0, other: 126)], since: Self.at("2026-12-01"), now: Self.now)
        #expect(noBalance.reasonLine(stuck, lead: .balance) == stuck + " 126 of the 146 changes aren’t sorted, so a balance change may be among those.")
        let one = ComebackSummary(releases: [rel(new: 4, balance: 0, other: 1)], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.reasonLine(bug, lead: .fixes) == bug + " This update lists 5 changes. None is marked as a fix, but 1 isn’t sorted, so it may be one.")
        let oneMore = ComebackSummary(releases: [rel(new: 4, balance: 0, other: 1), Self.rel("Fix", "2026-12-05", [NoteSection(title: "Fixes", items: [Self.item("Fixed a crash when opening the map on a new save file", "fixed")])])],
                                      since: Self.at("2026-12-01"), now: Self.now)
        #expect(oneMore.reasonLine(bug, lead: .fixes)?.hasSuffix(" 1 of the 6 changes isn’t sorted, so it may be another fix.") == true)
        #expect(oneMore.reasonLine(bug, lead: .fixes)?.contains("The notes for") == false)
        let sorted = ComebackSummary(releases: [rel(new: 4, balance: 2, other: 0)], since: Self.at("2026-12-01"), now: Self.now)
        #expect(sorted.reasonLine(bug, lead: .fixes) == bug + " This update lists 6 changes. None is marked as a fix.", "every change sorted: no line about sorting, and none typed fixed says so")
    }

    /// bug-296 (was mf-04): a break for being stuck gives the count of changes when none is typed "balance", never "no balance changes".
    @Test func aStuckBreakWithNoBalanceChangeCountedGivesTheChanges() {
        let reason = "You took a break because you got stuck."
        let fixOnly = ComebackSummary(releases: [Self.rel("Patch 2", "2026-12-09", [NoteSection(title: "Fixes", items: [Self.item("Fixed the lighting in the harbour at night time", "fixed")])])],
                                      since: Self.at("2026-12-01"), now: Self.now)
        #expect(fixOnly.reasonLine(reason, lead: .balance) == reason + " This update lists 1 change.")
        let unsorted = ComebackSummary(releases: [Self.rel("Hotfix", "2026-12-09", [NoteSection(title: "Changes", items: [Self.item("Adjusted the speed of the weapon animations a little", "other")])])],
                                       since: Self.at("2026-12-01"), now: Self.now)
        #expect(unsorted.reasonLine(reason, lead: .balance) == reason + " The notes aren’t sorted, so a balance change may be among them.")
        let withBalance = ComebackSummary(releases: [Self.rel("Patch 3", "2026-12-09", [NoteSection(title: "Balance", items: [Self.item("Reduced the health of the second boss by ten percent", "balance")])])],
                                          since: Self.at("2026-12-01"), now: Self.now)
        #expect(withBalance.reasonLine(reason, lead: .balance) == reason, "with a balance change listed the line stays as it was")
    }

    /// bug-296 (Quinn, on the live feed; Nadia's rule): the page never says "no fixes" or "no balance changes". Fortnite's updates have no
    /// notes at all, and the page said "These updates list no fixes."
    @Test func updatesWithNoNotesSayThereAreNoNotes() {
        let rs = [Self.rel("Update 44.10", "2026-12-10", []), Self.rel("Update 44.00", "2026-12-06", [])]
        var s = ComebackSummary(releases: rs, since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.updates.count == 2 && s.noNotesUpdates == 2, "SETUP: both are counted and neither has notes")
        for lead in [ComebackLead.fixes, .balance] {
            #expect(s.reasonLine("x", lead: lead) == "x No patch notes found yet for the last 2 PS5 updates.")
        }
        #expect(s.reasonLine("x", lead: .new) == "x")
        s.notesUnreadable = true   // the feed can never read Fortnite's notes (bug-169), so never "yet"
        #expect(s.reasonLine("x", lead: .fixes) == "x Patch notes aren’t available for this game.")
        let one = ComebackSummary(releases: [rs[0]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(one.reasonLine("x", lead: .fixes) == "x No patch notes found for this update yet.")
        // One update with notes and one without: the count of changes, no claim about the other. An assumed update is never called a PS5 update.
        let mixed = ComebackSummary(releases: rs + [Self.releases[6]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(mixed.reasonLine("x", lead: .fixes) == "x These updates list 1 change. None is marked as a fix.")
        let assumed = ComebackSummary(releases: [rs[0], Self.releases[5]], since: Self.at("2026-12-01"), now: Self.now)
        #expect(assumed.likely == 1 && assumed.reasonLine("x", lead: .fixes) == "x")
    }

    /// bug-296: Dawnwalker on a stuck break said "1 balance change" with the unsorted notes of Update 1.1 beside it, which hold more.
    @Test func aStuckBreakSaysMoreBalanceChangesMayBeAmongUnsortedNotes() {
        let sorted = Self.rel("Update 1.2", "2026-12-09", [NoteSection(title: "Balance", items: [Self.item("Adjusted how often enemies use their abilities during combat.", "balance")])])
        let plain = Self.rel("Update 1.1", "2026-12-04", [NoteSection(title: "Changes", items: [
            NoteItem(text: "Rebalanced the cost of upgrading items, especially on higher levels.", spoiler: nil),
            NoteItem(text: "Reduced the health of boars and wolves on higher levels.", spoiler: nil)])])
        let s = ComebackSummary(releases: [sorted, plain], since: Self.at("2026-12-01"), now: Self.now)
        #expect(s.balanceCount == 1 && s.unsortedCount == 2)
        #expect(s.reasonLine("x", lead: .balance) == "x 2 of the 3 changes aren’t sorted, so more balance changes may be among those.")
    }

    /// bug-296: PC-only lines are left out of the counts, and a fix can be filed under a "new" heading (Vampire Survivors 1.15). Neither
    /// lets the page say that there are none, and an update whose notes are all PC lines does have notes.
    @Test func leftOutOrMisfiledFixesNeverReadAsNone() {
        let pcFix = Self.item("Fixed not being able to interact with scrollbar on secrets page with the mouse", "new", pcOnly: true)
        let misfiled = Self.item("Fixed Arch Angle not being able to crit by default", "new")
        let both = ComebackSummary(releases: [Self.rel("Update 1.15", "2026-12-09", [NoteSection(title: "New", items: [pcFix, misfiled])])],
                                   since: Self.at("2026-12-01"), now: Self.now)
        #expect(both.reasonLine("x", lead: .fixes) == "x This update lists 1 change. None is marked as a fix.")
        #expect(both.reasonLine("x", lead: .balance) == "x This update lists 1 change.")
        let pcOnly = ComebackSummary(releases: [Self.rel("Update 1.16", "2026-12-09", [NoteSection(title: "New", items: [pcFix])])],
                                     since: Self.at("2026-12-01"), now: Self.now)
        #expect(pcOnly.updates.count == 1 && pcOnly.changeCount == 0 && pcOnly.noNotesUpdates == 0)
        #expect(pcOnly.reasonLine("x", lead: .fixes) == "x", "notes with PC lines only: no claim, and not \"no patch notes\"")
    }

    /// Remy on #1156: the guard is only for none. A break with an update, and a launch beside it, keeps its reason sentences.
    @Test func aBreakWithAnUpdateAndALaunchKeepsItsReasonSentences() {
        let launch = ContentLaunch(id: "a", name: "A", kind: .expansion, date: "2026-12-05")
        let s = ComebackSummary(releases: [Self.rel("Patch 2", "2026-12-09", [NoteSection(title: "Changes", items: [Self.item("Added a new region to explore in the north", "new")])])],
                                since: Self.at("2026-12-01"), now: Self.now, launches: [launch])
        #expect(s.reasonLine("x", lead: .fixes) == "x This update lists 1 change. None is marked as a fix.")
        #expect(s.reasonLine("x", lead: .balance) == "x This update lists 1 change.")
    }
}
