import SwiftUI
import Testing
@testable import Playscribe

/// bug-304 (Quinn): with five cards and more waiting, the last dot never touches "+7 more updates" in any pose.
@MainActor struct DotsAndMoreTests {
    private static func place(row: CGFloat, count: Int, link: CGFloat) -> DotsAndMore.Place {
        DotsAndMore.place(row: row, dots: PageEdge.dotsWidth(count: count), link: link)
    }

    @Test func fiveDotsAtMostSetTheWidth() {
        #expect(PageEdge.dotsWidth(count: 2) == 22)
        #expect(PageEdge.dotsWidth(count: 5) == 70 && PageEdge.dotsWidth(count: 12) == 70)
    }

    /// A page of Book is about 330 pt wide and the link about 136: centred, the dots ended where "+7" began.
    @Test func centredWhereThereIsRoomElseLeadingElseTheLinkDrops() {
        #expect(Self.place(row: 520, count: 5, link: 140) == .centred)
        #expect(Self.place(row: 330, count: 5, link: 136) == .leading)
        #expect(Self.place(row: 330, count: 5, link: 244) == .leading, "16 pt clear")
        #expect(Self.place(row: 330, count: 5, link: 245) == .stacked, "15 pt clear")
    }

    /// The row as it lays out: 44 pt while the two share it, taller by the link when the link drops.
    @Test(arguments: [(CGFloat(136), CGFloat(44)), (CGFloat(280), CGFloat(88))]) func theRowGrowsOnlyWhenTheLinkDrops(link: CGFloat, height: CGFloat) throws {
        let cards = Array(FoldHost.demoModel().latestDeck.prefix(5))
        try #require(cards.count > 1)
        let row = DotsAndMore(dots: PageEdge.dotsWidth(count: 5)) {
            PageEdge(cards: cards, current: cards.first?.id) { _ in }
            Color.clear.frame(width: link, height: 44)
        }.frame(width: 330)
        #expect(UIHostingController(rootView: row).sizeThatFits(in: CGSize(width: 330, height: 400)) == CGSize(width: 330, height: height))
    }
}
