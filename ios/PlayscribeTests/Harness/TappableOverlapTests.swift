import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// t-081-test-no-two-tappable-frames-overlap, first step: bug-264 (issue #1161), the Library's alerts offer in Book at the largest text, where
/// "Not now" was drawn over "Turn on alerts". Quinn's frame list had both buttons 44 pt high and 12 pt apart, so frames alone may miss it: this
/// reads the frames AND compares the height each label's text needs at the button's width with the height the button has.
@MainActor
@Suite(.serialized)
struct TappableOverlapTests {
    /// The height `text` needs in the app's body font at `size`, wrapped at `width`, with no button padding: a lower bound, so a button shorter
    /// than this certainly draws its text outside its own frame.
    static func textHeight(_ text: String, size: UIContentSizeCategory, width: CGFloat) -> CGFloat {
        let base = UIFont(name: "InstrumentSans-Regular", size: 17) ?? .systemFont(ofSize: 17)
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
        let box = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
        return box.height.rounded(.up)
    }

    @Test(.timeLimit(.minutes(3)))
    func theLibraryAlertsOfferButtonsHoldTheirTextInBookAtAX5() async throws {
        let model = FoldHost.demoModel()
        model.alertsOfferPending = true
        model.toast = nil
        try #require(model.showsEarlyAlertsOffer, "the offer is not due here (authorization \(NotificationService.shared.authorization.rawValue)), so nothing was tested")
        let r = try #require(await HarnessRules.timedRender(HarnessPose.named("book"), type: .accessibilityExtraExtraExtraLarge, model: model))
        defer { FoldHost.dispose(r) }
        let on = try #require(r.uikitControl(label: "Turn on alerts"), "Turn on alerts is not on the page")
        let no = try #require(r.uikitControl(label: "Not now"), "Not now is not on the page")
        // The card caps its text at AX3 on main, so AX3 is the least its labels need.
        let needOn = Self.textHeight("Turn on alerts", size: .accessibilityExtraLarge, width: on.width)
        let needNo = Self.textHeight("Not now", size: .accessibilityExtraLarge, width: no.width)
        print("harness error: [info, t-081] offer Book AX5: Turn on \(on) needs \(needOn); Not now \(no) needs \(needNo); card height \(model.earlyOfferHeight); frames \(r.frames.map(HarnessRules.brief))")
        #expect(!on.insetBy(dx: 0.5, dy: 0.5).intersects(no.insetBy(dx: 0.5, dy: 0.5)), "FRAMES: Turn on alerts \(on) and Not now \(no) overlap")
        #expect(needOn <= on.height, "TEXT: Turn on alerts needs \(needOn) pt and its button is \(on.height)")
        #expect(needNo <= no.height, "TEXT: Not now needs \(needNo) pt and its button is \(no.height)")
    }
}
