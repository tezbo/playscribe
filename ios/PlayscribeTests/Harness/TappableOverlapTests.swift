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

    /// Every accessibility element with this label, in window points. Unlike `Rendered.uikitControl` it does not ask that the frame meet the
    /// harness's small window, so a control far down a tall page is found too.
    static func elements(_ label: String, in root: UIView) -> [CGRect] {
        var out: [CGRect] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ o: NSObject, _ depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted else { return }
            if o.accessibilityLabel == label {
                let f = (o as? UIView).map { $0.convert($0.bounds, to: nil) } ?? o.accessibilityFrame
                if f.width > 1, f.height > 1 { out.append(f) }
            }
            var kids: [NSObject] = (o as? UIView)?.subviews ?? []
            kids += (o.accessibilityElements as? [NSObject]) ?? []
            let n = o.accessibilityElementCount()
            if n != NSNotFound, n > 0 { kids += (0..<min(n, 300)).compactMap { o.accessibilityElement(at: $0) as? NSObject } }
            kids.forEach { walk($0, depth + 1) }
        }
        walk(root, 0)
        return out
    }

    /// The card in question is the ordinary one after the tiles (`topCards`), not the pinned early offer (Quinn's correction on #1161), so the
    /// early offer is off here. The Book page is made tall so the card is laid out and on the page without a scroll.
    @Test(.timeLimit(.minutes(3)))
    func theAlertsCardAfterTheTilesHoldsItsButtonsTextInBookAtAX5() async throws {
        let model = FoldHost.demoModel()
        model.alertsOfferPending = false
        model.toast = nil
        try #require(model.showsNotificationCard && !model.earlyAlertsOfferDue, "the card after the tiles is not due here, so nothing was tested")
        var pose = HarnessPose.named("book")
        pose.container.height = 3000
        pose.division = pose.division.map { CGRect(x: $0.minX, y: 0, width: $0.width, height: 3034) }
        let size = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
        let r = try #require(await HarnessRules.timedRender(pose, type: size, model: model))
        defer { FoldHost.dispose(r) }
        let ons = Self.elements("Turn on alerts", in: r.controller.view), nos = Self.elements("Not now", in: r.controller.view)
        print("harness error: [info, t-081] pose \(r.livePose) cards \(String(describing: r.named["libraryCards"])) Turn on \(ons) Not now \(nos) frames \(r.frames.map(HarnessRules.brief))")
        #expect(r.livePose == .book)
        let on = try #require(ons.first, "SETUP: Turn on alerts is not in the tree"), no = try #require(nos.first, "SETUP: Not now is not in the tree")
        let needOn = Self.textHeight("Turn on alerts", size: size, width: on.width), needNo = Self.textHeight("Not now", size: size, width: no.width)
        print("harness error: [info, t-081] text needs: Turn on \(needOn) has \(on.height); Not now \(needNo) has \(no.height)")
        #expect(!on.insetBy(dx: 0.5, dy: 0.5).intersects(no.insetBy(dx: 0.5, dy: 0.5)), "FRAMES: Turn on alerts \(on) and Not now \(no) overlap")
        #expect(needOn <= on.height, "TEXT: Turn on alerts needs \(needOn) pt and its button is \(on.height)")
        #expect(needNo <= no.height, "TEXT: Not now needs \(needNo) pt and its button is \(no.height)")
    }

    /// The tappable frames of `card` laid out in a box `height` tall at Book's left page width, at AX5.
    static func buttonFrames<V: View>(_ card: V, height: CGFloat) async throws -> [CGRect] {
        let box = FoldHost.Box()
        let root = card.frame(width: 390, height: height, alignment: .top)
            .font(PlayscribeFont.body).environment(FoldHost.demoModel()).environment(\.dynamicTypeSize, .accessibility5)
            .onPreferenceChange(TappableFrameKey.self) { box.frames = $0 }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        FoldAuditSwitch.enabled = true
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        for _ in 0..<8 { window.layoutIfNeeded(); try await Task.sleep(for: .milliseconds(150)) }
        return box.frames
    }

    /// The suspected cause, measured on the card alone: offered less height than it needs, does it squeeze its buttons (`hitTarget()` is a 44 pt
    /// minimum, so a squeezed button reports 44 while its text draws at full size)? The same card with a fixed vertical size is the control.
    @Test func theAlertsCardKeepsItsButtonsHeightWhenOfferedLess() async throws {
        let card = NotificationInviteCard(gameName: "Hades II")
        let full = try await Self.buttonFrames(card, height: 1200)
        let squeezed = try await Self.buttonFrames(card, height: 300)
        let fixed = try await Self.buttonFrames(card.fixedSize(horizontal: false, vertical: true), height: 300)
        print("harness error: [info, t-081] card alone, offered 1200: \(full); offered 300: \(squeezed); offered 300 with fixedSize: \(fixed)")
        try #require(full.count >= 2 && squeezed.count >= 2 && fixed.count >= 2, "SETUP: button frames missing")
        #expect(zip(full, fixed).allSatisfy { abs($0.height - $1.height) < 1 }, "FIXED: a fixed vertical size does not restore the buttons")
        #expect(zip(full, squeezed).allSatisfy { abs($0.height - $1.height) < 1 }, "SQUEEZE: button heights \(full.map(\.height)) shrink to \(squeezed.map(\.height))")
    }
}
