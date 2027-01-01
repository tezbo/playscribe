import Foundation
import Testing
@testable import Playscribe

/// bug-313 (Jun's Leah on 0.8.1; Nadia, Iris): a break because of a bug. "What these updates bring" gives each update its own fixes, crash,
/// freeze and save first, then the feed's key changes, never a balance change, and nothing that already shows above. bug-316: the words for
/// "A year or more".
struct BugBreakLinesTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z") ?? .distantPast }
    private static let now = at("2026-12-24")

    private static func item(_ text: String, _ category: String, spoiler: Bool? = nil, pcOnly: Bool = false, note: Bool = false) -> NoteItem {
        var i = NoteItem(text: text, spoiler: spoiler)
        i.category = category; i.pcOnly = pcOnly; i.note = note
        return i
    }
    private static func rel(_ id: String, _ day: String, _ items: [NoteItem], headline: String? = nil, keys: [String] = [], ver: Verification = .official) -> Release {
        Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: at(day),
                notes: [NoteSection(title: "Changes", items: items)], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live, verification: ver)], headline: headline, summary: nil, keyChanges: keys)
    }
    private static func summary(_ rs: [Release], since: Date = at("2026-01-01")) -> ComebackSummary { ComebackSummary(releases: rs, since: since, now: now) }

    private static let slow = "Now has up to x0.6 animation speed when speed stat is 53.5 or lower"
    private static let fast = "Now has x1 animation speed when speed stat is 76.4"

    /// Valhalla 1.8.0: no line is a fix, and the feed's key changes are a feature and two weapon speeds.
    @Test func weaponSpeedsNeverStandInForAFix() {
        let r = Self.rel("Update 1.8.0", "2026-11-05", [
            Self.item("You can now start your quest all over again after completing the main story.", "new"),
            Self.item(Self.slow, "balance"), Self.item(Self.fast, "balance"),
        ], headline: "1 new thing and 2 balance changes", keys: ["New Game+", Self.slow, Self.fast])
        let s = Self.summary([r])
        #expect(s.brings(lead: .fixes).first?.changes == ["New Game+"])
        #expect(s.brings(lead: .new).first?.changes == ["New Game+", Self.slow, Self.fast], "any other break is as it was")
        #expect(!s.groups(lead: .fixes).contains { $0.lines.contains { $0.text == Self.slow } })
    }

    @Test func aBalanceOnlyUpdateKeepsItsNameAndCount() {
        let r = Self.rel("Update 2", "2026-11-05", [Self.item(Self.slow, "balance"), Self.item(Self.fast, "balance")], headline: "2 balance changes", keys: [Self.slow, Self.fast])
        let b = Self.summary([r]).brings(lead: .fixes)
        #expect(b.map(\.title) == ["Update 2"] && b.first?.headline == "2 balance changes" && b.first?.changes.isEmpty == true)
        let bare = Self.rel("Update 2", "2026-11-05", [Self.item(Self.slow, "balance")], keys: [Self.slow])
        #expect(Self.summary([bare]).brings(lead: .fixes).isEmpty, "no headline and nothing left: left out, as an empty update always was")
    }

    /// The feed's three key changes hold no fix; the update's notes do. The page's Fixes group shows the first five, so each update adds the next.
    @Test func eachUpdateAddsItsOwnFixesThatAreNotAbove() {
        let five = (1...5).map { Self.item("Fixed a crash in mission number \($0) of the campaign", "fixed") }
        let long = Self.item("Fixed a door" + String(repeating: " and a door", count: 18), "fixed")
        #expect(long.text.count > ComebackSummary.longestLead && long.text.count <= 220, "SETUP: \(long.text.count)")
        let a = Self.rel("Update 3", "2026-12-10", five + [Self.item("Added a photo mode to the pause menu", "new")],
                         headline: "1 new thing and 5 fixes", keys: ["Added a photo mode to the pause menu"])
        let b = Self.rel("Update 2", "2026-12-01", [
            long, Self.item("Fixed the lighting in the harbour at night time", "fixed"),
            Self.item("Fixed the lost ending scene of the story", "fixed", spoiler: true),
            Self.item("Fixed the shadows on the docks at sunset", "fixed", pcOnly: true),
            Self.item("Fixed lost progress when saving in the harbour", "fixed"),
        ], headline: "5 fixes", keys: ["New skins for every boat"])
        let s = Self.summary([a, b])
        let top = s.groups(lead: .fixes).first
        // "saving" is urgent too, so it joins the five crashes' rank, after them in the page's order.
        #expect(top?.heading == "Fixes since your break" && top?.lines.map(\.text) == five.map(\.text), "the group at the top is as it was")
        let brings = s.brings(lead: .fixes)
        #expect(brings.map(\.title) == ["Update 3", "Update 2"])
        #expect(brings.first?.changes == ["Added a photo mode to the pause menu"], "its five fixes are all above")
        #expect(brings.last?.changes == ["Fixed lost progress when saving in the harbour", "Fixed the lighting in the harbour at night time", "New skins for every boat"],
                "saves first; the long, spoiler and PC lines never fill a place")
        let all = (top?.lines.map(\.text) ?? []) + brings.flatMap(\.changes) + s.groups(lead: .fixes).dropFirst().flatMap { $0.lines.map(\.text) }
        #expect(Set(all.map(ComebackSummary.lineKey)).count == all.count, "a line shows twice: \(all)")
        #expect(s.groups(lead: .fixes).map(\.heading) == ["Fixes since your break"], "its one new line shows above, so there is no New group")
    }

    /// Dawnwalker 1.2 (Quinn on #1229): one new line shows above and the rest are too long to list, so "Lists 4 new changes" stood alone.
    @Test func aNewGroupWithNoLineLeftIsLeftOut() {
        let long = (1...3).map { Self.item("Added \($0) " + String(repeating: "and a long tale about it ", count: 10), "new") }
        #expect(long.allSatisfy { $0.text.count > 220 }, "SETUP: too long to list")
        let r = Self.rel("Update 1.2", "2026-12-10", [Self.item("Added a photo mode to the pause menu", "new")] + long, keys: ["Added a photo mode to the pause menu"])
        let s = Self.summary([r])
        #expect(s.newCount == 4 && s.brings(lead: .fixes).first?.changes == ["Added a photo mode to the pause menu"])
        #expect(s.groups(lead: .fixes).isEmpty)
        #expect(s.groups(lead: .new).first?.lines.count == 1, "any other break is as it was")
    }

    /// bug-330: over every update the app bundles, the feed's notes and types win, and no line we marked as a spoiler shows.
    @Test @MainActor func theFeedsNotesWinOverEveryBundledUpdateAndKeepOurSpoilerMarks() throws {
        var withNotes = 0
        for mine in Fixtures.shared.releases {
            var feed = mine
            let own = NoteItem(text: "A line that only the feed has, about the harbour lights")
            let base = mine.notes.isEmpty ? [NoteSection(title: "Changes", items: [own])] : mine.notes
            feed.notes = base.map { s in
                var s = s
                for i in s.items.indices { s.items[i].category = "fixed"; s.items[i].spoiler = nil }
                return s
            }
            let got = mine.merged(withFeed: feed).notes
            #expect(got.map(\.title) == feed.notes.map(\.title) && got.flatMap(\.items).map(\.text) == feed.notes.flatMap(\.items).map(\.text), "\(mine.id)")
            #expect(got.flatMap(\.items).allSatisfy { $0.category == "fixed" }, "\(mine.id): the feed's types")
            #expect(got.flatMap(\.items).filter { $0.spoiler == true }.count == mine.notes.flatMap(\.items).filter { $0.spoiler == true }.count, "\(mine.id): our spoiler marks")
            feed.notes = []
            #expect(mine.merged(withFeed: feed).notes == mine.notes, "\(mine.id): no notes in the feed, so ours stay")
            if !mine.notes.isEmpty { withNotes += 1 }
        }
        #expect(withNotes > 0, "SETUP: a bundled update has notes")
    }

    @Test func aSpoilerLineWithOtherWordsAroundItStaysHidden() {
        let quest = "Fixed an issue that caused Coen to deal less damage than he should during the quest."
        let mine = [NoteSection(title: "Quests", items: [NoteItem(text: quest, spoiler: true), NoteItem(text: "Short line", spoiler: true)])]
        let feed = [NoteSection(title: "Quests", items: [Self.item("Spoiler: click to reveal quest fixes " + quest, "fixed"), Self.item("Short line of another kind", "fixed")])]
        let got = NoteSection.keepingSpoilers(feed, markedIn: mine).flatMap(\.items)
        #expect(got.map { $0.spoiler == true } == [true, false] && got.allSatisfy { $0.category == "fixed" })
    }

    /// The feed's `note`: an instruction, not a change. It is not counted and never listed here.
    @Test func aNoteIsNotAChange() throws {
        let words = "IMPORTANT NOTE: New Game+ will only appear as an option after you have saved a completed game."
        let r = Self.rel("Update 1", "2026-12-10", [Self.item(words, "other", note: true), Self.item("Added a photo mode to the pause menu", "new")], headline: "1 new thing and 1 other change")
        let s = Self.summary([r])
        #expect(s.changeCount == 1 && s.unsortedCount == 0 && s.newCount == 1)
        #expect(s.brings(lead: .fixes).first?.headline == "1 new thing")
        func decode(_ json: String) throws -> NoteItem { try JSONDecoder().decode(NoteItem.self, from: Data(json.utf8)) }
        #expect(try decode(#"{"text":"A","note":true}"#).note)
        #expect(try !decode(#"{"text":"A"}"#).note)
        #expect(try !decode(#"{"text":"A","note":null}"#).note)
        #expect(try !decode(#"{"text":"A","note":"yes"}"#).note, "a bad value never costs the line")
        #expect(try JSONDecoder().decode(NoteItem.self, from: JSONEncoder().encode(Self.item("A", "other", note: true))).note, "kept in the cache")
    }

    /// bug-316 (Ezra): the count covers the last year, so the words say the last year.
    @Test func aYearOrMoreNamesTheYearItCounts() {
        let fix = [Self.item("Fixed the lighting in the harbour at night time", "fixed")]
        let a = Self.rel("Patch 2", "2026-12-10", fix), b = Self.rel("Patch 1", "2026-03-10", [Self.item("Fixed a gap in the wall near the bench", "fixed")])
        let old = Self.rel("Patch 0", "2025-11-10", [Self.item("Fixed the door of the old mill by the river", "fixed")])
        let s = Self.summary([a, b, old], since: PlayStatus.openEnded)
        #expect(s.stageLine == "2 PS5 updates in the last year")
        #expect(s.countLine(lead: .fixes) == "The 2 PS5 updates in the last year list 2 fixes.")
        #expect(s.rowLine == "In the last year: 2 PS5 updates")
        #expect(Self.summary([a], since: PlayStatus.openEnded).rowLine == "In the last year: 1 PS5 update")
        let likely = Self.rel("Patch 3", "2026-12-20", fix, ver: .assumed)
        #expect(Self.summary([likely, a], since: PlayStatus.openEnded).stageLine == "2 updates in the last year")
        #expect(ComebackSummary(releases: [a, b], since: PlayStatus.openEnded, finished: true, now: Self.now).rowLine == "In the last year: 2 PS5 updates")
        let dated = Self.summary([a, b])
        #expect(dated.rowLine == "Since your break: 2 PS5 updates" && dated.countLine(lead: .fixes) == "The 2 PS5 updates since your break list 2 fixes.")
    }
}
