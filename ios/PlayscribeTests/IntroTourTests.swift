import CoreGraphics
import SwiftUI
import Testing
@testable import Playscribe

/// 6b intro tour (handoff/0.6.0-intro-tour.md): copy, step order and where the card goes in each pose.
@MainActor
struct IntroTourTests {
    @Test func twoStepsInOrderWithTheSpecCopy() {
        // Nadia, #703: the spoiler tip is not part of the tour.
        #expect(TourStep.allCases.map(\.title) == ["Open a game", "Everything new"])
        #expect(TourStep.openGame.counter == "1 of 2")
        #expect(TourStep.openGame.primary == "Next")
        #expect(TourStep.updates.primary == "Done")
        #expect(TourStep.updates.next == nil)
        #expect(TourStep.openGame.body(emptyLibrary: true).hasSuffix("Opening it does not add it to your Library."))
        #expect(TourStep.openGame.body(emptyLibrary: true, hasGame: false) == "Each game has its own page of updates.")
        #expect(TourStep.updates.body(emptyLibrary: true).hasSuffix("Add games and they appear here."))
        #expect(TourStep.openGame.announcement(emptyLibrary: false)
                == "Tour, step 1 of 2. Open a game. Tap a game to read its newest update.")
        #expect(TourStep.openGame.title(onGamePage: true) == "A game’s page" && TourStep.openGame.title(onGamePage: false) == "Open a game")
        #expect(TourStep.openGame.spokenTitle(counts: true, onGamePage: true) == "Tour, step 1 of 2. A game’s page")
        #expect(TourStep.updates.title(onGamePage: true) == "Everything new")
        // "This game" only while the ring is on one.
        #expect(TourStep.openGame.body(emptyLibrary: false, pointed: true) == "Tap this game to read its newest update.")
        #expect(TourStep.openGame.body(emptyLibrary: false, pointed: false) == "Tap a game to read its newest update.")
        #expect(TourStep.openGame.body(emptyLibrary: true, pointed: false)
                == "Tap a game to read its newest update. Opening it does not add it to your Library.")
        // V-3 and copy rules: no source names, no ellipsis, no dot separators.
        for s in TourStep.allCases {
            for text in [s.title, s.body(emptyLibrary: true), s.body(emptyLibrary: false)] {
                #expect(!text.unicodeScalars.contains { $0.value == 0x2026 || $0.value == 0xB7 })
            }
        }
    }

    @Test func theFirstCandidateOnScreenIsTheTarget() {
        let size = CGSize(width: 466, height: 678)
        let tiles = [CGRect(x: 130, y: 300, width: 100, height: 133), CGRect(x: 16, y: 300, width: 100, height: 133),
                     CGRect(x: 16, y: -200, width: 100, height: 133)]
        #expect(TourLayout.target(tiles, container: size, pose: .closed, division: nil)?.minX == 16)
        #expect(TourLayout.target(tiles, container: size, pose: .closed, division: nil)?.minY == 300)
        // Tabletop: nothing above the fold is pointed at.
        let fold = CGRect(x: 0, y: 374, width: 466, height: 40)
        #expect(TourLayout.target(tiles, container: size, pose: .tabletop, division: fold) == nil)
        #expect(TourLayout.target([CGRect(x: 16, y: 450, width: 44, height: 44)], container: size, pose: .tabletop, division: fold) != nil)
        // A tile whose labels run past the bottom edge is still pointed at (Open portrait, c73186d2); one barely showing is not.
        #expect(TourLayout.target([CGRect(x: 16, y: 600, width: 147, height: 243)], container: size, pose: .closed, division: nil) != nil)
        #expect(TourLayout.target([CGRect(x: 16, y: 660, width: 147, height: 243)], container: size, pose: .closed, division: nil) == nil)
    }

    @Test func tabletopCardSitsInTheLowerHalfClearOfTheRail() {
        let size = CGSize(width: 951, height: 678), fold = CGRect(x: 0, y: 374, width: 951, height: 40)
        let card = TourLayout.card(size: CGSize(width: 0, height: 150), target: nil, container: size, pose: .tabletop, division: fold,
                                   safeArea: EdgeInsets(), landscape: true, railWidth: 56)
        #expect(card.minY >= fold.maxY)
        #expect(card.maxY <= size.height)
        #expect(card.maxX <= size.width - 56)
        #expect(card.minX >= 16)
    }

    @Test func stepTwoSaysWhereItsTabIs() {
        #expect(TourStep.updates.place(bottomBar: true) == "Updates is in the bottom bar.")
        #expect(TourStep.updates.place(bottomBar: false) == "Updates is in the sidebar.")
        #expect(TourStep.openGame.place(bottomBar: true) == nil)
        #expect(TourStep.updates.announcement(emptyLibrary: false, bottomBar: false).hasSuffix("newest first. Updates is in the sidebar."))
    }

    /// bug-081: the words follow where the tabs are drawn in each pose. Bottom bar only in Open portrait; Closed portrait (a side bar
    /// on the outer display) used to say "bottom bar".
    @Test("Step 2 names the bar by pose", arguments: [
        (Pose.closed, false, false), (Pose.closed, true, false), (Pose.book, true, false),
        (Pose.flat, true, false), (Pose.flat, false, true), (Pose.tabletop, false, false), (Pose.tabletop, true, false)])
    func barByPose(pose: Pose, landscape: Bool, bottom: Bool) {
        #expect(TourLayout.tabsAtBottom(pose: pose, landscape: landscape) == bottom)
    }

    /// bug-081: measured, not named. A bar that adds 83 pt to the bottom inset is a bottom bar; one that adds none is at the side, in
    /// any pose. Until the Library has measured, the pose decides.
    @Test func theBarIsReadFromTheInsetsWhenThereAreSome() {
        let along = TabBarInsets(bottom: 83, leading: 0, trailing: 0), side = TabBarInsets(bottom: 0, leading: 0, trailing: 84)
        #expect(TourLayout.tabsAtBottom(measured: along, screenBottom: 0, pose: .closed, landscape: false))
        #expect(TourLayout.tabsAtBottom(measured: along, screenBottom: 34, pose: .flat, landscape: false))
        #expect(!TourLayout.tabsAtBottom(measured: side, screenBottom: 0, pose: .flat, landscape: false))
        #expect(!TourLayout.tabsAtBottom(measured: TabBarInsets(bottom: 34, leading: 0, trailing: 0), screenBottom: 34, pose: .closed, landscape: false))
        #expect(TourLayout.tabsAtBottom(measured: nil, screenBottom: 0, pose: .flat, landscape: false))
        #expect(!TourLayout.tabsAtBottom(measured: nil, screenBottom: 0, pose: .closed, landscape: false))
    }

    /// Nadia and Iris, #703: AX3 and above is a plain card, no ring; below that the tour is unchanged.
    @Test func largeTextStartsAtAX3() {
        #expect(!TourLayout.isLarge(.large) && !TourLayout.isLarge(.accessibility1) && !TourLayout.isLarge(.accessibility2))
        #expect(TourLayout.isLarge(.accessibility3) && TourLayout.isLarge(.accessibility5))
    }

    @Test func largeCardIsFullWidthAndDockedLow() {
        let size = CGSize(width: 466, height: 678)
        let r = TourLayout.card(size: CGSize(width: 0, height: 360), target: nil, container: size, pose: .closed, division: nil,
                                safeArea: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0), landscape: false, railWidth: 0, wide: true)
        #expect(r.minX == 16 && r.maxX == size.width - 16, "\(r)")
        #expect(r.maxY <= size.height - 96, "\(r)")
    }

    /// bug-339 (Iris, Closed upright at AX5): with the tabs down the side no room is kept for a bottom bar, so the card sits lower and clear
    /// of the update's name.
    @Test func withSideTabsTheLargeCardGoesToTheBottom() {
        let size = CGSize(width: 466, height: 678)
        let r = TourLayout.card(size: CGSize(width: 0, height: 247), target: nil, container: size, pose: .closed, division: nil,
                                safeArea: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0), landscape: false, railWidth: 0, wide: true, sideTabs: true)
        #expect(r.maxY == size.height - 34 - TourLayout.margin, "\(r)")
        #expect(r.minY >= 274 + 12, "the name ends at 274 in the still: \(r)")
    }

    @Test func tabletopCardNeverCoversItsTarget() {
        let size = CGSize(width: 951, height: 678), fold = CGRect(x: 0, y: 374, width: 951, height: 40)
        for tile in [CGRect(x: 16, y: 430, width: 100, height: 60), CGRect(x: 16, y: 560, width: 100, height: 100),
                     CGRect(x: 16, y: 420, width: 100, height: 240)] {
            let card = TourLayout.card(size: CGSize(width: 0, height: 100), target: tile, container: size, pose: .tabletop, division: fold,
                                       safeArea: EdgeInsets(), landscape: true, railWidth: 56)
            #expect(!card.intersects(tile))
            #expect(card.minY >= fold.maxY && card.maxY <= size.height && card.maxX <= size.width - 56)
        }
    }

    @Test func axLandscapeCardGoesWideButStaysOffTheSideTabBar() {
        let size = CGSize(width: 678, height: 466), lane = CGRect(x: 90, y: 0, width: 588, height: 466)
        let r = TourLayout.card(size: CGSize(width: 0, height: 400), target: nil, container: size, pose: .closed, division: nil,
                                safeArea: EdgeInsets(), landscape: true, railWidth: 0, wide: true, lane: lane)
        #expect(r.width >= TourLayout.wideFrom, "\(r)")
        #expect(r.minX >= lane.minX + 16 && r.maxX <= lane.maxX - 16, "\(r)")
        let narrow = TourLayout.card(size: CGSize(width: 0, height: 150), target: nil, container: size, pose: .closed, division: nil,
                                     safeArea: EdgeInsets(), landscape: true, railWidth: 0)
        #expect(narrow.width == TourLayout.maxWidth)
    }

    @Test func bookCardStaysOnTheTargetsPage() {
        let size = CGSize(width: 951, height: 678), fold = CGRect(x: 455.5, y: 0, width: 40, height: 678)
        let right = CGRect(x: 600, y: 100, width: 200, height: 44)
        let r = TourLayout.card(size: CGSize(width: 0, height: 140), target: right, container: size, pose: .book, division: fold,
                                safeArea: EdgeInsets(), landscape: true, railWidth: 0)
        #expect(r.minX >= fold.maxX + DuoContext.hingeGap)
        #expect(r.width <= 320)
        let left = CGRect(x: 40, y: 100, width: 100, height: 133)
        let l = TourLayout.card(size: CGSize(width: 0, height: 140), target: left, container: size, pose: .book, division: fold,
                                safeArea: EdgeInsets(), landscape: true, railWidth: 0)
        #expect(l.maxX <= fold.minX - DuoContext.hingeGap)
    }

    @Test func cardGoesBelowTheTargetThenAboveThenTop() {
        let size = CGSize(width: 466, height: 678), card = CGSize(width: 0, height: 150)
        let high = TourLayout.card(size: card, target: CGRect(x: 16, y: 120, width: 100, height: 133), container: size, pose: .closed,
                                   division: nil, safeArea: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0), landscape: false, railWidth: 0)
        #expect(high.minY == CGFloat(120 + 133) + TourLayout.gap, "\(high)")
        let low = TourLayout.card(size: card, target: CGRect(x: 16, y: 450, width: 100, height: 133), container: size, pose: .closed,
                                  division: nil, safeArea: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0), landscape: false, railWidth: 0)
        #expect(low.maxY == CGFloat(450) - TourLayout.gap, "\(low)")
        // The text-only card (no target) sits above the tab bar, never under it.
        let none = TourLayout.card(size: card, target: nil, container: size, pose: .closed, division: nil,
                                   safeArea: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0), landscape: false, railWidth: 0)
        #expect(none.maxY <= size.height - 96)
        #expect(none.minX >= 16 && none.maxX <= size.width - 16)
    }

    /// Iris on #703: at large text the card may take 80% of the screen, so the words are not cut on first view.
    @Test func largeCardMayTakeEightyPercent() {
        #expect(TourLayout.largeCardShare == 0.8)
    }
}
