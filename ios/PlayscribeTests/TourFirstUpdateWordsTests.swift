import Testing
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
}
