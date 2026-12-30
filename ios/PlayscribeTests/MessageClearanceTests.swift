import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-280 (Quinn): at the largest text, with the alerts offer pinned and the pill above it, folding Closed to Tabletop froze the app. The page's
/// pad grew the page, and the page's new bottom grew the pad.
@MainActor
struct MessageClearanceTests {
    /// Tabletop as Quinn's outline has it: the Library starts at y 496 and the pill, held 8 pt under the fold, at 504.
    private let page = CGRect(x: 0, y: 496, width: 613, height: 421)
    private let pillUnderFold = CGRect(x: 16, y: 504, width: 500, height: 90)

    /// The freeze needs this: a page whose height follows a pad taller than itself.
    @Test func aPadTallerThanThePageNeverGrowsIt() {
        let host = UIHostingController(rootView: Color.clear.modifier(BottomRoom(pad: 500)))
        #expect(host.sizeThatFits(in: CGSize(width: 300, height: 300)).height == 300)
        let plain = UIHostingController(rootView: Color.clear.padding(.bottom, 500))
        #expect(plain.sizeThatFits(in: CGSize(width: 300, height: 300)).height > 300, "SETUP: plain padding does grow the page")
    }

    /// Worked out again from the page it leaves, the pad is the same, so the page settles in one pass, with a strip still showing.
    @Test func thePillAtThePagesTopLeavesAStripAndSettles() {
        let pad = MessageClearance.pad(page: page, message: pillUnderFold)
        #expect(pad == page.height - MessageClearance.leastPage)
        #expect(pad < page.height)
    }

    /// Everywhere else the page still ends 12 pt above the pill (bug-158), and a pill beside it takes nothing.
    @Test func thePageEndsAboveThePill() {
        let closed = CGRect(x: 0, y: 0, width: 466, height: 678)
        let pill = CGRect(x: 16, y: 400, width: 380, height: 70)
        #expect(closed.maxY - MessageClearance.pad(page: closed, message: pill) == pill.minY - 12)
        #expect(MessageClearance.pad(page: CGRect(x: 495, y: 0, width: 456, height: 669), message: pill) == 0)
        #expect(MessageClearance.pad(page: closed, message: nil) == 0)
    }
}
