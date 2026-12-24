import Foundation
import Testing
@testable import Playscribe

/// 0.5.6 Card B (docs/ux-acceptance.md PS5 states, V-3): the PS5 status block comes from the PS5 row's state only; a live update
/// shows "Out on PS5" and, only when the PS5 row has its own number, "This update is <n> on PS5". Never a PC number, never a
/// claim about what is installed. The cover chip reads "Out on PS5" with the PS5 number as a separate chip, no dot.
struct PS5StatusCardBTests {
    private let day = Date(timeIntervalSince1970: 1_789_516_800)

    private func release(name: String = "Patch 1.7.3", ps5: PlatformStatus?, verification: Verification = .official,
                         ps5Version: String? = nil, pcVersion: String? = nil) -> Release {
        var platforms: [PlatformRelease] = []
        let at = day
        func text(_ v: String?) -> Field<String>? { v.map { Field(value: $0, verification: .official, sourceID: "s", checkedAt: at) } }
        let live = Field(value: day, verification: .official, sourceID: "s", checkedAt: day)
        if let pcVersion {
            platforms.append(PlatformRelease(platform: .pc, status: .live, version: text(pcVersion), liveAt: live, verification: .official))
        }
        if let ps5 {
            platforms.append(PlatformRelease(platform: .ps5, status: ps5, version: text(ps5Version),
                                             liveAt: ps5 == .live ? live : nil, verification: verification))
        }
        return Release(id: "g@\(name)", gameID: "g", displayName: name, kind: .patch, kindBasis: .inferred, announcedAt: day,
                       notes: [], sourceIDs: [], platforms: platforms, headline: nil)
    }

    @Test("Live with a PS5 number: two lines, read together")
    func liveWithVersion() {
        let s = PS5StatusLines(release(ps5: .live, ps5Version: "01.004.000"))
        #expect(s.primary == "Out on PS5")
        #expect(s.version == "This update is 01.\u{2060}004.\u{2060}000 on PS5") // a version never breaks at its dots
        #expect(s.version?.replacingOccurrences(of: "\u{2060}", with: "") == "This update is 01.004.000 on PS5")
        #expect(s.spoken == "Out on PS5. This update is 01.004.000 on PS5")
    }

