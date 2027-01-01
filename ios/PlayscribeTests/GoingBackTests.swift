import Foundation
import Testing
import UIKit
@testable import Playscribe

/// s-081 (Terry, 29 Dec; Iris's spec): going back is a setting. Shelf (default) shrinks the page back into its Library tile, only when
/// it was opened from that tile and never in Tabletop; everything else slides. Every choice keeps bug-261's no-reflow rule.
@MainActor
struct GoingBackTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "goingback-\(UUID().uuidString).json"))
        m.resetDemo()
        return m
    }

    @Test("Shelf zooms only from a tapped tile and never in Tabletop; Slide never zooms")
    func zoomRules() {
        for pose in [Pose.closed, .book, .flat] {
            #expect(GoingBack.zooms(setting: .shelf, pose: pose, openedFromTile: true))
            #expect(!GoingBack.zooms(setting: .shelf, pose: pose, openedFromTile: false), "no tile to return to: slide")
            #expect(!GoingBack.zooms(setting: .slide, pose: pose, openedFromTile: true))
        }
        #expect(!GoingBack.zooms(setting: .shelf, pose: .tabletop, openedFromTile: true), "Tabletop slides")
    }

    @Test("Shelf is the default, the choice is kept in the state file, and Slide is stored as itself")
    func settingDefaultsAndPersists() {
        let m = model()
        #expect(m.goingBack == .shelf)
        #expect(m.data.goingBack == nil)
        m.goingBack = .slide
        #expect(m.data.goingBack == .slide)
        m.goingBack = .shelf
        #expect(m.data.goingBack == nil)
    }

    @Test("A tile tap opens the game with its tile; any other way in slides")
    func tileIsRemembered() throws {
        let m = model()
        let ids = m.data.collection.map(\.gameID)
        let a = try #require(ids.first), b = try #require(ids.dropFirst().first)
        m.livePose = .closed
        m.openFromTile(a)
        #expect(m.shelfZooms(a))
        m.closeGame()
        m.openGame(b)
        #expect(!m.shelfZooms(b) && !m.shelfZooms(a), "opened from somewhere else (search, an alert, the deck): slide")
        m.closeGame()
        m.openFromTile(a)
        m.closeGame()
        m.openGame(a)
        #expect(!m.shelfZooms(a), "the same game, this time from somewhere else")
        m.closeGame()
        m.livePose = .tabletop
        m.openFromTile(a)
        #expect(!m.shelfZooms(a), "Tabletop slides")
        m.closeGame()
        m.livePose = .closed
        m.goingBack = .slide
        m.openFromTile(a)
        #expect(!m.shelfZooms(a))
    }

    /// The motion is a modifier inside an `if`: if the answer changed while the page was open, the page would be rebuilt and lose its place.
    @Test("An open page keeps its motion through sections, folds, a second game and a changed setting")
    func motionNeverChangesWhileThePageIsOpen() throws {
        let m = model()
        let ids = m.data.collection.map(\.gameID)
        let a = try #require(ids.first), b = try #require(ids.dropFirst().first)
        m.livePose = .closed
        m.openFromTile(a)
        m.openGame(a, chapter: .updates)
        #expect(m.shelfZooms(a), "a section of the open game")
        m.livePose = .tabletop
        #expect(m.shelfZooms(a), "a fold")
        m.goingBack = .slide
        #expect(m.shelfZooms(a), "the setting counts from the next game opened")
        m.openGame(b)
        #expect(m.shelfZooms(a) && !m.shelfZooms(b), "a second game slides over the first, which stays as it was")
        m.closeGame()
        #expect(m.nav.gameID == a && m.shelfZooms(a), "back on the first game")
        m.openGame(b)
        m.openGame(a)
        #expect(!m.shelfZooms(a), "the same game again, over the second: its way back is that game, not the tile")
    }

    /// The system zoom closes a page that is pulled down (Iris, 1 Jan: it must not).
    @Test("A pull down holds back the page's own pans only: the edge swipe and scrolling never wait")
    func pullDownNeverCloses() {
        typealias F = ShelfPage.Finder
        #expect(F.isPullDown(CGPoint(x: 20, y: 400)))
        for v in [CGPoint(x: 400, y: 20), CGPoint(x: 0, y: -400), .zero] { #expect(!F.isPullDown(v)) }
        let f = F(gameID: "a"), page = UIView(), scroll = UIScrollView()
        page.addSubview(scroll)
        page.addGestureRecognizer(f.pull)
        let down = UIPanGestureRecognizer(), edge = UIScreenEdgePanGestureRecognizer(), tap = UITapGestureRecognizer()
        for g in [down, edge, tap] { page.addGestureRecognizer(g) }
        #expect(f.gestureRecognizer(f.pull, shouldBeRequiredToFailBy: down))
        #expect(!f.gestureRecognizer(f.pull, shouldBeRequiredToFailBy: edge))
        #expect(!f.gestureRecognizer(f.pull, shouldBeRequiredToFailBy: tap))
        #expect(!f.gestureRecognizer(f.pull, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))
        #expect(f.gestureRecognizer(f.pull, shouldRecognizeSimultaneouslyWith: scroll.panGestureRecognizer))
        #expect(!f.pull.cancelsTouchesInView)
    }

    /// Iris, 1 Jan: the clock stayed white on cream until the landing had finished.
    @Test("As a page starts to land its art no longer holds the clock white; the Library's own art still does")
    func landingPageLetsTheClockGo() {
        let page = UUID(), library = UUID()
        let hero = CGRect(x: 0, y: 0, width: 466, height: 200), cover = CGRect(x: 0, y: -100, width: 466, height: 506)
        let pages = [page: "a"]
        #expect(StatusBarTone.counted([page: hero], pages: pages, landing: nil) == [hero])
        #expect(StatusBarTone.counted([page: hero], pages: pages, landing: "a").isEmpty)
        #expect(StatusBarTone.counted([page: hero], pages: pages, landing: "b") == [hero], "another page")
        #expect(StatusBarTone.counted([page: hero, library: cover], pages: pages, landing: "a") == [cover])
    }

    /// A zoom needs its source: the grid tile is one and opens as one; the list row isn't, so its page slides.
    @Test("The grid tile is the zoom's source and opens as one; the list row slides")
    func onlyTheTileZooms() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Playscribe/UI/LibraryView.swift")
        let s = try String(contentsOf: url, encoding: .utf8)
        let row = try #require(s.range(of: "struct GameRow: View")), tile = try #require(s.range(of: "struct GameTile: View"))
        let end = try #require(s.range(of: "struct TileCaption: View"))
        let rowText = s[row.lowerBound..<tile.lowerBound], tileText = s[tile.lowerBound..<end.lowerBound]
        #expect(tileText.contains("model.openFromTile(row.id)") && tileText.contains(".shelfSource(row.id"))
        #expect(!rowText.contains("openFromTile") && !rowText.contains("shelfSource"))
    }
}
