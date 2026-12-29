import Testing
import Foundation
@testable import Playscribe

/// bug-240: the first-update tip never says more than the status block under it.
struct TourFirstUpdateWordsTests {
    @Test func liveOfficialSaysPS5() {
        #expect(TourFirstUpdateCopy.title(onPS5: true) == "This is the newest PS5 update.")
        #expect(TourFirstUpdateCopy.tabletopLine(onPS5: true).contains("PS5"))
        #expect(TourFirstUpdateCopy.announcement(onPS5: true).contains("PS5"))
    }

    @Test func likelyOrReportedNeverSaysPS5() {
        #expect(TourFirstUpdateCopy.title(onPS5: false) == "This is the newest update.")
        #expect(!TourFirstUpdateCopy.tabletopLine(onPS5: false).contains("PS5"))
        #expect(!TourFirstUpdateCopy.announcement(onPS5: false).contains("PS5"))
    }

    private func release(_ status: PlatformStatus, _ v: Verification, daysOld: Double = 1) -> Release {
        let at = Date.now.addingTimeInterval(-daysOld * 86_400)
        let row = PlatformRelease(platform: .ps5, status: status, version: nil,
                                  liveAt: Field(value: at, verification: v, sourceID: "test", checkedAt: .now), verification: v)
        return Release(id: "r", gameID: "g", displayName: "Hotfix 1.2.1", kind: .hotfix, kindBasis: .studio, announcedAt: at,
                       notes: [], sourceIDs: [], platforms: [row])
    }

    /// Leah's first open (candidate e738f383): Dawnwalker Hotfix 1.2.1 read "Likely on PS5" on the cover and "newest PS5 update" in the tip.
    @Test func theTipSaysPS5OnlyWhereTheStatusSaysOut() {
        let official = release(.live, .official)
        #expect(PS5StatusLines.liveWords(official) == "Out on PS5")
        #expect(TourFirstUpdateCopy.sayPS5(official))
        let assumed = release(.live, .assumed)
        #expect(PS5StatusLines.liveWords(assumed) == "Likely on PS5")
        #expect(!TourFirstUpdateCopy.sayPS5(assumed))
        let pending = release(.live, .pending)
        #expect(!TourFirstUpdateCopy.sayPS5(pending))
        #expect(!TourFirstUpdateCopy.sayPS5(nil))
    }
}
