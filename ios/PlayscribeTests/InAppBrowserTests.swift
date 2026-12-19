import Foundation
import Testing
@testable import Playscribe

/// s-07-in-app-browser (Iris, 29 Nov): web pages open in the app, full screen in Closed and Open (bug-187: a form sheet closed on a tap outside it). Book and
/// Tabletop hand them to the default browser. YouTube links and other schemes keep their current routes.
@MainActor
struct InAppBrowserTests {
    private let page = URL(string: "https://www.playstation.com/en-us/games/")!

    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "browser-\(UUID().uuidString).json"))
    }

    @Test func closedOpensFullScreen() {
        let m = model()
        m.livePose = .closed
        #expect(m.openLink(page))
        #expect(m.browserPage == BrowserPage(url: page))
    }

    /// bug-187 (product owner, beta 5 on a real Duo): Open's form sheet closed on a tap beside it and lost the reader's place, so
    /// Open shows the page full screen too; only the page's own Done closes it.
    @Test func openOpensFullScreen() {
        let m = model()
        m.livePose = .flat
        #expect(m.openLink(page))
        #expect(m.browserPage == BrowserPage(url: page))
    }

    @Test(arguments: [Pose.book, .tabletop])
    func bookAndTabletopHandOffToTheDefaultBrowser(pose: Pose) {
        let m = model()
        m.livePose = pose
        #expect(!m.openLink(page), "Book: a full-screen page would cross the hinge; Tabletop: its controls would sit above the fold")
        #expect(m.browserPage == nil)
    }

    @Test func otherSchemesKeepTheirApps() {
        for s in ["mailto:support@example.com", "tel:123", "itms-apps://apps.apple.com/app/id1", "https:///nohost"] {
            #expect(!InAppBrowser.opens(URL(string: s)!, pose: .flat), "\(s)")
        }
        #expect(InAppBrowser.opens(URL(string: "http://example.com/")!, pose: .flat))
    }

    @Test func youTubeStillPlaysInOurPlayer() {
        let m = model()
        m.livePose = .flat
        #expect(m.openLink(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!))
        #expect(m.trailer != nil && m.browserPage == nil, "R-11 comes first")
    }

    @Test(arguments: [Pose.closed, .flat])
    func settlingInTabletopClosesTheBrowser(from start: Pose) async {
        let m = model()
        m.browserHandOffSettle = .milliseconds(10)
        m.livePose = start
        #expect(m.openLink(page))
        m.livePose = .tabletop
        for _ in 0..<100 where m.browserPage != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(m.browserPage == nil, "the page goes to the default browser instead")
    }

    /// Book keeps an open page full screen: a handoff could only send the first URL, so the reader would lose their place.
    @Test(arguments: [Pose.closed, .flat])
    func settlingInBookKeepsTheBrowser(from start: Pose) async {
        let m = model()
        m.browserHandOffSettle = .milliseconds(10)
        m.livePose = start
        #expect(m.openLink(page))
        let kept = m.browserPage
        m.livePose = .book
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.browserPage == kept)
    }

    /// Unfolding Closed to Open passes the hinge through Tabletop and Book; those passing poses keep the page.
    @Test func passingThroughTabletopAndBookOnTheWayToOpenKeepsTheBrowser() async {
        let m = model()
        m.browserHandOffSettle = .milliseconds(200)
        m.livePose = .closed
        #expect(m.openLink(page))
        m.livePose = .tabletop
        m.livePose = .book
        m.livePose = .flat
        try? await Task.sleep(for: .milliseconds(400))
        #expect(m.browserPage == BrowserPage(url: page))
    }

    @Test func closedToOpenKeepsTheBrowser() async {
        let m = model()
        m.livePose = .closed
        #expect(m.openLink(page))
        m.livePose = .flat
        for _ in 0..<5 { await Task.yield() }
        #expect(m.browserPage == BrowserPage(url: page))
    }
}