    @Test("A build read from the PS5 build list says reported, on screen and to VoiceOver (Iris on #617)")
    func reportedBuild() {
        var r = release(ps5: .live, ps5Version: "01.006.000")
        if let i = r.platforms.firstIndex(where: { $0.platform == .ps5 }) {
            r.platforms[i].version = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: day)
        }
        let s = PS5StatusLines(r)
        // bug-127 (Iris, 9 Dec): the chip's words under "Out on PS5", no repeated "on PS5".
        #expect(s.version?.replacingOccurrences(of: "\u{2060}", with: "") == "Reported as 01.006.000")
        // Ezra, 2 Dec (#744): the reported number carries "Version number not confirmed by the publisher." on screen and to VoiceOver.
        #expect(s.note == "Version number not confirmed by the publisher.")
        #expect(s.spoken == "Out on PS5. Reported as 01.006.000. Version number not confirmed by the publisher.")
    }

    @Test("bug-127: the in-place update on the game page drops a reported number and its note, and keeps an official one (Iris, 9 Dec)")
    func inPlaceDropsReportedOnly() {
        var r = release(ps5: .live, ps5Version: "01.006.000")
        if let i = r.platforms.firstIndex(where: { $0.platform == .ps5 }) {
            r.platforms[i].version = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: day)
        }
        let placed = PS5StatusLines.inPlace(r)
        #expect(placed.primary == "Out on PS5")
        #expect(placed.version == nil)
        #expect(placed.note == nil)
        #expect(placed.spoken == "Out on PS5")
        // The update page keeps both.
        #expect(PS5StatusLines(r).note == "Version number not confirmed by the publisher.")
        let official = release(ps5: .live, ps5Version: "01.004.000")
        #expect(PS5StatusLines.inPlace(official) == PS5StatusLines(official))
        #expect(PS5StatusLines.inPlace(official).version?.replacingOccurrences(of: "\u{2060}", with: "") == "This update is 01.004.000 on PS5")
    }

    @Test("bug-127: the game page's in-place update uses the in-place lines")
    func inPlaceWired() throws {
        let src = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/GameBookParts.swift"), encoding: .utf8)
        // bug-167: the page goes through PS5StatusLines.page, which starts from the in-place lines when in place.
        #expect(src.contains("let status = PS5StatusLines.page(r, inPlace: inPlace)"))
        var r = release(ps5: .live)
        if let i = r.platforms.firstIndex(where: { $0.platform == .ps5 }) {
            r.platforms[i].version = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: day)
        }
        #expect(PS5StatusLines.page(r, inPlace: true, now: day) == PS5StatusLines.inPlace(r, now: day))
        #expect(PS5StatusLines.page(r, inPlace: false, now: day) == PS5StatusLines(r, now: day))
    }

    @Test("Live without a PS5 number: one line, a PC number is never shown")
    func liveWithoutVersion() {
        let s = PS5StatusLines(release(ps5: .live, pcVersion: "1.7.3"))
        #expect(s.primary == "Out on PS5")
        #expect(s.version == nil)
        #expect(s.spoken == "Out on PS5")
    }

    @Test("A blank PS5 number counts as none")
    func blankVersion() {
        #expect(PS5StatusLines(release(ps5: .live, ps5Version: "  ")).version == nil)
    }

    @Test("Announced, not planned and not on PS5 yet keep their words and carry no version")
    func otherStates() {
        #expect(PS5StatusLines(release(ps5: .announced, ps5Version: "01.002.000")).primary == "Announced for PS5")
        #expect(PS5StatusLines(release(ps5: .announced, ps5Version: "01.002.000")).version == nil)
        #expect(PS5StatusLines(release(ps5: .notPlanned)).primary == "Not planned for PS5")
        #expect(PS5StatusLines(release(ps5: nil)).primary == "Not on PS5 yet")
        #expect(PS5StatusLines(release(ps5: nil, pcVersion: "2.0")).version == nil)
    }

    @Test("No wording names a PS5 screen or says what is installed")
    func noInstalledClaims() {
        for r in [release(ps5: .live, ps5Version: "01.004.000"), release(ps5: .announced), release(ps5: nil)] {
            let all = PS5StatusLines(r).spoken.lowercased()
            #expect(!all.contains("installed") && !all.contains("your ps5") && !all.contains("settings") && !all.contains("·")) // dot-ok: asserts the dot is absent
        }
    }

    @Test("Cover chip: Out on PS5, the PS5 number as its own chip, no dot")
    func coverChips() {
        let game = CatalogGame(id: "g", name: "G", platforms: [.ps5], coverage: .none)
        let with = FrontCoverPlate.chips(DeckCard(game: game, release: release(name: "Update 1.1", ps5: .live, ps5Version: "01.004.000"),
                                                  unread: true, date: day))
        #expect(with.first?.text == "Out on PS5")
        #expect(with.contains { $0.text == "01.004.000" })
        let without = FrontCoverPlate.chips(DeckCard(game: game, release: release(name: "Update 1.1", ps5: .live, pcVersion: "1.1"),
                                                     unread: true, date: day))
        #expect(without.first?.text == "Out on PS5")
        #expect(!without.contains { $0.text.contains("1.1") })
        #expect((with + without).allSatisfy { !$0.text.contains("·") }) // dot-ok: asserts the dot is absent
    }

    @Test("A build-list number reads \"Reported as\" on the cover chip and the one-line status; an official one stays bare (Iris on #619)")
    func reportedBuildChip() {
        let game = CatalogGame(id: "g", name: "G", platforms: [.ps5], coverage: .none)
        var r = release(name: "Update 1.6", ps5: .live, ps5Version: "01.006.000")
        #expect(PS5StatusLines.buildChip(r) == "01.006.000")
        if let i = r.platforms.firstIndex(where: { $0.platform == .ps5 }) {
            r.platforms[i].version = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: day)
        }
        #expect(PS5StatusLines.buildChip(r) == "Reported as 01.006.000")
        let chips = FrontCoverPlate.chips(DeckCard(game: game, release: r, unread: true, date: day)).map(\.text)
        #expect(chips.first == "Out on PS5") // the release status is official, so it stays
        #expect(chips.contains("Reported as 01.006.000"))
        #expect(!chips.contains("01.006.000"))
        #expect(PS5StatusLines.buildChip(release(ps5: .live, pcVersion: "1.6")) == nil) // never a PC number
    }

    @Test("A game with no details gets one line, never blank")
    func noDetails() {
        #expect(GameBasicsView.noDetailsLine == "More about this game isn’t available yet.")
        #expect(GameBasicsView.hasNoDetails(info: nil, summary: nil, trailers: 0))
        #expect(!GameBasicsView.hasNoDetails(info: nil, summary: "About text", trailers: 0))
        #expect(!GameBasicsView.hasNoDetails(info: nil, summary: nil, trailers: 1))
    }
    /// bug-152 (Jun, Takashi, beta 4): "Out on PS5" read the same for official, assumed and pending rows, and Details said only
    /// "Status Released". A row the publisher hasn't confirmed (assumed or pending) reads "Likely on PS5" on the page, the list row
    /// and the cover chip; Details says how we know (words by Iris, 15 Dec).
    @Test("bug-152: assumed and pending read Likely on PS5 everywhere; Details explains each")
    func statusByHowWeKnow() {
        // Pinned to the fixture day: these rows are fresh. bug-167 (StaleLikelyTests) covers 30 days on.
        let game = CatalogGame(id: "g", name: "G", platforms: [.ps5], coverage: .none)
        let official = release(ps5: .live), pending = release(ps5: .live, verification: .pending)
        let assumed = release(ps5: .live, verification: .assumed), reported = release(ps5: .live, verification: .reported, pcVersion: "1.1")
        #expect(PS5StatusLines(official, now: day).primary == "Out on PS5")
        #expect(PS5StatusLines(reported, now: day).primary == "Out on PS5")
        #expect(PS5StatusLines(pending, now: day).primary == "Likely on PS5")
        #expect(PS5StatusLines(assumed, now: day).primary == "Likely on PS5")
        #expect(PS5StatusLines.inPlace(assumed, now: day).primary == "Likely on PS5")
        #expect(UpdateRowText(assumed, now: day).status == "Likely on PS5")
        #expect(UpdateRowText(pending, now: day).status == "Likely on PS5")
        #expect(UpdateRowText(official, now: day).status == "Out on PS5")
        #expect(FrontCoverPlate.chips(DeckCard(game: game, release: assumed, unread: true, date: day), now: day).first?.text == "Likely on PS5")
        #expect(FrontCoverPlate.chips(DeckCard(game: game, release: official, unread: true, date: day), now: day).first?.text == "Out on PS5")
        // A PS5 row still marked unknown, counted live only because PC has it, is likely too.
        let viaPC = release(ps5: .unknown, verification: .assumed, pcVersion: "1.1")
        #expect(viaPC.ps5State == .onPS5)
        #expect(PS5StatusLines(viaPC, now: day).primary == "Likely on PS5")
        // Details: a different sentence for each, none of them the old bare "Released".
        #expect(PS5StatusLines.detailsStatus(official, now: day) == "Out on PS5. The publisher confirms it.")
        #expect(PS5StatusLines.detailsStatus(pending, now: day) == "Likely on PS5. The publisher’s post doesn’t name PS5 yet.")
        #expect(PS5StatusLines.detailsStatus(assumed, now: day) == "Likely on PS5. The publisher posted this update for PC and hasn’t mentioned PS5.")
        #expect(PS5StatusLines.detailsStatus(reported, now: day) == "Out on PS5")
        // Not live on PS5: no Details sentence from here (the old state words stay).
        #expect(PS5StatusLines.detailsStatus(release(ps5: .announced), now: day) == nil)
        // V-3: no source names in any of it.
        let words = [official, pending, assumed, reported].compactMap { PS5StatusLines.detailsStatus($0, now: day) }
        #expect(words.count == 4 && words.allSatisfy { !$0.contains("Steam") && !$0.contains("http") })
    }
}

/// Iris's final hero heights for the update page (#529), std then AX5. Tabletop has no band (the art is the stage).
struct HeroBandHeightTests {
    @Test func heightsPerPose() {
        #expect(PageArtBand.height(pose: .closed, landscape: false, ax: false) == 130)
        #expect(PageArtBand.height(pose: .closed, landscape: false, ax: true) == 84)
        #expect(PageArtBand.height(pose: .closed, landscape: true, ax: false) == 88)
        #expect(PageArtBand.height(pose: .closed, landscape: true, ax: true) == 52)
        #expect(PageArtBand.height(pose: .flat, landscape: false, ax: false) == 170)
        #expect(PageArtBand.height(pose: .flat, landscape: true, ax: true) == 110)
        #expect(PageArtBand.height(pose: .book, landscape: true, ax: false) == 170)
        #expect(PageArtBand.height(pose: .book, landscape: true, ax: true) == 110)
    }
}
