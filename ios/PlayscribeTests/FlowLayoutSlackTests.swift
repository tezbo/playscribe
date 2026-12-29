import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-260 (Terry, build 33, Dragon Ball: Xenoverse 2 with the Duo open): a parent hands a FlowLayout back the width it reported, rounded
/// to a pixel; a row that filled it exactly wrapped at placement, and the next block was drawn over the extra row.
@MainActor
struct FlowLayoutSlackTests {
    private func height(width: CGFloat) -> CGFloat {
        let box = Color.clear.frame(width: 100, height: 44)
        let host = UIHostingController(rootView: FlowLayout(spacing: 8) { box; box; box }.fixedSize(horizontal: false, vertical: true))
        return host.sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }

    @Test func aRowThatFitsToWithinAPointStaysOneRow() {
        // Two boxes and the gap need 208 pt; 207.4 is a pixel-rounded 208.
        #expect(height(width: 207.4) == 44 + 8 + 44, "two on the first row, the third on the second, not three rows")
        #expect(height(width: 208) == 44 + 8 + 44)
    }

    /// Iris (#1153): badges flow side by side whenever they fit, for one, three and six badges including a long one; a row breaks only at a
    /// whole badge, and the reported height is the rows actually drawn.
    @Test func oneThreeAndSixBadgesFlowWholeIncludingALongOne() {
        func rows(_ widths: [CGFloat], in width: CGFloat) -> CGFloat {
            let host = UIHostingController(rootView: FlowLayout(spacing: 8) {
                ForEach(Array(widths.enumerated()), id: \.offset) { Color.clear.frame(width: $0.element, height: 44) }
            }.fixedSize(horizontal: false, vertical: true))
            return host.sizeThatFits(in: CGSize(width: width, height: 2000)).height
        }
        #expect(rows([80], in: 300) == 44)
        #expect(rows([80, 140, 90], in: 330) == 44, "three that fit one row sit side by side")
        #expect(rows([80, 140, 90], in: 300) == 44 + 8 + 44, "the third breaks as a whole badge")
        #expect(rows([80, 140, 90, 100, 70, 120], in: 300) == 44 * 3 + 8 * 2)
        #expect(rows([80, 290, 90], in: 300) == 44 * 3 + 8 * 2, "a long badge takes a row of its own")
    }

    @Test func aRowThatCannotFitStillWraps() {
        #expect(height(width: 150) == 44 * 3 + 8 * 2)
        #expect(height(width: 320) == 44, "all three fit one row")
    }
}
