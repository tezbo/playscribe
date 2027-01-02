import Testing
import Foundation
@testable import Playscribe

/// bug-240: the first-update tip never says more than the status block under it.
struct TourFirstUpdateWordsTests {
    @Test func liveOfficialSaysPS5() {
        #expect(TourFirstUpdateCopy.title(onPS5: true) == "This is the newest PS5 update.")
        #expect(TourFirstUpdateCopy.spokenTitle(onPS5: true) == "Tour, step 1 of 2. This is the newest PS5 update.")
    }

    @Test func likelyOrReportedNeverSaysPS5() {
        #expect(TourFirstUpdateCopy.title(onPS5: false) == "This is the newest update.")
        #expect(TourFirstUpdateCopy.spokenTitle(onPS5: false) == "Tour, step 1 of 2. This is the newest update.")
        for one in [true, false] { for table in [true, false] { for left in [true, false] {
            #expect(!TourFirstUpdateCopy.line(oneColumn: one, tabletop: table, pageOnLeft: left).contains("PS5"))
        } } }
    }

    /// Iris's tour-082 spec: the line says how the page in this pose links to its update, and turns round with swapped sides.
    @Test func theLineFitsThePose() {
        #expect(TourFirstUpdateCopy.line(oneColumn: true, tabletop: false, pageOnLeft: false) == "Everything it changed is on this page.")
        #expect(TourFirstUpdateCopy.line(oneColumn: false, tabletop: true, pageOnLeft: false) == "Each heading below shows its notes above.")
        #expect(TourFirstUpdateCopy.line(oneColumn: false, tabletop: false, pageOnLeft: false) == "Each update on the left opens its notes on the right.")
        #expect(TourFirstUpdateCopy.line(oneColumn: false, tabletop: false, pageOnLeft: true) == "Each update on the right opens its notes on the left.")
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
