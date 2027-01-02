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

    /// bug-339 (Iris): "That’s the tour." at the largest text reaches over the front cover, so it floats there; a short pill below it doesn't.
    @Test func aTallToastFloatsOverTheFrontCover() {
        #expect(RunsUnderMessage.runsUnder(bottom: 506, message: CGRect(x: 16, y: 393, width: 294, height: 235)))
        #expect(!RunsUnderMessage.runsUnder(bottom: 506, message: CGRect(x: 16, y: 584, width: 294, height: 44)))
        #expect(!RunsUnderMessage.runsUnder(bottom: 200, message: CGRect(x: 16, y: 393, width: 294, height: 235)), "Scrolled past the cover the page ends above it")
        #expect(!RunsUnderMessage.runsUnder(bottom: 506, message: nil))
    }

    /// bug-284: messages taller than the screen never grow their layer.
    @Test func theMessageLayerIsTheSizeItIsGiven() {
        let tall = UIHostingController(rootView: Color.clear.frame(height: 900).modifier(MessageLayer()))
        #expect(tall.sizeThatFits(in: CGSize(width: 300, height: 300)).height == 300)
        let before = UIHostingController(rootView: Color.clear.frame(height: 900).frame(maxWidth: .infinity, maxHeight: .infinity))
        #expect(before.sizeThatFits(in: CGSize(width: 300, height: 300)).height > 300, "SETUP: a maximum alone does grow the layer")
    }

    /// The frozen case as the app builds it: the toast at the largest text, with an offer whose top leaves it no room. Before the fix
    /// this never came back. On a game page the offer under it is not counted, so the toast stays at the bottom edge.
    @Test func aToastWithNoRoomAboveTheOfferSettles() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "bug284-\(UUID().uuidString).json"))
        let size = CGSize(width: 466, height: 644)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: LowerMessages(duo: DuoContext(pose: .closed, size: size))
            .frame(width: size.width, height: size.height).ignoresSafeArea()
            .environment(model).environment(\.dynamicTypeSize, .accessibility5))
        window.isHidden = false
        defer { window.isHidden = true }
        model.pinnedCard = (UUID(), CGRect(x: 0, y: 60, width: 466, height: 584))
        model.toast = Toast(text: "Added The Blood of Dawnwalker", undo: {})
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let lifted = try #require(model.messageFrame)
        #expect(lifted.height > 100, "the toast keeps the height its words need: \(lifted)")
        #expect(lifted.minY >= -0.5 && lifted.maxY <= size.height + 0.5, "\(lifted)")
        model.nav.gameID = "dawnwalker"
        try await Task.sleep(for: .milliseconds(600))
        let onPage = try #require(model.messageFrame)
        #expect(abs(onPage.maxY - (size.height - 16)) < 1, "\(onPage)")
    }

    /// The log line a freeze leaves behind: silent for an animation, then six lines, then silent again. A new turn starts a new count.
    @Test func theLoopWatchSpeaksOnlyForALoop() async throws {
        let watch = LayoutLoopWatch("test")
        let logged = (1...1000).map { _ in watch.note("x") }
        #expect(!logged.prefix(400).contains(true))
        #expect(logged.filter { $0 }.count == 6)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!(1...400).map { _ in watch.note("x") }.contains(true))
    }
}
