import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-275 (Iris, #1176): at the largest text the "Open your Duo like a book" card stood at its height cap with empty bands above and below its words.
@MainActor
@Suite(.serialized)
struct PoseTipCardHeightTests {
    /// The card at the Closed prompt's width, with room to spare, at AX5: its height and its button's frame in the card.
    private static func measure(cap: CGFloat?) async throws -> (height: CGFloat, button: CGRect) {
        let box = FoldHost.Box()
        let root = PoseTipCard(tip: .bookPrompt, floating: true, maxHeight: cap, cardWidth: 350)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.named["card"] = $0 }
            .frame(width: 350).frame(height: 1400, alignment: .top)
            .font(PlayscribeFont.body).environment(FoldHost.demoModel()).environment(\.dynamicTypeSize, .accessibility5)
            .onPreferenceChange(TappableFrameKey.self) { box.frames = $0 }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        FoldAuditSwitch.enabled = true
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        for _ in 0..<8 { window.layoutIfNeeded(); try await Task.sleep(for: .milliseconds(150)) }
        return (box.named["card"]?.height ?? 0, try #require(box.frames.first, "SETUP: no button frame"))
    }

    /// Room for the words under the cap: the card is exactly as tall as with no cap at all.
    @Test func theCardIsAsTallAsItsWordsUnderTheCap() async throws {
        let free = try await Self.measure(cap: nil)
        let capped = try await Self.measure(cap: free.height + 200)
        #expect(free.height > 100, "SETUP: \(free.height)")
        #expect(abs(capped.height - free.height) < 1, "\(capped.height), its words need \(free.height)")
    }

    /// Words taller than the cap still scroll above a whole button inside the card.
    @Test func longWordsScrollAboveAButtonThatStays() async throws {
        let free = try await Self.measure(cap: nil)
        let cap = free.height - 32 - 80
        let capped = try await Self.measure(cap: cap)
        #expect(capped.height <= cap + 32 + 1, "\(capped.height) over the cap \(cap) and its padding")
        #expect(abs(capped.button.height - free.button.height) < 1, "button \(capped.button.height), was \(free.button.height)")
    }
}
