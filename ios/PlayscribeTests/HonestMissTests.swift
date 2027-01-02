import Testing
import Foundation
@testable import Playscribe

/// Honest-miss states 1 and 2 (design/honest-miss/spec.md): plain facts, never a PC patch dressed as PS5, never a blank page.
struct HonestMissTests {
    private let day: TimeInterval = 86_400
    private func release(_ id: String, _ name: String, _ p: Platform, daysAgo: Double, notes: Bool) -> Release {
        let at = Date.now.addingTimeInterval(-daysAgo * day)
        let row = PlatformRelease(platform: p, status: .live,
                                  liveAt: Field(value: at, verification: .official, sourceID: "test", checkedAt: at), verification: .official)
        return Release(id: id, gameID: "g", displayName: name, kind: .patch, kindBasis: .studio, announcedAt: at,
                       notes: notes ? [NoteSection(title: "What’s changed", items: [NoteItem(text: "Fixed a crash.")])] : [],
                       sourceIDs: [], platforms: [row])
    }

    @Test func aPS5PatchWithNoNotesSaysSo() {
        #expect(HonestMiss.hasNoNotes(release("a", "Update 1.2", .ps5, daysAgo: 1, notes: false)))
        #expect(!HonestMiss.hasNoNotes(release("a", "Update 1.2", .ps5, daysAgo: 1, notes: true)))
    }

    @Test func aPCPatchIsNeverReportedAsAPS5NoNotes() {
        #expect(!HonestMiss.hasNoNotes(release("p", "Patch 9", .pc, daysAgo: 1, notes: false)))
    }

    @Test func theRowSaysNoNotesAndVoiceOverReadsIt() {
        let r = release("a", "Update 1.2", .ps5, daysAgo: 1, notes: false)
        let t = UpdateRowText(r)
        #expect(t.noNotes)
        #expect(UpdateRowLabel.spoken(t, unread: false, release: r).contains("No notes"))
    }

    @Test func pcOnlyLatestNamesBothPatches() throws {
        let pc = release("p", "Patch 9", .pc, daysAgo: 1, notes: true)
        let ps5 = release("a", "Update 1.2", .ps5, daysAgo: 5, notes: true)
        let line = try #require(HonestMiss.pcOnlyLine([pc, ps5]))
        #expect(line.hasPrefix("The latest update (\(pc.latestDate.shortDay)) is PC only. Latest on PS5: Update 1.2, "))
        #expect(!line.contains("Patch 9"))   // a PC patch's name never reads as a PS5 one
    }

