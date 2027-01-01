import CoreGraphics
import SwiftUI
import UIKit
import Testing
@testable import Playscribe

/// bug-064: the status bar is light while art is under it, dark once the art's bottom edge passes the bar, with 8 pt of hysteresis.
struct StatusBarToneTests {
    let bar: CGFloat = 54

    private func art(bottom: CGFloat) -> CGRect { CGRect(x: 0, y: bottom - 300, width: 400, height: 300) }

    @Test func artNotReportedSinceTheResizeIsStale() {
        // bug-137: a hero left over from the Closed layout (678 x 466) never reports after the fold to flat, so it is dropped.
        let stale = UUID(), live = UUID()
        #expect(StatusBarTone.staleArt(stamps: [stale: 1, live: 2], epoch: 2) == [stale])
        #expect(StatusBarTone.staleArt(stamps: [live: 2], epoch: 2).isEmpty)
    }

    @Test func lightWhileArtIsUnderTheBar() {
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [CGRect(x: 0, y: 0, width: 400, height: 300)], coverUp: false))
    }

    @Test func lightWhenArtStartsPartWayDownTheBar() {
        // Closed portrait: the header art starts under the clock, not at the screen's top edge (Mac at d7656024, 3.4:1 dark glyphs).
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [CGRect(x: 0, y: 23, width: 400, height: 180)], coverUp: false))
    }

    /// bug-286: Open at the largest text (951 pt wide), one card fills the pager, 16 to 851. The next waits off screen at 863 to 1698 (Quinn's
    /// log), past the clock's edge at 903, and held the clock white on cream.
    @Test func theNextCardInThePagerIsNotUnderTheClock() {
        let clock = 951 - StatusBarTone.clockReach
        let card = CGRect(x: 16, y: -100, width: 835, height: 254), next = card.offsetBy(dx: 847, dy: 0)
        let pager = CGRect(x: 0, y: 0, width: 835, height: 254)
        #expect(StatusBarTone.isLight(current: true, barBottom: bar, art: [card, next], coverUp: false, clockMinX: clock), "SETUP: the whole frame reaches it")
        let shown = [StatusBarTone.shown(card, pager: pager), StatusBarTone.shown(next, pager: pager.offsetBy(dx: -847, dy: 0))]
        #expect(shown == [card, CGRect(x: 863, y: -100, width: 0, height: 254)])
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: shown.filter { $0.width > 0 }, coverUp: false, clockMinX: clock))
    }

    @Test func artHalfwayThroughASwipeCountsWhereItShows() {
        let half = StatusBarTone.shown(CGRect(x: 456, y: 0, width: 879, height: 200), pager: CGRect(x: -440, y: 0, width: 879, height: 200))
        #expect(half == CGRect(x: 456, y: 0, width: 439, height: 200))
        let alone = CGRect(x: 0, y: 0, width: 400, height: 200)
        #expect(StatusBarTone.shown(alone, pager: nil) == alone, "no pager: all of it")
    }

    @Test func darkOverThePageWithNoArt() {
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: [], coverUp: false))
        // Art lower on the page, not reaching the bar's top, does not count.
        #expect(!StatusBarTone.isLight(current: false, barBottom: bar, art: [CGRect(x: 0, y: 120, width: 400, height: 300)], coverUp: false))
    }

    @Test func goesDarkOnceTheArtsEdgePassesTheBar() {
        #expect(StatusBarTone.isLight(current: true, barBottom: bar, art: [art(bottom: bar + 1)], coverUp: false))
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: [art(bottom: bar)], coverUp: false))
    }

    @Test func comesBackLightOnlyEightPointsLater() {
        // Dark now: the edge back at the bar, or up to 8 pt below it, keeps it dark (no flicker on a resting scroll).
        for bottom in [bar + 1, bar + 4, bar + 8] {
            #expect(!StatusBarTone.isLight(current: false, barBottom: bar, art: [art(bottom: bottom)], coverUp: false), "bottom \(bottom)")
        }
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [art(bottom: bar + 9)], coverUp: false))
    }

    @Test func alwaysLightOverThePlayer() {
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [], coverUp: true))
        #expect(StatusBarTone.isLight(current: false, barBottom: 0, art: [], coverUp: true))
    }

    @Test func alwaysLightOnADarkPage() {
        // G-11: the scheme can change at runtime; on a dark page the bar is light whatever is under it.
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [], coverUp: false, pageLight: false))
        #expect(StatusBarTone.isLight(current: true, barBottom: bar, art: [art(bottom: bar)], coverUp: false, pageLight: false))
    }

    @Test(arguments: [CGFloat(47), 54, 59, 62])
    func darkPageIsLightWhateverTheBar(bar: CGFloat) {
        // The bar heights of the poses (Closed, Book, Open, Tabletop): the decision never uses the pose, and dark is always light.
        for art in [[], [CGRect(x: 0, y: 0, width: 400, height: 300)], [CGRect(x: 0, y: bar - 10, width: 400, height: 20)]] {
            #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: art, coverUp: false, pageLight: false))
            #expect(StatusBarTone.isLight(current: true, barBottom: bar, art: art, coverUp: false, pageLight: false))
        }
    }

    @Test("Art on the leading page does not hold the clock on the trailing page light (bug-137, still 21)")
    func leadingPageArtIsNotUnderTheClock() {
        let leftPageHero = CGRect(x: 0, y: -4, width: 330, height: 300)
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [leftPageHero], coverUp: false))
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: [leftPageHero], coverUp: false, clockMinX: 669 - 110))
        let fullWidth = CGRect(x: 0, y: -4, width: 669, height: 300)
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [fullWidth], coverUp: false, clockMinX: 669 - 110))
    }

    @Test("A full-height sheet's pale surface is under the clock, so the art behind it does not hold it light (bug-137)")
    func aSheetOverArtGivesDarkGlyphs() {
        let cover = CGRect(x: 0, y: -15, width: 495, height: 536)
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [cover], coverUp: false, sheetUp: false))
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: [cover], coverUp: false, sheetUp: true))
        // A player over the sheet, or the dark scheme, still holds them light.
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [cover], coverUp: true, sheetUp: true))
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [cover], coverUp: false, pageLight: false, sheetUp: true))
    }
}

