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

    /// Nadia's call after Quinn's stills of #1144: one at a time at every text size. The offer never shows while the tip is up and comes
    /// the moment the tip goes.
    @Test func theAlertsOfferWaitsForTheTipAndNeverShowsWithIt() {
        let m = model()
        m.qaHoldTourTip = true   // the tip counts as showing on its page
        m.tourTipRelease = "r1"
        m.tourAlertsRelease = "r1"
        #expect(m.tourTipShowing(for: "r1"))
        #expect(!m.tourAlertsOfferVisible(for: "r1"), "never together")
        m.endTourTip()
        #expect(!m.tourTipShowing(for: "r1"))
        #expect(m.tourAlertsOfferVisible(for: "r1"), "the offer comes in once the tip is gone")
        #expect(!m.tourAlertsOfferVisible(for: "r2"), "only on its own update's page")
    }

    /// Iris (#1144): pinned from std to AX2 outside Tabletop; from AX3 (and always in Tabletop) it takes the tip's place in the flow at full size.
    @Test func theOfferPinsUpToAX2AndTakesTheTipsPlaceFromAX3() {
        for size in [DynamicTypeSize.large, .accessibility1, .accessibility2] {
            #expect(TourAlertsCard.pins(pose: .closed, typeSize: size))
            #expect(TourAlertsCard.pins(pose: .book, typeSize: size))
        }
        for size in [DynamicTypeSize.accessibility3, .accessibility4, .accessibility5] {
            #expect(!TourAlertsCard.pins(pose: .closed, typeSize: size))
            #expect(!TourAlertsCard.pins(pose: .book, typeSize: size))
        }
        #expect(!TourAlertsCard.pins(pose: .tabletop, typeSize: .large), "Tabletop draws it in the lower half's flow")
        #expect(!TourAlertsCard.pins(pose: .tabletop, typeSize: .accessibility5))
    }
}
