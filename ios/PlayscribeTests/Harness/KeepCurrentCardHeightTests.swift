import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-269 (Iris, #1177): in Book at the largest text the hourly-checks card drew "Not now" over the bottom of "Turn on". The two frames were
/// 44 pt high and 12 pt apart, so they never intersected: the buttons were shorter than what they drew (the fault bug-264 has in the alerts card).
@MainActor
@Suite(.serialized)
struct KeepCurrentCardHeightTests {
    /// The card's tappable frames, laid out in a box `height` tall at Book's left page width, at AX5.
    private static func tappableFrames(height: CGFloat) async throws -> [CGRect] {
        let box = FoldHost.Box()
        let root = KeepCurrentCard().frame(width: 390, height: height, alignment: .top)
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

    /// Offered less height than it needs, "What is sent", "Turn on" and "Not now" keep their full height.
    @Test func buttonsKeepTheirHeightWhenTheCardIsOfferedLess() async throws {
        let full = try await Self.tappableFrames(height: 2000)
        let squeezed = try await Self.tappableFrames(height: 300)
        try #require(full.count == 3 && squeezed.count == full.count, "SETUP: tappable frames missing: \(full) \(squeezed)")
        #expect(zip(full, squeezed).allSatisfy { abs($0.height - $1.height) < 1 }, "heights \(full.map(\.height)) shrink to \(squeezed.map(\.height))")
    }
}
