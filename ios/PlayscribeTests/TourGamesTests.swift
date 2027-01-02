import Foundation
import Testing
@testable import Playscribe

/// bug-077: the first-run tour's game row offers only games whose newest PS5 update has notes, in Popular order.
@MainActor
struct TourGamesTests {
    private func release(_ id: String, daysAgo: Double, notes: Bool, ps5: Bool = true) -> Release {
        let at = Date(timeIntervalSince1970: 1_790_000_000 - daysAgo * 86_400)
        let live = Field(value: at, verification: .official, sourceID: "s", checkedAt: at)
        let platforms = [PlatformRelease(platform: ps5 ? .ps5 : .pc, status: .live, version: nil, liveAt: live, verification: .official)]
        return Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .inferred, announcedAt: at,
                       notes: notes ? [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixed a crash.")])] : [],
                       sourceIDs: [], platforms: platforms, headline: nil)
    }

    @Test("Only the newest PS5 update counts: older notes don't qualify a game whose newest update has none (GTA V)")
    func newestPS5UpdateDecides() {
        #expect(AppModel.newestPS5HasNotes([release("old", daysAgo: 30, notes: true), release("new", daysAgo: 1, notes: false)]) == false)
        #expect(AppModel.newestPS5HasNotes([release("new", daysAgo: 1, notes: true), release("old", daysAgo: 30, notes: false)]) == true)
        // A PC-only update is never the newest PS5 one.
        #expect(AppModel.newestPS5HasNotes([release("pc", daysAgo: 0, notes: false, ps5: false), release("ps5", daysAgo: 5, notes: true)]) == true)
        // No PS5 update at all (Roblox: nothing in the feed): not offered.
        #expect(AppModel.newestPS5HasNotes([]) == false)
        // A section with no items is not a notes body.
        var empty = release("hollow", daysAgo: 1, notes: false)
        empty.notes = [NoteSection(title: "Fixes", items: [])]
        #expect(AppModel.newestPS5HasNotes([empty]) == false)
    }

    @Test("Popular order is kept, games without notes are skipped, and the row stops at its limit")
    func popularOrderSkipAndLimit() {
        let popular = ["roblox", "gta5", "minecraft", "witcher-3", "marvel-rivals", "battlefield-6"].map {
            CatalogGame(id: $0, name: $0, platforms: [.ps5], coverage: .none)
        }
        let withNotes: Set = ["minecraft", "witcher-3", "marvel-rivals", "battlefield-6"]
        let row = AppModel.tourGames(popular, limit: 3) { withNotes.contains($0.id) }
        #expect(row.map(\.id) == ["minecraft", "witcher-3", "marvel-rivals"])
    }