    @Test func onlyPCPatchesSaysNoneOnPS5() {
        #expect(HonestMiss.pcOnlyLine([release("p", "Patch 9", .pc, daysAgo: 1, notes: true)])
                == "Updates so far are PC only. None found on PS5 yet.")
    }

    @Test func nothingWhenTheNewestPatchIsOnPS5() {
        let ps5 = release("a", "Update 1.2", .ps5, daysAgo: 1, notes: true)
        let pc = release("p", "Patch 9", .pc, daysAgo: 3, notes: true)
        #expect(HonestMiss.pcOnlyLine([ps5, pc]) == nil)
        #expect(HonestMiss.pcOnlyLine([]) == nil)
    }

    /// s-notes-alert-app-copy: inside the 72 hour window of a live PS5 update the page says what the app does; after it, today's line.
    @Test func theNotesOnTheWayLineIsOnlyForTheFirst72Hours() {
        let fresh = release("a", "Update 1.2", .ps5, daysAgo: 1, notes: false)
        let aged = release("a", "Update 1.2", .ps5, daysAgo: 4, notes: false)
        let withNotes = release("a", "Update 1.2", .ps5, daysAgo: 1, notes: true)
        #expect(HonestMiss.pageLine(fresh) == "No patch notes found yet. Playscribe looks for them every time it checks for updates.")
        #expect(HonestMiss.pageLine(aged) == HonestMiss.pageNoNotes)
        #expect(!HonestMiss.notesOnTheWay(withNotes))
        #expect(!HonestMiss.notesOnTheWay(release("p", "Patch 9", .pc, daysAgo: 1, notes: false)))
        let edge = fresh.ps5Date
        #expect(HonestMiss.notesOnTheWay(fresh, now: edge.addingTimeInterval(72 * 3600 - 60)))
        #expect(!HonestMiss.notesOnTheWay(fresh, now: edge.addingTimeInterval(72 * 3600 + 60)))
    }

    /// bug-344: Elden Ring 1.17.2 links the publisher's notes, which we don't hold. Fortnite's link goes to a status page with no notes.
    @Test func notesWeKnowOfButDontHoldAreNeverNotFound() {
        func linked(_ id: String, daysAgo: Double, source: String = "ps5-confirmed", notes: Bool = false) -> Release {
            var r = release(id, "Patch 1.17.2", .ps5, daysAgo: daysAgo, notes: notes)
            r.sourceIDs = [source]
            r.links = Release.Links(steamNotes: nil, ps5Page: URL(string: "https://www.example.com/news/patch-1-17-2"))
            return r
        }
        #expect(HonestMiss.pageLine(linked("a", daysAgo: 70)) == "Playscribe doesn’t have the patch notes for this update.")
        #expect(HonestMiss.pageLine(linked("a", daysAgo: 1)) == HonestMiss.pageNotHeld, "nor does it say we are looking for them")
        #expect(HonestMiss.pageLine(linked("f", daysAgo: 70, source: "fortnite-epic-status")) == HonestMiss.pageNoNotes)
        #expect(!HonestMiss.notHeld(linked("n", daysAgo: 70, notes: true)), "the line goes when the notes arrive")
        let plain = (1...3).map { release("p\($0)", "Update \($0)", .ps5, daysAgo: Double($0), notes: false) }
        #expect(HonestMiss.noNotesRunLine(plain) != nil && HonestMiss.noNotesRunLine(plain + [linked("a", daysAgo: 9)]) == nil)

        func reason(_ rs: [Release]) -> String? { ComebackSummary(releases: rs, since: .now.addingTimeInterval(-90 * day)).reasonLine("Base.", lead: .fixes) }
        #expect(reason([linked("a", daysAgo: 70)]) == "Base. Playscribe doesn’t have the patch notes for this update.")
        #expect(reason([linked("a", daysAgo: 70), linked("b", daysAgo: 80)]) == "Base. Playscribe doesn’t have the patch notes for these updates.")
        #expect(reason([linked("a", daysAgo: 70), plain[0]]) == "Base.", "no one sentence is true of both")
        #expect(reason([plain[0]]) == "Base. No patch notes found for this update yet.")
    }

    @Test func copyHasNoPromisesAndCurlyApostrophes() {
        for t in [HonestMiss.pageNoNotes, HonestMiss.pageNotHeld, HonestMiss.pagesNotHeld, HonestMiss.notHeldLink, HonestMiss.pageNotesOnTheWay, HonestMiss.pcOnlyBand, HonestMiss.rowNoNotes] {
            for w in ["soon", "will", "we’ll", "'"] { #expect(!t.lowercased().contains(w)) }
        }
        #expect(HonestMiss.pcOnlyBand == "PC only. This update isn’t on PS5.")
    }

    /// bug-143 (Jun, beta 4): Fortnite had six newest updates in a row with no notes, each row saying "No notes". A run of three or
    /// more is said once above the list; its rows stay (state 1: never hidden) and drop their own "No notes" on screen, while
    /// VoiceOver keeps it on each row (Iris).
    @Test func aRunOfThreeOrMoreNoNotesUpdatesIsOneLine() {
        let six = (0..<6).map { release("f\($0)", "Update 4\($0).00", .ps5, daysAgo: Double($0 * 7 + 1), notes: false) }
        let older = release("old", "Update 39.00", .ps5, daysAgo: 60, notes: true)
        #expect(HonestMiss.noNotesRun(six + [older]).count == 6)
        #expect(HonestMiss.noNotesRunLine(six + [older]) == "No patch notes found yet for the last 6 PS5 updates.")
        // The run starts at the newest: an update with notes on top means no run.
        #expect(HonestMiss.noNotesRunLine([older] + six) == nil)
        // Two in a row is not a run: each row keeps its own "No notes".
        #expect(HonestMiss.noNotesRunLine(Array(six.prefix(2)) + [older]) == nil)
        #expect(HonestMiss.noNotesRunLine(Array(six.prefix(3))) == "No patch notes found yet for the last 3 PS5 updates.")
        // VoiceOver still says "No notes" on a row inside the run (Iris): the spoken label does not depend on the run.
        #expect(UpdateRowLabel.spoken(UpdateRowText(six[1]), unread: false, release: six[1]).contains("No notes"))
        // PC-only patches never count towards a PS5 run.
        let pc = (0..<3).map { release("p\($0)", "Patch \($0)", .pc, daysAgo: Double($0 + 1), notes: false) }
        #expect(HonestMiss.noNotesRunLine(pc) == nil)
    }
}

