import CoreGraphics
import Testing
@testable import Playscribe

/// The product owner's Duo (0.8.0 build 33, Open, Control's page): swiping back slid the right column off screen and re-wrapped the left
/// header ("Contr / ol"), because the two-page split measured its live edge while the page moved. SplitRest holds the resting edge.
struct SplitRestTests {
    private let open = SplitRest.Key(width: 900, height: 640, division: CGRect(x: 440, y: 0, width: 20, height: 640))

    @Test("A swipe back moves the page right: the split keeps its resting edge, so neither page changes width")
    func swipeBackHoldsTheEdge() {
        var rest = SplitRest.next(nil, live: 0, key: open)
        for x in stride(from: 0, through: 400, by: 50) { rest = SplitRest.next(rest, live: CGFloat(x), key: open) }
        #expect(rest.x == 0)
    }

    @Test("A cancelled swipe comes back to rest, still the same edge")
    func cancelledSwipe() {
        var rest = SplitRest.next(nil, live: 0, key: open)
        rest = SplitRest.next(rest, live: 180, key: open)
        rest = SplitRest.next(rest, live: 0, key: open)
        #expect(rest.x == 0)
    }

    @Test("A push slides in from the right: the edge settles where the page comes to rest")
    func pushSettles() {
        var rest = SplitRest.next(nil, live: 600, key: open)
        for x in [450, 200, 40, 0] { rest = SplitRest.next(rest, live: CGFloat(x), key: open) }
        #expect(rest.x == 0)
    }

    @Test("A page pushed on top slides this one left and back: the edge stays at rest, and never sticks at the negative one")
    func coveredPageKeepsItsEdge() {
        var rest = SplitRest.next(nil, live: 0, key: open)
        for x in [-60, -200, -280, -200, 0] {
            rest = SplitRest.next(rest, live: CGFloat(x), key: open)
            #expect(rest.x == 0, "live \(x)")
        }
    }

    @Test("A first layout left of the container (measured -475.5 while a page opens) counts as the container's edge")
    func firstLayoutOffTheLeft() {
        #expect(SplitRest.next(nil, live: -475.5, key: open).x == 0)
    }

    @Test("A pose change (new size or hinge) measures afresh, even to the right of the old edge")
    func poseChangeMeasuresAgain() {
        let rest = SplitRest.next(nil, live: 0, key: open)
        var turned = open
        turned.division = CGRect(x: 300, y: 0, width: 20, height: 640)
        #expect(SplitRest.next(rest, live: 84, key: turned).x == 84)
        var narrower = open
        narrower.width = 816
        #expect(SplitRest.next(rest, live: 84, key: narrower).x == 84)
    }
}