    @Test("Fewer than 3 games with notes (first launch before the feed syncs): the row is plain Popular, never empty (Quinn, #677)")
    func fallsBackToPopularBelowThree() {
        let popular = ["roblox", "gta5", "minecraft", "witcher-3", "marvel-rivals"].map {
            CatalogGame(id: $0, name: $0, platforms: [.ps5], coverage: .none)
        }
        #expect(AppModel.tourGames(popular, limit: 4) { _ in false }.map(\.id) == ["roblox", "gta5", "minecraft", "witcher-3"])
        #expect(AppModel.tourGames(popular, limit: 4) { $0.id == "minecraft" || $0.id == "witcher-3" }.map(\.id)
                == ["roblox", "gta5", "minecraft", "witcher-3"])
        // Three that qualify is enough: the filter holds.
        let three: Set = ["gta5", "witcher-3", "marvel-rivals"]
        #expect(AppModel.tourGames(popular, limit: 4) { three.contains($0.id) }.map(\.id) == ["gta5", "witcher-3", "marvel-rivals"])
    }

    /// s-tour-b-02: "Add N games" opens the newest PS5 update only when it has notes; otherwise the Library shows.
    @Test func firstUpdateIsTheNewestPS5OneWithNotes() {
        #expect(AppModel.firstTourRelease([release("old", daysAgo: 30, notes: true), release("new", daysAgo: 1, notes: true)])?.id == "new")
        #expect(AppModel.firstTourRelease([release("new", daysAgo: 1, notes: false), release("old", daysAgo: 30, notes: true)]) == nil)
        #expect(AppModel.firstTourRelease([release("pc", daysAgo: 0, notes: true, ps5: false)]) == nil)
    }

    /// s-tour-b-03: "Not now" ends the in-context alerts card for the whole tour, and leaving the page clears it.
    @Test func notNowEndsTheAlertsCardAndBackClearsIt() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourAlerts-\(UUID().uuidString).json"))
        m.tourAlertsRelease = "r1"
        m.endTourAlerts()
        #expect(m.tourAlertsRelease == nil)
        m.tourAlertsRelease = "r1"; m.tourTipRelease = "r1"
        m.tourBackInLibrary()
        #expect(m.tourAlertsRelease == nil && m.tourTipRelease == nil)
    }

    /// s-tour-b-06: Skip tour from the picker, the tip or the alerts card ends the whole tour for good.
    @Test func skipTourEndsEveryPartOfTheTour() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourSkip-\(UUID().uuidString).json"))
        m.startTour()
        #expect(m.tourPicking)
        m.endTour()
        #expect(!m.tourPicking && !m.tourActive && m.data.tourDone == true)
        m.tourTipRelease = "r1"; m.tourAlertsRelease = "r1"; m.tourOpening = true
        m.endTour()
        #expect(m.tourTipRelease == nil && m.tourAlertsRelease == nil && !m.tourOpening)
        #expect(!m.offersTourAtLaunch, "a player who skipped never sees it again")
    }

    /// s-tour-b-04: Book and Tabletop each get their tip once per install, in the tour or out of it; leaving the pose takes it away.
    @Test func poseTipsShowOnceAndFollowThePose() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourPose-\(UUID().uuidString).json"))
        m.poseChanged(to: .book)
        #expect(m.poseTip == .book)
        m.poseChanged(to: .closed)
        #expect(m.poseTip == nil, "folding away takes the tip with it")
        m.poseChanged(to: .book)
        #expect(m.poseTip == nil, "once per install")
        m.poseChanged(to: .tabletop)
        #expect(m.poseTip == .tabletop)
        #expect(m.data.poseTipsSeen == ["book", "tabletop"])
    }

    /// s-tour-b-04 (Iris, 24 Dec): the Book and Tabletop tips are cards in the Library's page, and the alerts offer waits while one shows.
    @Test func theAlertsOfferWaitsForAnInFlowPoseTip() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourPoseOffer-\(UUID().uuidString).json"))
        #expect(!m.poseTipInFlow)
        m.poseTip = .bookPrompt
        #expect(!m.poseTipInFlow, "the Closed prompt floats over the page, it is not in the flow")
        m.poseTip = .book
        #expect(m.poseTipInFlow && !m.showsEarlyAlertsOffer)
        m.poseTip = .tabletop
        #expect(m.poseTipInFlow && !m.showsEarlyAlertsOffer)
        m.endPoseTip()
        #expect(m.poseTip == nil && !m.poseTipInFlow)
    }

    @Test func theBookPromptComesOnlyInClosedDuringTheTourAndOnce() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourPrompt-\(UUID().uuidString).json"))
        m.offerBookPrompt(pose: .closed)
        #expect(m.poseTip == nil, "not while the tour's first update is not on screen")
        m.tourResumeUpdates = true
        m.offerBookPrompt(pose: .book)
        #expect(m.poseTip == nil, "Closed only")
        m.offerBookPrompt(pose: .closed)
        #expect(m.poseTip == .bookPrompt)
        m.endPoseTip()
        m.offerBookPrompt(pose: .closed)
        #expect(m.poseTip == nil, "it never returns by itself")
        m.tourResumeUpdates = true
        #expect(PoseTip.book.announcement(onUpdate: true) == "You’re in Book. The game stays on this page and its update opens on the other page.")
        #expect(PoseTip.tabletop.announcement(onUpdate: false) == "You’re in Tabletop. The game art stays on top and what you read is below.")
    }

    /// s-tour-b-05: the notice's words are Ezra's finals, and "Not now" leaves the camera switch off and unaccepted.
    @Test func theOuterCoverNoticeKeepsItsWordsAndNotNowLeavesItOff() {
        #expect(OuterCoverNoticeCopy.heading == "Before you turn on the outer cover")
        #expect(OuterCoverNoticeCopy.lines == [
            "People near you can see the game you’re reading about.",
            "It needs the camera to keep the cover on. Nothing is recorded or uploaded.",
            "Keeping the camera on uses battery and can warm the device.",
        ])
        #expect(OuterCoverNoticeCopy.deniedLines == ["The outer cover needs the camera, which is off for Playscribe.", "You can allow it in Settings. Nothing is recorded or uploaded."])
        #expect(OuterCoverNoticeCopy.turnOn == "Turn on the outer cover" && OuterCoverNoticeCopy.notNow == "Not now")
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourOuter-\(UUID().uuidString).json"))
        UserDefaults.standard.set(false, forKey: ReadingCamera.key)
        m.outerNotice = .tour
        m.dismissOuterNotice()
        #expect(m.outerNotice == nil && !m.outerNoticeAccepted && !UserDefaults.standard.bool(forKey: ReadingCamera.key))
    }
}