/// The QA routes the honest-miss stills use must really put their patch on the game (Quinn, #718: nothing showed in CI).
@MainActor
struct HonestMissRouteTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hm-route-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test func noNotesUpdateLeadsTheGameWithNoNotes() throws {
        let m = model()
        m.handle(url: URL(string: "playscribe://no-notes-update/dawnwalker/page")!)
        let all = m.releases("dawnwalker")
        let mine = try #require(all.first { $0.id == "qa-no-notes-update-dawnwalker" }, "the route's release is on the game")
        #expect(HonestMiss.hasNoNotes(mine))
        #expect(HonestMiss.lead(all) == .noNotes)
    }

    @Test func pcOnlyLeadsTheGameAsPCOnly() throws {
        let m = model()
        m.handle(url: URL(string: "playscribe://pc-only/dawnwalker/page")!)
        let all = m.releases("dawnwalker")
        let mine = try #require(all.first { $0.id == "qa-pc-only-dawnwalker" }, "the route's release is on the game")
        #expect(!mine.isPS5Listed)
        #expect(HonestMiss.lead(all) == .pcOnlyLatest)
        #expect(m.pcOnlyReleases("dawnwalker").contains { $0.id == mine.id })
    }
}

/// Spec: "An update page is never left blank" (bug-085): a missing release shows a spinner after 0.5 s and E-3 after 10 s.
@MainActor
struct HonestMissMissingUpdateTests {
    @Test func phasesFollowTheSpec() {
        #expect(HonestMiss.missingPhase(elapsed: 0) == .quiet)
        #expect(HonestMiss.missingPhase(elapsed: 0.49) == .quiet)
        #expect(HonestMiss.missingPhase(elapsed: 0.5) == .loading)
        #expect(HonestMiss.missingPhase(elapsed: 9.9) == .loading)
        #expect(HonestMiss.missingPhase(elapsed: 10) == .failed)
    }

    @Test func aReleaseThatIsNotThereIsNilSoThePageNeedsTheE3State() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hm-missing-\(UUID().uuidString).json"))
        #expect(m.release("dawnwalker", "no-such-release") == nil)
        #expect(HonestMiss.cantLoad == "Can’t load updates")
        #expect(HonestMiss.loadingLabel == "Loading update")
    }

    /// Iris on #718: Book and Tabletop (and Open) read the selected release; a stored or picked id that isn't there is E-3, never the newest.
    @Test func aMissingIdNeverFallsBackToAnotherRelease() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hm-fallback-\(UUID().uuidString).json"))
        #expect(m.selectedRelease("dawnwalker") != nil)          // nothing asked for: the newest, as before
        #expect(!m.isMissingSelection("dawnwalker"))
        m.nav.gameID = "dawnwalker"
        m.nav.detailReleaseID = "qa-missing-update"             // the stored id after a relaunch
        #expect(m.isMissingSelection("dawnwalker"))
        #expect(m.selectedRelease("dawnwalker") == nil)         // Book, Open: the Page shows E-3
        #expect(m.readerRelease("dawnwalker") == nil)           // Tabletop: the stage shows nothing, the lower half shows E-3
        m.nav.detailReleaseID = nil
        m.nav.selected = ["dawnwalker": "qa-missing-update"]    // a list pick whose release the feed dropped
        #expect(m.selectedRelease("dawnwalker") == nil)
        #expect(m.readerRelease("dawnwalker") == nil)
        m.nav.selected = nil
        #expect(m.selectedRelease("dawnwalker") != nil)
    }

    @Test func theBandSaysJustPCOnlyWhenTheStatusAlreadySaysNotPlanned() {
        func pc(_ ps5: PlatformStatus) -> Release {
            let at = Date.now
            let f = Field(value: at, verification: Verification.official, sourceID: "t", checkedAt: at)
            return Release(id: "p", gameID: "g", displayName: "Patch 1", kind: .patch, kindBasis: .studio, announcedAt: at, notes: [], sourceIDs: [],
                           platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: f, verification: .official),
                                       PlatformRelease(platform: .ps5, status: ps5, verification: .official)])
        }
        #expect(HonestMiss.pcOnlyBand(for: pc(.notPlanned)) == "PC only.")
        #expect(HonestMiss.pcOnlyBand(for: pc(.unknown)) == "PC only. This update isn’t on PS5.")
    }
}