/// Quinn's gate on #567: while the app window is dark no tone window exists, so the bar comes from the app's window exactly as
/// before; G-11 can switch the scheme at runtime, so dark → light → dark is checked on a live scene.
@MainActor
struct StatusBarToneWindowTests {
    private var scene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }

    /// bug-306: the front cover preview is dark art under the clock, as the players are, over a light Settings sheet.
    @Test func theFrontCoverPreviewCountsAsADarkCover() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tone-\(UUID().uuidString).json"))
        let preview = FrontCoverPreview.shared
        preview.open = false
        defer { preview.open = false }
        #expect(!model.darkCoverUp)
        preview.open = true
        #expect(model.darkCoverUp == FrontCoverPreview.available)
        #expect(FrontCoverPreview.available, "the unit build shows internal tools")
    }

    @Test func darkNeverMakesTheWindow() throws {
        let scene = try #require(scene)
        let tone = StatusBarTone()
        tone.attach(to: scene)
        tone.setPageLight(false)
        tone.setCover(true)
        tone.setCover(false)
        tone.report(UUID(), frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        #expect(!tone.hasWindow)
        #expect(!tone.windowShown)
        #expect(tone.style == .lightContent)
    }

    @Test func darkToLightToDark() throws {
        let scene = try #require(scene)
        let tone = StatusBarTone()
        tone.attach(to: scene)
        #expect(!tone.hasWindow)

        tone.setPageLight(true)
        #expect(tone.windowShown)
        #expect(tone.style == .darkContent, "light page, no art under the bar: dark glyphs over cream")
        let art = UUID()
        tone.report(art, frame: CGRect(x: 0, y: 0, width: scene.coordinateSpace.bounds.width, height: 300))
        // The test host may run with no status bar (height 0); the art rule itself is covered above with fixed bar heights.
        if tone.barBottom > 0 { #expect(tone.style == .lightContent, "light page, art under the bar") }

        tone.setPageLight(false)
        #expect(!tone.windowShown, "dark again: the window is hidden and the app's window sets the bar")
        #expect(tone.style == .lightContent)

        tone.setPageLight(true)
        #expect(tone.windowShown)
        tone.report(art, frame: nil)
        #expect(tone.style == .darkContent)
        tone.setPageLight(false)
        #expect(!tone.windowShown)
    }

    /// bug-087: under the tour a sliver of hero past the bar leaves the glyphs dark on cream; a real hero still lights them.
    @Test func tourIgnoresASliverOfArtButNotAHero() {
        let bar: CGFloat = 54
        let sliver = CGRect(x: 0, y: -200, width: 400, height: 200 + bar + 10)
        #expect(StatusBarTone.isLight(current: true, barBottom: bar, art: [sliver], coverUp: false))
        #expect(!StatusBarTone.isLight(current: true, barBottom: bar, art: [sliver], coverUp: false, tour: true))
        let hero = CGRect(x: 0, y: 0, width: 400, height: 300)
        #expect(StatusBarTone.isLight(current: false, barBottom: bar, art: [hero], coverUp: false, tour: true))
    }

    /// bug-273: the first two screens of a fresh install, Closed, light. The empty Library's dark card ends 100 pt from the edge, clear of the
    /// clock, and full-width art still counts.
    @Test @MainActor func artThatStopsShortOfTheGlyphsDoesNotWhitenThem() {
        let band = StatusBarTone.closedClockBand, minX = 466 - StatusBarTone.clockReach
        let emptyLibraryCard = CGRect(x: 16, y: 24, width: 350, height: 220)
        #expect(!StatusBarTone.isLight(current: true, barBottom: 2, art: [emptyLibraryCard], coverUp: false, clockMinX: minX, clockBand: band))
        #expect(!StatusBarTone.isLight(current: true, barBottom: 2, art: [emptyLibraryCard], coverUp: false, tour: true, clockMinX: minX, clockBand: band))
        let cover = CGRect(x: 0, y: 0, width: 466, height: 506)
        #expect(StatusBarTone.isLight(current: false, barBottom: 2, art: [cover], coverUp: false, clockMinX: minX, clockBand: band))
        #expect(!StatusBarTone.isLight(current: true, barBottom: 2, art: [cover], coverUp: false, sheetUp: true, clockMinX: minX, clockBand: band),
                "the picker's page over a full Library (Replay tour)")
    }

    /// bug-273: in Open portrait the bar is solid cream, so art scrolled behind it never counts. No other pose has one.
    @Test @MainActor func onlyOpenPortraitHasASolidBar() {
        #expect(StatusBarTone.hasSolidBar(pose: .flat, landscape: false))
        #expect(!StatusBarTone.hasSolidBar(pose: .flat, landscape: true))
        for pose in [Pose.closed, .book, .tabletop] { #expect(!StatusBarTone.hasSolidBar(pose: pose, landscape: false)) }
    }

    /// bug-273: a Closed portrait band that runs under the rail must cover the clock and the Wi-Fi ring, or stop at the rail.
    @Test @MainActor func aHeaderBandNeverEndsBetweenTheClockAndTheRing() {
        let top: CGFloat = 24   // CI cover: the band starts at 24
        for ax in [false, true] where PageArtBand.runsUnderRail(pose: .closed, landscape: false, ax: ax) {
            #expect(top + PageArtBand.height(pose: .closed, landscape: false, ax: ax) >= StatusBarTone.closedClockBand.upperBound + StatusBarTone.hysteresis)
        }
        #expect(!PageArtBand.runsUnderRail(pose: .closed, landscape: false, ax: true))
        #expect(PageArtBand.runsUnderRail(pose: .closed, landscape: false, ax: false))
        #expect(PageArtBand.runsUnderRail(pose: .closed, landscape: true, ax: true), "Closed landscape draws no clock")
    }

    /// The clock's side shade starts its tail at full strength, ends clear and never steps by more than a tenth, so no line shows on
    /// bright art.
    @Test func pocketShadeEasesOutWithNoEdge() {
        let alphas = StatusBarTone.pocketFade.map { Double(UIColor($0.color).cgColor.alpha) }
        #expect(alphas.first == 1)
        #expect(alphas.last == 0)
        #expect(zip(alphas, alphas.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 0.1 })
    }

    /// The shade is level behind the glyphs and strong enough there for the clock (4.5:1) on pure white art, then clears with no edge.
    @Test func pocketShadeHoldsTheClockOnWhiteArt() {
        let stops = StatusBarTone.pocketShade
        let alphas = stops.map { Double(UIColor($0.color).cgColor.alpha) }
        #expect(StatusBarTone.pocketLevelWidth >= 76, "the glyphs end 76 pt from the trailing edge")
        let level = zip(stops, alphas).filter { $0.0.location <= StatusBarTone.pocketLevelWidth / StatusBarTone.pocketShadeWidth + 0.001 }
        #expect(level.count == 2)
        for (_, alpha) in level {
            let linear = pow((1 - alpha + 0.055) / 1.055, 2.4)   // white art under black at `alpha`
            #expect(1.05 / (linear + 0.05) >= 4.5)
        }
        #expect(alphas.last == 0)
        #expect(zip(alphas, alphas.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 0.06 })
    }

    /// bug-147: on the Closed cover the clock sits 90 to 140 pt down, so a game page's header (41 to 171 pt) is under it, and the Library cover
    /// stops holding the glyphs light once its bottom passes the Wi-Fi, not once it has left the screen.
    @Test func closedClockBandFollowsTheGlyphsNotTheBar() {
        let band = StatusBarTone.closedClockBand
        let header = CGRect(x: 0, y: 41, width: 466, height: 130)
        let ciHeader = CGRect(x: 0, y: 24, width: 466, height: 130)   // the CI cover's game header: 24 to 154
        #expect(StatusBarTone.isLight(current: false, barBottom: 2, art: [ciHeader], coverUp: false, clockMinX: 356, clockBand: band))
        #expect(StatusBarTone.isLight(current: false, barBottom: 2, art: [header], coverUp: false, clockMinX: 356, clockBand: band))
        #expect(!StatusBarTone.isLight(current: false, barBottom: 2, art: [header], coverUp: false, clockMinX: 356))
        let cover = CGRect(x: 0, y: -300, width: 466, height: 300 + 130)   // bottom at 130, above the Wi-Fi's foot
        #expect(!StatusBarTone.isLight(current: true, barBottom: 2, art: [cover], coverUp: false, clockMinX: 356, clockBand: band))
        let higher = CGRect(x: 0, y: -300, width: 466, height: 300 + 150)
        #expect(StatusBarTone.isLight(current: true, barBottom: 2, art: [higher], coverUp: false, clockMinX: 356, clockBand: band))
        // art that ends above the clock (a 20 to 90 pt strip) is not under it
        let strip = CGRect(x: 0, y: 20, width: 466, height: 70)
        #expect(!StatusBarTone.isLight(current: false, barBottom: 2, art: [strip], coverUp: false, clockMinX: 356, clockBand: band))
    }
}
