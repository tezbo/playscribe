import CoreGraphics
import Testing
@testable import Playscribe

/// bug-260 (Terry, build 33, Dragon Ball: Xenoverse 2 with the Duo open): a parent hands a FlowLayout back the width it reported, rounded
/// to a pixel; a row that filled it exactly wrapped at placement, and the next block was drawn over the extra row.
/// The flow is tested on plain sizes (`FlowLayout.arrange`): hosting a Layout in UIKit did not return the wrapped height in CI.
struct FlowLayoutSlackTests {
    /// Fails with the actual points and size in the message (blind-fix-limit: `#expect` alone printed no values in the CI log).
    private func expectHeight(_ widths: [CGFloat], in width: CGFloat, _ expected: CGFloat, _ why: String = "") {
        let r = FlowLayout.arrange(widths.map { CGSize(width: $0, height: 44) }, in: width, spacing: 8)
        if r.size.height != expected {
            Issue.record("flow-diag \(why) widths \(widths) in \(width) slack \(FlowLayout.slack) expected \(expected) -> points \(r.points) size \(r.size)")
        }
    }

    @Test func aRowThatFitsToWithinAPointStaysOneRow() {
        // Two boxes and the gap need 208 pt; 207.4 is a pixel-rounded 208.
        expectHeight([100, 100, 100], in: 207.4, 44 + 8 + 44, "two on the first row, the third on the second, not three rows")
        expectHeight([100, 100, 100], in: 208, 44 + 8 + 44)
        expectHeight([100, 100], in: 207.4, 44, "the reported width of a full row holds the row")
    }

    /// Iris (#1153): badges flow side by side whenever they fit, for one, three and six badges including a long one; a row breaks only at a
    /// whole badge, and the reported height is the rows actually drawn.
    @Test func oneThreeAndSixBadgesFlowWholeIncludingALongOne() {
        expectHeight([80], in: 300, 44)
        expectHeight([80, 140, 90], in: 330, 44, "three that fit one row sit side by side")
        expectHeight([80, 140, 90], in: 300, 44 + 8 + 44, "the third breaks as a whole badge")
        expectHeight([80, 140, 90, 100, 70, 120], in: 300, 44 * 3 + 8 * 2)
        expectHeight([80, 290, 90], in: 300, 44 * 3 + 8 * 2, "a long badge takes a row of its own")
    }

    @Test func aRowThatCannotFitStillWraps() {
        expectHeight([100, 100, 100], in: 150, 44 * 3 + 8 * 2)
        expectHeight([100, 100, 100], in: 320, 44, "all three fit one row")
    }

    @Test func placementAndSizeAgree() {
        let sizes = [CGSize(width: 100, height: 44), CGSize(width: 100, height: 44), CGSize(width: 100, height: 44)]
        let reported = FlowLayout.arrange(sizes, in: 1000, spacing: 8).size
        let placed = FlowLayout.arrange(sizes, in: reported.width.rounded(.down), spacing: 8)
        #expect(placed.size.height == reported.height, "handed its own width back, rounded down a hair, it draws no extra row")
    }
}
