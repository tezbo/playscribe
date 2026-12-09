import SwiftUI
import Testing
@testable import Playscribe

/// bug-125 (Iris, 9 Dec): Open held upright reads as Book on the game page, split at a stand-in hinge band from the container;
/// Open portrait, Closed, Book and Tabletop are unchanged.
struct OpenTwoPageTests {
    private func open(_ w: CGFloat, _ h: CGFloat, trailing: CGFloat = 0) -> DuoContext {
        var c = DuoReader<EmptyView>.context(size: CGSize(width: w, height: h), compact: false, division: nil, occlusions: [])
        c.safeArea = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: trailing)
        return c
    }

    @Test("Open upright is two pages, split 40 pt around the window's centre, as Book")
    func uprightIsBook() {
        let c = open(867, 669, trailing: 84)
        #expect(c.pose == .flat)
        #expect(c.openTwoPage)
        #expect(!c.oneColumn)
        let g = c.gamePageContext()
        #expect(g.pose == .book)
        #expect(g.division == CGRect(x: 455.5, y: 0, width: 40, height: 669))
        #expect(!g.oneColumn)
        // Book's hinge keep-out applies to the page edges facing the band.
        #expect(g.hingeInset(16, facingHinge: true) == DuoContext.hingeGap)
    }

    @Test("Open portrait stays one column; the game page context is untouched there and in Closed, Book and Tabletop")
    func othersUnchanged() {
        let portrait = open(669, 951)
        #expect(!portrait.openTwoPage)
        #expect(portrait.oneColumn)
        #expect(portrait.gamePageContext() == portrait)
        let closed = DuoReader<EmptyView>.context(size: CGSize(width: 382, height: 678), compact: true, division: nil, occlusions: [])
        #expect(closed.oneColumn && closed.gamePageContext() == closed)
        let book = DuoReader<EmptyView>.context(size: CGSize(width: 867, height: 669), compact: false,
                                     division: CGRect(x: 455.5, y: 0, width: 40, height: 669), occlusions: [])
        #expect(book.pose == .book && !book.openTwoPage && book.gamePageContext() == book)
        let tabletop = DuoReader<EmptyView>.context(size: CGSize(width: 669, height: 951), compact: false,
                                         division: CGRect(x: 0, y: 455.5, width: 669, height: 40), occlusions: [])
        #expect(tabletop.pose == .tabletop && tabletop.gamePageContext() == tabletop)
    }

    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    /// AX5 Book after Open upright (stills at e4ddc15): the restored list jumped past the bar's anchor, the lazy list dropped it,
    /// and its stale place in the scroll view's space read the bar as at rest, so rows were cut under it with no fade. Both pages
    /// now measure the bar and its anchor in the list's own content space, where the anchor's place does not move.
    @Test(arguments: ["GameBookParts.swift", "GamePageColumn.swift"])
    func pinnedBarMeasuresInContentSpace(file: String) throws {
        let s = try source(file)
        #expect(s.contains(".coordinateSpace(.named(PinnedSectionHeader.contentSpace))"))
        #expect(s.contains("space: .named(PinnedSectionHeader.contentSpace))"))
        #expect(s.contains("$0.frame(in: .named(PinnedSectionHeader.contentSpace)).minY } action: { anchorY = $0 }"))
    }
}
