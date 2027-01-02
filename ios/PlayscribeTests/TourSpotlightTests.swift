import SwiftUI
import Testing
@testable import Playscribe

/// The tour's lit parts, the line between them and where the card goes (Iris, tour-082 spec).
struct TourSpotlightTests {
    private let window = CGSize(width: 950, height: 678)
    private let hinge = CGRect(x: 455, y: 0, width: 40, height: 678)

    @Test("A lit part has 8 pt around it and stays inside the window")
    func litPart() {
        #expect(TourSpotLayout.lit(CGRect(x: 40, y: 100, width: 200, height: 60), in: window) == CGRect(x: 32, y: 92, width: 216, height: 76))
        let edge = TourSpotLayout.lit(CGRect(x: 0, y: 0, width: 300, height: 60), in: window)
        #expect(edge?.minX == 2 && edge?.minY == 2)
        #expect(TourSpotLayout.lit(CGRect(x: 2000, y: 0, width: 30, height: 30), in: window) == nil)
    }

    @Test("The page is lit from the name to the last whole block, 12 pt clear of the card")
    func pageEndsOnAWholeBlock() throws {
        let name = CGRect(x: 520, y: 60, width: 300, height: 48)
        let blocks = [CGRect(x: 520, y: 60, width: 380, height: 48), CGRect(x: 520, y: 120, width: 380, height: 60),
                      CGRect(x: 520, y: 194, width: 200, height: 20), CGRect(x: 520, y: 228, width: 380, height: 200)]
        let r = try #require(TourSpotLayout.page(name: name, blocks: blocks, cardTop: 400, in: window))
        #expect(r == CGRect(x: 512, y: 52, width: 396, height: 170))   // the 200 pt block would run under the card
        #expect(r.maxY <= 400 - 12)
    }

    @Test("A close block below is never cut by the lit part's edge")
    func pageStopsAboveTheNextBlock() throws {
        let name = CGRect(x: 20, y: 60, width: 300, height: 40)
        let next = CGRect(x: 20, y: 106, width: 300, height: 400)
        let r = try #require(TourSpotLayout.page(name: name, blocks: [name, next], cardTop: 300, in: window))
        #expect(r.maxY == 104)
    }

    @Test("With no room under the name, the name alone is lit")
    func nameAlone() throws {
        let name = CGRect(x: 20, y: 200, width: 300, height: 90)
        let r = try #require(TourSpotLayout.page(name: name, blocks: [CGRect(x: 20, y: 304, width: 300, height: 60)], cardTop: 320, in: window))
        #expect(r == CGRect(x: 12, y: 192, width: 316, height: 106))
    }

    @Test("The line's upright part is on the list's side, 8 pt or more clear of the hinge, and ends at the name", arguments: [false, true])
    func link(swapped: Bool) {
        let row = CGRect(x: swapped ? 512 : 8, y: 380, width: 430, height: 90)
        let page = CGRect(x: swapped ? 8 : 512, y: 52, width: 430, height: 300)
        let name = page.insetBy(dx: 8, dy: 8).divided(atDistance: 48, from: .minYEdge).slice
        let p = TourSpotLayout.link(row: row, page: page, name: name, division: hinge)
        #expect(p.count == 4)
        #expect(p.first == CGPoint(x: swapped ? row.minX : row.maxX, y: row.midY))
        #expect(p.last == CGPoint(x: swapped ? page.maxX : page.minX, y: 82))
        #expect(p[1].x == p[2].x)
        #expect(swapped ? p[1].x - 1 >= hinge.maxX + 8 : p[1].x + 1 <= hinge.minX - 8)
        #expect(swapped ? p[1].x < row.minX : p[1].x > row.maxX)
    }

    @Test("A smaller gap still gets a line between the row and the hinge")
    func linkInASmallGap() {
        let row = CGRect(x: 8, y: 380, width: 441, height: 90)   // 6 pt from the hinge
        let p = TourSpotLayout.link(row: row, page: CGRect(x: 500, y: 52, width: 400, height: 300),
                                    name: CGRect(x: 508, y: 60, width: 300, height: 48), division: hinge)
        #expect(p[1].x > row.maxX && p[1].x < hinge.minX)
    }

    @Test("A row level with the name gets a straight line")
    func linkStraight() {
        let p = TourSpotLayout.link(row: CGRect(x: 8, y: 50, width: 430, height: 90), page: CGRect(x: 512, y: 52, width: 430, height: 300),
                                    name: CGRect(x: 520, y: 60, width: 300, height: 48), division: hinge)
        #expect(p == [CGPoint(x: 438, y: 82), CGPoint(x: 512, y: 82)])
    }

    @Test("Tabletop: the card sits directly above the lit row, below the fold, else under the row")
    func tabletopCard() {
        let card = CGRect(x: 16, y: 600, width: 500, height: 170)
        let above = TourSpotLayout.tabletopCard(card, above: CGRect(x: 8, y: 640, width: 500, height: 100), foldBottom: 414, bottom: 820)
        #expect(above.maxY == 628 && above.minY >= 426)
        let under = TourSpotLayout.tabletopCard(card, above: CGRect(x: 8, y: 470, width: 500, height: 100), foldBottom: 414, bottom: 820)
        #expect(under.minY == 582)
        #expect(TourSpotLayout.tabletopCard(card, above: nil, foldBottom: 414, bottom: 820) == card)
    }

    @Test("A part scrolls only as far as it needs to be whole; a tall one shows its top")
    func place() {
        #expect(TourSpotLayout.place(CGRect(x: 0, y: 200, width: 10, height: 80), top: 84, bottom: 600) == 0)
        #expect(TourSpotLayout.place(CGRect(x: 0, y: 560, width: 10, height: 80), top: 84, bottom: 600) == 40)
        // A page whose part is near its top stays at its top; a part taller than the room keeps its own top in view.
        #expect(TourSpotLayout.place(CGRect(x: 0, y: 40, width: 10, height: 80), top: 84, bottom: 600) == 0)
        #expect(TourSpotLayout.place(CGRect(x: 0, y: 200, width: 10, height: 700), top: 84, bottom: 600) == 116)
    }

    @Test("The fade covers past its frame and leaves only the lit parts open")
    func fadeShape() {
        let path = TourFadeShape(holes: [CGRect(x: 100, y: 100, width: 200, height: 100)]).path(in: CGRect(origin: .zero, size: window))
        #expect(!path.contains(CGPoint(x: 200, y: 150), eoFill: true))
        #expect(path.contains(CGPoint(x: 50, y: 50), eoFill: true))
        #expect(path.contains(CGPoint(x: -60, y: 300), eoFill: true))
    }

    @Test("The fade leaves with no lit part: whole from the first moment, then gone")
    func fadeLeaves() {
        let showing = TourFadeLeaves.opacity(gone: 0)
        #expect(showing.lit == 1 && showing.plain == 0)
        let leaving = TourFadeLeaves.opacity(gone: 0.25)
        #expect(leaving.lit == 0 && leaving.plain == 0.75)
        let left = TourFadeLeaves.opacity(gone: 1)
        #expect(left.lit == 0 && left.plain == 0)
    }
}
