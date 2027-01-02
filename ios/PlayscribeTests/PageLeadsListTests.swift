import Foundation
import Testing
@testable import Playscribe

/// bug-340 (Terry, build 34: Elden Ring's page and the tour showed PC-only Patch 1.17 beside a list that starts at 1.14) and bug-320 (PC
/// patches with no PS5 row were listed nowhere, so Hogwarts Legacy's page and tile named different dates).
@MainActor
struct PageLeadsListTests {
    private func model(_ releases: [Release]) -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "lead-\(UUID().uuidString).json"))
        m.data = PersistedState(collection: [])
        m.data.simulated = releases
        return m
    }

    /// `ps5` nil: live on PC with no PS5 row.
    private func release(_ id: String, daysAgo: Int, ps5: Verification?, notes: Bool = true, launch: Bool? = nil) -> Release {
        let day = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        func live(_ v: Verification) -> Field<Date> { Field(value: day, verification: v, sourceID: "s", checkedAt: day) }
        var platforms = [PlatformRelease(platform: .pc, status: .live, liveAt: live(.official), verification: .official)]
        if let ps5 { platforms.append(PlatformRelease(platform: .ps5, status: .live, liveAt: live(ps5), verification: ps5)) }
        var r = Release(id: id, gameID: "t", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: day,
                        notes: notes ? [NoteSection(title: "Changes", items: [NoteItem(text: "Fixed a crash", spoiler: nil)])] : [],
                        sourceIDs: [], platforms: platforms, headline: nil)
        r.launch = launch
        return r
    }

    @Test("Elden Ring: the page and the tour open on the list's first row, not on a PC patch")
    func pageTourAndListAgree() {
        let m = model([release("1.17", daysAgo: 500, ps5: .assumed), release("1.14", daysAgo: 800, ps5: .reported), release("1.13", daysAgo: 840, ps5: .official)])
        let list = m.timelineSplit("t")
        #expect(list.ps5.map(\.id) == ["1.14", "1.13"] && list.pc.map(\.id) == ["1.17"])
        m.openGame("t")
        #expect(m.selectedRelease("t")?.id == "1.14")
        #expect(AppModel.firstTourRelease(m.releases("t"))?.id == "1.14")
        let day = m.releases("t")[0].latestDate.shortDay
        #expect(HonestMiss.pcOnlyLine(m.releases("t")) == nil)
        #expect(HonestMiss.seenOnPCLine(m.releases("t")) == "The latest update was seen on PC on \(day). It isn’t confirmed on PS5.")
        var named = m.releases("t")
        named[0].displayName = "Patch 1.17"
        #expect(HonestMiss.seenOnPCLine(named) == "Patch 1.17 was seen on PC on \(day). It isn’t confirmed on PS5.")
        #expect(HonestMiss.seenOnPCLine([release("1.17", daysAgo: 500, ps5: .assumed)]) == "The latest update was seen on PC on \(day). It isn’t confirmed on PS5.", "one update, and it isn't confirmed")
    }

    @Test("The tour never opens a PC patch, a launch marker or an update with no notes")
    func whatTheTourOpens() {
        #expect(AppModel.firstTourRelease([release("pc", daysAgo: 100, ps5: .assumed)]) == nil)
        #expect(AppModel.firstTourRelease([release("launch", daysAgo: 1, ps5: .official, launch: true), release("u", daysAgo: 9, ps5: .official)])?.id == "u")
        #expect(AppModel.firstTourRelease([release("n", daysAgo: 1, ps5: .official, notes: false), release("u", daysAgo: 9, ps5: .official)]) == nil)
        #expect(AppModel.firstTourRelease([release("likely", daysAgo: 3, ps5: .assumed)])?.id == "likely", "under 30 days a likely update leads the list, so it may open")
    }

    @Test("PC patches with no PS5 row are listed under PC updates only, and never count as PS5 ones")
    func pcPatchesAreListed() throws {
        let m = model([release("new on PC", daysAgo: 20, ps5: nil), release("PS5", daysAgo: 60, ps5: .official), release("old on PC", daysAgo: 90, ps5: nil)])
        let list = m.timelineSplit("t")
        #expect(list.ps5.map(\.id) == ["PS5"] && list.pc.map(\.id) == ["new on PC", "old on PC"])
        #expect(!m.ps5Releases("t").contains { $0.ps5 == nil } && m.unreadCount("t") == 1)
        #expect(m.selectedRelease("t")?.id == "PS5")
        let r = try #require(m.release("t", "new on PC"), "its row opens")
        let page = PS5StatusLines.page(r, inPlace: false)
        #expect(page.primary == "PC update \(r.latestDate.shortDay)" && page.note == "This update was seen on PC. Not confirmed on PS5.")
        #expect(page.version == nil)
        #expect(UpdateRowText(r).status == "Not confirmed on PS5")
    }

    @Test("Hogwarts Legacy: the tile, its spoken label, the list and the page name one update")
    func tileAndPageAgree() throws {
        let m = model([release("Dec 2026", daysAgo: 31, ps5: nil), release("Jan 2025", daysAgo: 700, ps5: .assumed)])
        let first = try #require(m.timelineSplit("t").pc.first)
        #expect(first.id == "Dec 2026")
        #expect(m.tilePCStory("t")?.day == first.latestDate)
        #expect(m.selectedRelease("t")?.id == first.id)
        #expect(HonestMiss.aboveListLine([first] + m.releases("t")) == "These updates were seen on PC. None is confirmed on PS5 yet.")
    }

    @Test("\"PC only\" is said only of an update its studio keeps off PS5, never of one merely seen on PC")
    func pcOnlyNeedsAPS5RowThatSaysSo() throws {
        let ps5 = release("PS5", daysAgo: 60, ps5: .official)
        let seen = release("new on PC", daysAgo: 20, ps5: nil)
        #expect(HonestMiss.aboveListLine([seen, ps5]) == "The latest update was seen on PC on \(seen.latestDate.shortDay). It isn’t confirmed on PS5.")
        #expect(HonestMiss.aboveListLine([seen]) == HonestMiss.aboveListLine([seen, ps5]), "the same for a game's only update")
        let older = release("old on PC", daysAgo: 90, ps5: nil)
        #expect(HonestMiss.aboveListLine([seen, older]) == "These updates were seen on PC. None is confirmed on PS5 yet.")
        var announced = release("post", daysAgo: 90, ps5: .assumed)
        announced.platforms.removeAll { $0.platform == .pc }
        #expect(HonestMiss.aboveListLine([seen, announced]) == nil, "one names no platform, so the rows speak for themselves")
        let spoken = try #require(HonestMiss.aboveListLine([seen], spoken: true))
        #expect(spoken.contains(seen.latestDate.spokenDay))
        var kept = seen
        kept.platforms.append(PlatformRelease(platform: .ps5, status: .notPlanned, verification: .official))
        #expect(HonestMiss.aboveListLine([kept, ps5])?.hasPrefix("The latest update (\(kept.latestDate.shortDay)) is PC only. Latest on PS5: ") == true)
        // Solar Crown: seen on PC on 30 Oct, assumed on PS5 from 12 Nov, beside an official PS5 update of 12 Nov.
        var late = release("late", daysAgo: 64, ps5: .assumed)
        let assumedDay = Date.now.addingTimeInterval(-50 * 86_400)
        late.platforms[1].liveAt = Field(value: assumedDay, verification: .assumed, sourceID: "s", checkedAt: assumedDay)
        #expect(late.staleLikely() != nil && late.latestDate > ps5.latestDate)
        #expect(HonestMiss.aboveListLine([late, release("official", daysAgo: 51, ps5: .official)]) == nil, "its PC day is older than the PS5 update")
        #expect(HonestMiss.aboveListLine([ps5, release("old on PC", daysAgo: 90, ps5: nil)]) == nil, "nothing newer, nothing said")
    }

    @Test("Every bundled game with a history: the page opens on its list's first row")
    func everyBundledGameAgrees() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "leads-\(UUID().uuidString).json"))
        var ps5Led = 0, pcLed = 0
        for g in m.fixtures.games {
            let list = m.timelineSplit(g.id)
            if m.pcUpdatesLead(g.id) {
                pcLed += 1
                #expect(m.selectedRelease(g.id)?.id == list.pc.first?.id, "\(g.id)")
                #expect(AppModel.firstTourRelease(m.tourReleases(g.id)) == nil, "\(g.id), tour")
            } else if let first = list.ps5.first {
                ps5Led += 1
                #expect(m.selectedRelease(g.id)?.id == first.id, "\(g.id)")
                if let tour = AppModel.firstTourRelease(m.releases(g.id)) { #expect(tour.id == list.ps5.first { $0.launch != true }?.id, "\(g.id), tour") }
            } else if let first = list.pc.first, !m.ps5Releases(g.id).isEmpty {
                // Only likely rows over 30 days old: the page opens on the newest row under PC updates.
                pcLed += 1
                #expect(m.selectedRelease(g.id)?.id == first.id, "\(g.id)")
            }
        }
        // Four bundled games have a history: Dawnwalker's is official on PS5, the other three hold only old likely rows.
        #expect(ps5Led >= 1 && ps5Led + pcLed == 4)
    }

    @Test("PC updates lead the list, and the page, only once a likely row is more than a year newer than the newest PS5 row; the tour never opens that game")
    func aYearOldPS5RowStepsBack() {
        let year = model([release("PC", daysAgo: 40, ps5: .assumed), release("PS5", daysAgo: 404, ps5: .official), release("older", daysAgo: 900, ps5: .official)])
        #expect(!year.pcUpdatesLead("t") && year.selectedRelease("t")?.id == "PS5")
        #expect(AppModel.firstTourRelease(year.tourReleases("t"))?.id == "PS5")
        let past = model([release("seen", daysAgo: 30, ps5: nil), release("PC", daysAgo: 40, ps5: .assumed), release("PS5", daysAgo: 407, ps5: .official), release("older", daysAgo: 900, ps5: .official)])
        #expect(past.pcUpdatesLead("t") && past.listOrder("t").map(\.id) == ["seen", "PC", "PS5", "older"])
        #expect(past.selectedRelease("t")?.id == "seen", "the group's first row, a patch with no PS5 row included")
        #expect(AppModel.firstTourRelease(past.tourReleases("t")) == nil)
        // An update the page already shows is left out of the list; the order stays.
        #expect(past.timelineSplit("t", skipping: "seen").pc.map(\.id) == ["PC"])
        // Patches with no PS5 row never move the group up, however new (Ghost of Tsushima, Hogwarts Legacy).
        let seenOnly = model([release("seen", daysAgo: 20, ps5: nil), release("PS5", daysAgo: 900, ps5: .official)])
        #expect(!seenOnly.pcUpdatesLead("t") && seenOnly.selectedRelease("t")?.id == "PS5" && AppModel.firstTourRelease(seenOnly.tourReleases("t"))?.id == "PS5")
        // An empty PS5 row within the year still leads (Spider-Man 2).
        let near = model([release("PC", daysAgo: 40, ps5: nil), release("PS5", daysAgo: 43, ps5: .official, notes: false)])
        #expect(!near.pcUpdatesLead("t") && near.selectedRelease("t")?.id == "PS5")
    }

    @Test("A game with PC patches alone lists them, and its page still leads with the game")
    func pcOnlyGame() {
        let m = model([release("a", daysAgo: 5, ps5: nil), release("b", daysAgo: 9, ps5: nil)])
        #expect(m.pcOnlyReleases("t").map(\.id) == ["a", "b"])
        #expect(m.selectedRelease("t") == nil && m.ps5Releases("t").isEmpty)
    }
}
