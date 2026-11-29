import Foundation
import Testing
@testable import Playscribe

/// s-07-in-app-browser (design Iris, 29 Nov): web pages open in the in-app browser, placed per pose; everything else (YouTube,
/// other schemes, Tabletop, a link under a sheet already up) keeps its current route.
@MainActor
struct InAppBrowserTests {
    private let page = URL(string: "https://www.playstation.com/en-us/games/")!

    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "browser-\(UUID().uuidString).json"))
    }

    @Test func onInEveryBuild() {
        #expect(InAppBrowser.isOn, "Iris signed the design (29 Nov); the #694 switch is gone")
        let m = model()
        m.livePose = .flat
        #expect(m.openLink(page))
    }

    /// Iris, 29 Nov: Closed full screen, Open the system form sheet; Book and Tabletop hand links to Safari.
    @Test func placementPerPose() {
        #expect(InAppBrowserPlacement.of(.closed) == .fullScreen)
        #expect(InAppBrowserPlacement.of(.flat) == .formSheet)
        #expect(InAppBrowserPlacement.of(.book) == nil, "no system presentation stays clear of the hinge")
        #expect(InAppBrowserPlacement.of(.tabletop) == nil)
    }

    @Test func aSheetAlreadyUpKeepsSafari() {
        let m = model()
        m.livePose = .flat
        m.settingsOpen = true
        #expect(!m.openLink(page), "Settings is a sheet; a second sheet can't present over it")
        #expect(m.browserPage == nil)
    }

    @Test(arguments: [Pose.closed, .flat])
    func webPagesOpenInTheSheet(pose: Pose) {
        let m = model()
        m.livePose = pose
        #expect(m.openLink(page, inAppBrowser: true))
        #expect(m.browserPage == BrowserPage(url: page))
    }

    @Test(arguments: [Pose.tabletop, .book])
    func tabletopAndBookKeepTheSystemBrowser(pose: Pose) {
        let m = model()
        m.livePose = pose
        #expect(!m.openLink(page, inAppBrowser: true), "above the fold in Tabletop; across the hinge in Book")
        #expect(m.browserPage == nil)
    }

    @Test func otherSchemesKeepTheirApps() {
        for s in ["mailto:support@example.com", "tel:123", "itms-apps://apps.apple.com/app/id1", "https:///nohost"] {
            #expect(!InAppBrowser.opens(URL(string: s)!, pose: .flat, on: true), "\(s)")
        }
        #expect(InAppBrowser.opens(URL(string: "http://example.com/")!, pose: .flat, on: true))
    }

    @Test func youTubeStillPlaysInOurPlayer() {
        let m = model()
        m.livePose = .flat
        #expect(m.openLink(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, inAppBrowser: true))
        #expect(m.trailer != nil && m.browserPage == nil, "R-11 comes first")
    }
}
