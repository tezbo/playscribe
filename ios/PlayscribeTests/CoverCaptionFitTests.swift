import SwiftUI
import Testing
@testable import Playscribe

/// imp-cover-measure-controls-bottom (Iris 8 Dec, option B): the caption steps down only where its box really intersects a control.
struct CoverCaptionFitTests {
    private let settings = CGRect(x: 400, y: 150, width: 44, height: 44)

    @Test func aCaptionOverlappingAControlCollides() {
        let plate = CGRect(x: 20, y: 120, width: 400, height: 300)   // reaches x 420, into the control at 400
        #expect(CoverCaptionFit.collides(plate: plate, controls: [settings]))
    }

    @Test func aCaptionKeptClearByTheTrailingPadDoesNot() {
        let plate = CGRect(x: 20, y: 120, width: 360, height: 300)   // ends at x 380, same vertical band as the control
        #expect(!CoverCaptionFit.collides(plate: plate, controls: [settings]))
        #expect(!CoverCaptionFit.collides(plate: plate, controls: []))
    }

    @Test func touchingEdgesAreNotACollision() {
        let plate = CGRect(x: 20, y: 120, width: 380, height: 300)   // ends exactly where the control begins
        #expect(!CoverCaptionFit.collides(plate: plate, controls: [settings]))
    }

    @Test func theSizesStepDownFromAX3() {
        #expect(CoverCaptionFit.caps.first == .accessibility3)
        #expect(CoverCaptionFit.caps == CoverCaptionFit.caps.sorted(by: >))
    }
}
