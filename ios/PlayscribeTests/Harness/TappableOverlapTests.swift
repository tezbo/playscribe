import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-264 (issue #1161): the Library's alerts card after the tiles drew "Not now" over "Turn on alerts" in Book at the largest text. Its
/// frames were 44 pt high and 12 pt apart, so they never intersected: the buttons were shorter than their own labels. Measured by Remy.
@MainActor
@Suite(.serialized)
struct TappableOverlapTests {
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

    /// Offered less height than it needs, the card keeps its buttons at full height instead of squeezing them to the 44 pt minimum.
    @Test func theAlertsCardKeepsItsButtonsHeightWhenOfferedLess() async throws {
        let card = NotificationInviteCard(gameName: "Hades II")
        let full = try await Self.buttonFrames(card, height: 1200)
        let squeezed = try await Self.buttonFrames(card, height: 300)
        try #require(full.count >= 2 && squeezed.count == full.count, "SETUP: button frames missing: \(full) \(squeezed)")
        #expect(zip(full, squeezed).allSatisfy { abs($0.height - $1.height) < 1 }, "button heights \(full.map(\.height)) shrink to \(squeezed.map(\.height))")
    }
}