/// bug-089: every way into a release by id. The first four never push a page for a release that isn't there (they open the game
/// and say so); the last, a restored or QA-set `detailReleaseID`, is the one the E-3 page covers.
@MainActor
struct ReleaseByIdRoutesTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "byid-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test func aNotificationForAMissingReleasePushesTheE3PageNotABlankOne() {
        let m = model()
        m.open(.release(gameID: "dawnwalker", releaseID: "no-such-release"))
        #expect(m.nav.detailReleaseID == "no-such-release")      // Closed (the default pose): the pushed page says E-3
        #expect(m.nav.gameID == "dawnwalker")
        #expect(m.isMissingSelection("dawnwalker"))            // bug-089: E-3, not the newest update in its place
        #expect(m.selectedRelease("dawnwalker") == nil)
    }

    @Test func aDeepLinkForAMissingReleasePushesTheE3PageNotABlankOne() {
        let m = model()
        m.handle(url: URL(string: "playscribe://release/dawnwalker/no-such-release")!)
        #expect(m.nav.detailReleaseID == "no-such-release")      // pushed poses: E-3 page, never the game list
    }

    @Test func aShareLinkForAMissingReleasePushesTheE3PageNotABlankOne() {
        let m = model()
        m.handle(url: URL(string: "https://\(ShareText.host)/r/dawnwalker/no-such-release")!)
        #expect(m.nav.detailReleaseID == "no-such-release")      // pushed poses: E-3 page, never the game list
    }

    @Test func openingAMissingReleaseDirectlyPushesTheE3PageNotABlankOne() {
        let m = model()
        m.openRelease(gameID: "dawnwalker", releaseID: "no-such-release")
        #expect(m.nav.detailReleaseID == "no-such-release")      // pushed poses: E-3 page, never the game list
    }

    @Test func theQARouteLeavesTheE3PageOpen() {
        let m = model()
        m.handle(url: URL(string: "playscribe://missing-update/dawnwalker")!)
        #expect(m.nav.detailReleaseID == "qa-missing-update")
        #expect(m.release("dawnwalker", "qa-missing-update") == nil)
    }

    /// bug-089 (AC 2, 3): every route that opens a release by id lands on a page or on E-3, never on another release. The routes:
    /// a notification (`open(.release)`), a playscribe:// link, a shared https link and a direct `openRelease`.
    @Test func everyRouteByIdLandsOnE3NotOnTheNewestUpdate() {
        let routes: [(String, (AppModel) -> Void)] = [
            ("notification", { $0.open(.release(gameID: "dawnwalker", releaseID: "no-such-release")) }),
            ("deep link", { $0.handle(url: URL(string: "playscribe://release/dawnwalker/no-such-release")!) }),
            ("share link", { $0.handle(url: URL(string: "https://\(ShareText.host)/r/dawnwalker/no-such-release")!) }),
            ("direct", { $0.openRelease(gameID: "dawnwalker", releaseID: "no-such-release") }),
        ]
        for (name, route) in routes {
            let m = model()
            route(m)
            #expect(m.isMissingSelection("dawnwalker"), "\(name)")
            #expect(m.selectedRelease("dawnwalker") == nil, "\(name)")
            #expect(m.readerRelease("dawnwalker") == nil, "\(name)")
        }
    }

    @Test func aReleaseThatIsThereStillOpensItself() {
        let m = model()
        let r = m.ps5Releases("dawnwalker").first!
        m.openRelease(gameID: "dawnwalker", releaseID: r.id)
        #expect(!m.isMissingSelection("dawnwalker"))
        #expect(m.selectedRelease("dawnwalker")?.id == r.id)
    }

    /// Book, Tabletop and Open landscape show the update in place: no push, the selection is the missing id (bug-089, Quinn #739).
    @Test func sideBySideKeepsTheMissingIdAsTheSelectionAndPushesNothing() {
        let m = model()
        m.livePose = .book
        m.openRelease(gameID: "dawnwalker", releaseID: "no-such-release")
        #expect(m.nav.detailReleaseID == nil)
        #expect(m.isMissingSelection("dawnwalker"))
        #expect(m.selectedRelease("dawnwalker") == nil)
    }

    /// polish-spinner-no-loading-text: the loading state is the spinner alone; "Loading update" is only the VoiceOver label.
    @Test func theLoadingStateIsASpinnerWithAVoiceOverLabelAndNoVisibleWords() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/MissingUpdateView.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        #expect(src.contains(".accessibilityLabel(HonestMiss.loadingLabel)"))
        #expect(src.contains("ProgressView()"))
        #expect(!src.contains("Text(HonestMiss.loadingLabel)"))
        #expect(HonestMiss.loadingLabel == "Loading update")
    }
}
