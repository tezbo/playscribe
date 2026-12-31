import Testing
import CoreGraphics
@testable import Playscribe

/// bug-158 (Jun's beta 4, Aiko 22; Iris, option A): the pill sits 8 pt above a card pinned at the bottom, never over its buttons.
struct PillLiftTests {
    let closed = CGRect(x: 0, y: 0, width: 466, height: 951)

    @Test("No pinned card: the pill keeps its place at the bottom edge")
    func noCard() {
        #expect(LowerMessages.lift(card: nil, area: closed, column: 16...450, bottomPadding: 16, messagesHeight: 44, foldMaxY: nil) == 0)
    }

    @Test("Closed: the pill's bottom lands 8 pt above the card's top")
    func closedLift() {
        let card = CGRect(x: 0, y: 760, width: 466, height: 191)
        let lift = LowerMessages.lift(card: card, area: closed, column: 16...450, bottomPadding: 16, messagesHeight: 44, foldMaxY: nil)
        // Pill bottom = 951 - 16 - lift = 752 = card top - 8.
        #expect(closed.maxY - 16 - lift == card.minY - 8)
    }

    @Test("A card beside the messages' column (another page) does not move the pill")
    func sideways() {
        let card = CGRect(x: 500, y: 760, width: 400, height: 191)
        #expect(LowerMessages.lift(card: card, area: closed, column: 16...450, bottomPadding: 16, messagesHeight: 44, foldMaxY: nil) == 0)
    }

    /// bug-284: the layer's bottom fed the lift and the lift fed the layer's height. The messages' own height, the bottom padding and
    /// the lift together never pass the layer's height, so nothing is left to feed.
    @Test("Messages taller than the room above a card never lift past the layer's top", arguments: [44, 125, 237, 900] as [CGFloat])
    func neverPastTheTop(height: CGFloat) {
        let area = CGRect(x: 0, y: 0, width: 466, height: 644)
        for top in stride(from: CGFloat(-200), through: 640, by: 20) {
            let card = CGRect(x: 0, y: top, width: 466, height: 400)
            let lift = LowerMessages.lift(card: card, area: area, column: 16...450, bottomPadding: 16, messagesHeight: height, foldMaxY: nil)
            #expect(lift >= 0)
            #expect(lift == 0 || height + 16 + lift <= area.height, "\(height) over a card at \(top): \(lift)")
        }
    }

    @Test("Tabletop: the lift stops 8 pt under the fold, so the pill never goes above it (G-4)")
    func tabletopFold() {
        let area = CGRect(x: 0, y: 0, width: 932, height: 951)
        // A tall card whose top is near the fold: no room above it, so the pill sits as high as the fold allows.
        let card = CGRect(x: 0, y: 520, width: 860, height: 431)
        let lift = LowerMessages.lift(card: card, area: area, column: 16...790, bottomPadding: 12, messagesHeight: 44, foldMaxY: 500)
        let pillTop = area.maxY - 12 - lift - 44
        #expect(pillTop == 508)
        // With room, it sits 8 pt above the card as in Closed.
        let short = CGRect(x: 0, y: 800, width: 860, height: 151)
        let lift2 = LowerMessages.lift(card: short, area: area, column: 16...790, bottomPadding: 12, messagesHeight: 44, foldMaxY: 500)
        #expect(area.maxY - 12 - lift2 == short.minY - 8)
    }
}
