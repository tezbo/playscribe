import Foundation
import Testing
@testable import Playscribe

/// bug-167 (Jun, Takashi, beta 5; Nadia's rule, Ezra's words, 18 Dec): "Likely on PS5" holds only while an update is under 30 days
/// old. After that a row seen on PC only reads "Out on PC <date>" and one whose post names no platform "Announced <date>", on the
/// update page, the game page row, the cover chip and to VoiceOver. Neither says PS5, never a bare date, and a PS5 confirmation
/// switches the row back to the normal PS5 words at once. Sort, unread, badge and alerts are unchanged.
@MainActor
struct StaleLikelyTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z") ?? .distantPast }
    private let pcDay = at("2026-08-14")

    private func release(_ verification: Verification, ps5Status: PlatformStatus = .live, pc: Bool = true) -> Release {
        let live = Field(value: pcDay, verification: .official, sourceID: "s", checkedAt: pcDay)
        var platforms: [PlatformRelease] = []
        if pc { platforms.append(PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official)) }
        platforms.append(PlatformRelease(platform: .ps5, status: ps5Status, liveAt: ps5Status == .live ? live : nil, verification: verification))
        return Release(id: "g@u", gameID: "g", displayName: "Update 9", kind: .patch, kindBasis: .studio, announcedAt: pcDay,
                       notes: [], sourceIDs: [], platforms: platforms, headline: nil)
    }

    @Test("Under 30 days an assumed update stays Likely on PS5; from day 30 it reads PC update with its date")
    func thirtyDayFlip() {
        let r = release(.assumed)
        let day29 = pcDay.addingTimeInterval(29 * 86_400), day30 = pcDay.addingTimeInterval(30 * 86_400)
        #expect(r.staleLikely(now: day29) == nil)
        #expect(PS5StatusLines(r, now: day29).primary == "Likely on PS5")
        #expect(r.staleLikely(now: day30) == .outOnPC(pcDay))
        #expect(PS5StatusLines(r, now: day30).primary == "PC update 14 Aug 2026")
        #expect(PS5StatusLines.detailsStatus(r, now: day30) == "PC update 14 Aug 2026")
        // bug-234 (Ezra, Iris): the page keeps the date, matches the row, and adds the PS5 half as its second line.
        #expect(PS5StatusLines.page(r, inPlace: false, now: day30).primary == "PC update 14 Aug 2026")
        #expect(PS5StatusLines.page(r, inPlace: true, now: day30).note == "This update was seen on PC. Not confirmed on PS5.")
    }

    @Test("bug-200: a stale PC-only row never dates the Library tile; the newest confirmed PS5 row does")
    func tileSkipsStaleRows() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "stale200-\(UUID().uuidString).json"))
        var stale = release(.assumed)          // PC day 14 Aug 2026, assumed on PS5, now 30+ days old
        stale.id = "g@stale"
        var real = release(.official)
        real.id = "g@real"
        let old = Self.at("2026-05-01")
        for i in real.platforms.indices {
            real.platforms[i].liveAt = Field(value: old, verification: real.platforms[i].verification, sourceID: "s", checkedAt: old)
        }
        real.announcedAt = old
        m.gameReleases["g"] = [stale, real]
        #expect(m.latestOnPS5("g")?.id == "g@real")
        // The update list: the confirmed PS5 update leads; the stale row follows under "PC updates".
        let split = m.timelineSplit("g")
        #expect(split.ps5.map(\.id) == ["g@real"])
        #expect(split.pc.map(\.id) == ["g@stale"])
    }

    @Test("The update page keeps the PC date when it differs from the PS5 day")
    func pageKeepsADifferentDay() {
        var r = release(.assumed)
        let i = r.platforms.firstIndex { $0.platform == .ps5 } ?? 0
        let ps5Day = pcDay.addingTimeInterval(2 * 86_400)
        r.platforms[i].liveAt = Field(value: ps5Day, verification: .assumed, sourceID: "s", checkedAt: ps5Day)
        let later = Self.at("2026-12-18")
        let stale = r.staleLikely(now: later)
        #expect(stale == .outOnPC(pcDay))
        #expect(PS5StatusLines.page(r, inPlace: false, now: later).primary == "PC update 14 Aug 2026")
    }

    @Test("A pending row (the post names no platform) reads Announced with its date")
    func pendingReadsAnnounced() {
        let r = release(.pending, pc: false)
        let later = Self.at("2026-12-18")
        #expect(r.staleLikely(now: later) == .announced(pcDay))
        #expect(PS5StatusLines(r, now: later).primary == "Update announced 14 Aug 2026")
        let row = UpdateRowText(r, now: later)
        #expect(row.lead == "Update announced")
        #expect(row.status == "Not confirmed on PS5")
        #expect(row.spokenDate == "Update announced, 14 August 2026, not confirmed on PS5")
    }

    @Test("The game page row never leaves a bare date; the chip makes no PS5 claim")
    func rowAndChip() {
        let r = release(.assumed), later = Self.at("2026-12-18")
        let row = UpdateRowText(r, now: later)
        #expect(row.lead == "PC update")
        #expect(row.date == "14 Aug 2026")
        #expect(row.status == "Not confirmed on PS5")
        #expect(row.spokenDate == "PC update, 14 August 2026, not confirmed on PS5")
        let game = CatalogGame(id: "g", name: "G", platforms: [.ps5], coverage: .none)
        let chip = FrontCoverPlate.chips(DeckCard(game: game, release: r, unread: true, date: pcDay), now: later).first
        #expect(chip?.text == "PC update")
        #expect(chip?.live == false)
        let words = [PS5StatusLines(r, now: later).primary, chip?.text ?? ""]
        #expect(words.filter { $0.contains("PS5") }.isEmpty)
        #expect(!row.spokenDate.contains("on PS5.") && row.spokenDate.hasSuffix("not confirmed on PS5"), "the PS5 half says it is not confirmed")
    }

    @Test("Out on PC needs a PC release we saw: a pending post with a PC row, or a likely row with no PC row, reads Announced")
    func outOnPCNeedsPC() {
        let later = Self.at("2026-12-18")
        #expect(release(.pending).staleLikely(now: later) == .announced(pcDay))
        #expect(release(.assumed, pc: false).staleLikely(now: later) == .announced(pcDay))
    }

    @Test("A PS5 confirmation switches an old row to the normal PS5 words at once")
    func confirmationWins() {
        let later = Self.at("2026-12-18")
        let official = release(.official)
        #expect(official.staleLikely(now: later) == nil)
        #expect(PS5StatusLines(official, now: later).primary == "Out on PS5")
        #expect(UpdateRowText(official, now: later).status == "Out on PS5")
    }

    @Test("Old rows still count as released: the rule changes words only")
    func stillReleased() {
        let r = release(.assumed)
        #expect(r.ps5State == .onPS5)
        #expect(r.isPS5Listed)
        #expect(r.isLikelyOnPS5)
    }

    @Test("The comeback page captions an old likely update without PS5")
    func comebackCaption() {
        let r = release(.assumed), later = Self.at("2026-12-18")
        #expect(ComebackSummary.caption(r, now: later) == "Update 9, PC update 14 Aug 2026")
        #expect(ComebackSummary.caption(r, now: pcDay) == "Update 9, likely on PS5")
        #expect(ComebackSummary(releases: [r], since: Self.at("2026-08-01"), now: later).stageLine == "Update 9 is a PC update, not confirmed on PS5")
        #expect(ComebackSummary(releases: [release(.pending, pc: false)], since: Self.at("2026-08-01"), now: later).stageLine == "Update 9 was announced")
    }

    @Test("bug-206: a likely row keeps its words and adds the not-confirmed line from day 7, not before, and not once confirmed or flipped")
    func notConfirmedFromDaySeven() {
        let r = release(.assumed)
        let d6 = pcDay.addingTimeInterval(6 * 86_400), d7 = pcDay.addingTimeInterval(7 * 86_400), d8 = pcDay.addingTimeInterval(8 * 86_400)
        #expect(PS5StatusLines(r, now: d6).note == nil)
        for d in [d7, d8] {
            let s = PS5StatusLines(r, now: d)
            #expect(s.primary == "Likely on PS5")
            #expect(s.note == "Not confirmed by the publisher.")
            #expect(s.spoken.contains("Not confirmed by the publisher."))
        }
        // The 30-day rule is unchanged: the flip drops the note with the phrase.
        #expect(PS5StatusLines(r, now: pcDay.addingTimeInterval(30 * 86_400)).note == nil)
        // An official row never carries it.
        #expect(PS5StatusLines(release(.official), now: d8).note == nil)
        // Pending rows too.
        #expect(PS5StatusLines(release(.pending), now: d8).note == "Not confirmed by the publisher.")
    }

    @Test("bug-207: a stale-likely row is not unread; an assumed row under 30 days still is")
    func staleRowsAreNotUnread() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "stale207-\(UUID().uuidString).json"))
        func row(_ id: String, daysAgo: Double) -> Release {
            var r = release(.assumed)
            r.id = id
            let day = Date.now.addingTimeInterval(-daysAgo * 86_400)
            for i in r.platforms.indices { r.platforms[i].liveAt = Field(value: day, verification: r.platforms[i].verification, sourceID: "s", checkedAt: day) }
            r.announcedAt = day
            return r
        }
        let fresh = row("g@fresh", daysAgo: 29), stale = row("g@stale", daysAgo: 31)
        #expect(m.isUnread(fresh))
        #expect(!m.isUnread(stale))
    }
}
