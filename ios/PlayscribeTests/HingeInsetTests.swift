import Foundation
import Testing
import SwiftUI
@testable import Playscribe

/// The gap between the two pages is 48 pt (Terry, 30 Dec: "close it by about 50%"; it was 90): the 40 pt band plus 4 pt a side
/// (s-082-halve-gap-between-the-two-pages, G-4, R-7).
struct HingeInsetTests {
    private func ctx(_ pose: String) -> DuoContext {
        let size = CGSize(width: 951, height: 670)
        let fold = pose == "book" ? CGRect(x: 455.5, y: 0, width: 40, height: 669) : nil
        return DuoReader<EmptyView>.context(size: size, compact: false, division: fold, occlusions: [])
    }

    @Test("Book: the edge facing the hinge keeps 4 pt whatever the page's own inset, the edge facing the screen keeps its own")
    func bookFacingHinge() {
        let book = ctx("book")
        #expect(book.pose == .book)
        for base: CGFloat in [0, 16, 20, 32] {
            #expect(book.hingeInset(base, facingHinge: true) == 4)
            #expect(book.hingeInset(base, facingHinge: false) == base)
        }
    }

    @Test("Every other pose keeps the page's own inset")
    func otherPoses() {
        let flat = ctx("flat")
        #expect(flat.hingeInset(16, facingHinge: true) == 16)
        #expect(flat.hingeInset(20, facingHinge: true) == 20)
    }

    @Test("The pages are 48 pt apart and both stay clear of the band")
    func pagesAre48Apart() throws {
        let book = ctx("book")
        let band = try #require(book.division)
        // The panes meet the band exactly; the page's own padding sits inside them.
        let left = band.minX - book.hingeInset(16, facingHinge: true), right = band.maxX + book.hingeInset(20, facingHinge: true)
        #expect(left == 451.5)
        #expect(right == 499.5)
        #expect(left < band.minX && right > band.maxX)
    }

    @Test("Open's right-page panel starts where Book's does, measured from the window's centre")
    func openPanelStartsWhereBooksDoes() throws {
        let band = try #require(ctx("book").division)
        #expect(951.0 / 2 + 24 == band.maxX + DuoContext.hingeGap)
    }

    @Test("Iris's stop rule: the wider pages fit the same number of Library tiles in a row")
    func sameTilesInARow() {
        // Left and right page widths between their margins, before (25 or 24 a side) and now, with no rail inset.
        for (before, now) in [(415.5, 435.5), (331.5, 351.5)] as [(CGFloat, CGFloat)] {
            #expect(LibraryShelf.pageFit(width: now).count == LibraryShelf.pageFit(width: before).count)
        }
    }
}
