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

    /// Iris, 29 Nov: Closed full screen, Open the system form sheet, Book the left page, Tabletop none (Safari).
    @Test func placementPerPose() {
        #expect(InAppBrowserPlacement.of(.closed) == .fullScreen)
        #expect(InAppBrowserPlacement.of(.flat) == .formSheet)
        #expect(InAppBrowserPlacement.of(.book) == .leftPage)
        #expect(InAppBrowserPlacement.of(.tabletop) == nil)
    }

    /// Quinn on #694: the system form sheet ran from x 8 to 467 in Book, 12 pt into the division at 455 to 495. The panel
    /// keeps 8 pt clear of it and 8 pt in from the leading edge.
    @Test func bookPanelClearsTheHinge() {
        let division = CGRect(x: 455, y: 0, width: 40, height: 669)
        let f = InAppBrowserPlacement.leftPageFrame(container: CGSize(width: 951, height: 669), division: division)
        #expect(f.minX == 8 && f.maxX == 447 && f.height == 669)
        #expect(!f.intersects(division.insetBy(dx: -7.9, dy: 0)), "8 pt clear of the reserved region")
    }

    @Test func aSheetAlreadyUpKeepsSafari() {
        let m = model()
        m.livePose = .flat
        m.settingsOpen = true
        #expect(!m.openLink(page), "Settings is a sheet; a second sheet can't present over it")
        #expect(m.browserPage == nil)
    }

    @Test(arguments: [Pose.closed, .flat, .book])
    func webPagesOpenInTheSheet(pose: Pose) {
        let m = model()
        m.livePose = pose
        #expect(m.openLink(page, inAppBrowser: true))
        #expect(m.browserPage == BrowserPage(url: page))
    }

    @Test func tabletopKeepsTheSystemBrowser() {
        let m = model()
        m.livePose = .tabletop
        #expect(!m.openLink(page, inAppBrowser: true), "the sheet's controls would sit above the fold")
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
