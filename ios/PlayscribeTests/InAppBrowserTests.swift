import Foundation
import Testing
@testable import Playscribe

/// s-07-in-app-browser plumbing: off until Iris signs the design; when on, web pages open in the sheet, everything else
/// (YouTube, other schemes, Tabletop) keeps its current route.
@MainActor
struct InAppBrowserTests {
    private let page = URL(string: "https://www.playstation.com/en-us/games/")!

    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "browser-\(UUID().uuidString).json"))
    }

    @Test func offByDefault() {
        #expect(!InAppBrowser.isOn(internalTools: true, flag: false), "no switch set: off, on every build")
        let m = model()
        m.livePose = .flat
        #expect(!m.openLink(page, inAppBrowser: false), "off: the system opens the page, as before")
        #expect(m.browserPage == nil)
    }

    @Test func distributionBuildsNeverTurnItOn() {
        #expect(!InAppBrowser.isOn(internalTools: false, flag: true), "TestFlight and the App Store never get the unsigned design")
        #expect(InAppBrowser.isOn(internalTools: true, flag: true))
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
