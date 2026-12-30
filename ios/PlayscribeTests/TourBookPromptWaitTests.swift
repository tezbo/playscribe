import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-272 (Quinn, run 52641106581): fresh install, pick a game with an update, Got it, Not now, and "Open your Duo like a book" never came.
@MainActor
struct TourBookPromptWaitTests {
    @MainActor @Observable final class Probe {
        var tipUp = true
        var started = false
        var ended = false
        var cancelled = false
        var disappeared = false
    }

    /// The shape the wait used to have: a `.task` on a `Group` whose only child is the tip.
    private struct OldShape: View {
        let probe: Probe
        var body: some View {
            Group { if probe.tipUp { Text("Tip") } }
                .task {
                    probe.started = true
                    try? await Task.sleep(for: .seconds(30))
                    probe.cancelled = Task.isCancelled
                    probe.ended = true
                }
                .onDisappear { probe.disappeared = true }
        }
    }

    private func host(_ view: some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func wait(_ seconds: Double = 8, until done: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// The cause: taking the tip away cancels a wait that hangs on it. The shape sits in a stack beside other rows, as `ReleasePage` has it:
    /// there the task should belong to the tip itself. Alone at the root of a window it was not cancelled (CI on 29813563).
    @Test func removingTheTipCancelsATaskThatHangsOnIt() async throws {
        let probe = Probe()
        let window = try host(VStack { Text("Name"); OldShape(probe: probe); Text("Notes") })
        defer { window.isHidden = true }
        await wait { probe.started }
        try #require(probe.started)
        #expect(!probe.cancelled)
        probe.tipUp = false
        await wait { probe.ended }
        #expect(probe.cancelled, "ended \(probe.ended), disappeared \(probe.disappeared)")
    }

    /// The real page, with the tip and the alerts offer up as the tour opens it.
    private func tourPage() throws -> (AppModel, Release, UIWindow) {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "promptWait-\(UUID().uuidString).json"))
        let r = try #require(AppModel.firstTourRelease(m.releases("dawnwalker")))
        m.toast = nil
        m.lastPose = .closed
        m.qaHoldTourTip = true   // the tip counts as showing on its page, whatever the bundled history's newest update is
        m.tourTipRelease = r.id
        m.tourAlertsRelease = r.id
        m.tourResumeUpdates = true
        let page = ScrollView { ReleasePage(release: r) }
            .environment(m)
            .environment(\.duo, DuoContext(pose: .closed, size: CGSize(width: 466, height: 678)))
        return (m, r, try host(page))
    }

    @Test func gotItThenNotNowBringsTheBookPrompt() async throws {
        let (m, _, window) = try tourPage()
        defer { window.isHidden = true }
        try? await Task.sleep(for: .seconds(1.5))
        #expect(m.poseTip == nil, "never while the tip is up")
        m.endTourTip()
        try? await Task.sleep(for: .seconds(1.5))
        #expect(m.poseTip == nil, "never while the alerts offer is unanswered")
        m.endTourAlerts()
        await wait { m.poseTip != nil }
        #expect(m.poseTip == .bookPrompt)
    }

    @Test func skippingTheTourNeverBringsIt() async throws {
        let (m, _, window) = try tourPage()
        defer { window.isHidden = true }
        try? await Task.sleep(for: .seconds(0.5))
        m.endTour()
        try? await Task.sleep(for: .seconds(2))
        #expect(m.poseTip == nil)
    }
}
