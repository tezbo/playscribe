import Testing
import Foundation
@testable import Playscribe

/// mf-05 (Jun as Leah): the first tip used to leave by itself after about 12 s; it now stays until the player acts.
struct TourTipStaysTests {
    private func model() -> AppModel { AppModel(storeURL: URL.temporaryDirectory.appending(path: "tipStays-\(UUID().uuidString).json")) }

    @Test func aSmallScrollKeepsTheTipAndA44PointScrollEndsIt() {
        let m = model()
        m.tourTipRelease = "r1"
        m.tourPageScrolled(to: 43, releaseID: "r1")
        #expect(m.tourTipRelease == "r1")
        m.tourPageScrolled(to: 44, releaseID: "r1")
        #expect(m.tourTipRelease == nil)
    }

    @Test func aScrollOnAnotherPageOrWithNoTipChangesNothing() {
        let m = model()
        m.tourTipRelease = "r1"
        m.tourPageScrolled(to: 300, releaseID: "r2")
        m.tourPageScrolled(to: 300, releaseID: nil)
        #expect(m.tourTipRelease == "r1")
    }

    @Test func theStillRouteKeepsTheTipThroughAScroll() {
        let m = model()
        m.tourTipRelease = "r1"
        m.qaHoldTourTip = true
        m.tourPageScrolled(to: 500, releaseID: "r1")
        #expect(m.tourTipRelease == "r1")
    }

    @Test func theTipHasNoTimerAnyMore() throws {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/TourFirstUpdateCard.swift")
        let src = try String(contentsOf: ui, encoding: .utf8)
        #expect(!src.contains("TourFirstUpdateCopy.seconds"))
    }
}
