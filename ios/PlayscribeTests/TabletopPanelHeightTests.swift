import SwiftUI
import Testing
@testable import Playscribe

/// bug-246 (Quinn, tabadd on c689dd1, 2 of 2 from Closed): after a fold from Closed with the keyboard up, the system kept a keyboard
/// frame and the Tabletop panel was sized from what it left (304 pt), so the Add bar floated about 205 pt up. The panel is sized from
/// the keyboard-free container height.
struct TabletopPanelHeightTests {
    private let fold = CGRect(x: 0, y: 374, width: 669, height: 40)

    private func ctx(size: CGSize, stable: CGSize) -> DuoContext {
        DuoReader<EmptyView>.context(size: size, compact: true, division: fold, occlusions: []).withStableSize(stable)
    }

    @Test("a keyboard frame left over from Closed does not shrink the Tabletop panel")
    func staleKeyboardFrame() {
        let full = CGSize(width: 669, height: 951)
        let c = ctx(size: CGSize(width: 669, height: 718), stable: full)
        #expect(c.fullHeight == 951)
        #expect(c.fullHeight - fold.maxY == 537, "the whole lower half")
    }

    @Test("no keyboard: the live size; a stale or other container's stable size is never used")
    func liveSizeWins() {
        #expect(ctx(size: CGSize(width: 669, height: 951), stable: CGSize(width: 669, height: 951)).fullHeight == 951)
        #expect(ctx(size: CGSize(width: 669, height: 951), stable: .zero).fullHeight == 951)
        // Measured on the Closed display before the fold: another container, so ignored.
        #expect(ctx(size: CGSize(width: 669, height: 718), stable: CGSize(width: 466, height: 678)).fullHeight == 718)
        // Smaller than the live size (stale after a resize): ignored.
        #expect(ctx(size: CGSize(width: 669, height: 951), stable: CGSize(width: 669, height: 900)).fullHeight == 951)
    }

    @Test("bug-247: in Tabletop the whole context takes the keyboard-free size; Book and Closed keep the live size")
    func rootKeyboardFree() {
        let c = ctx(size: CGSize(width: 669, height: 473), stable: CGSize(width: 669, height: 835)).keyboardFreeInTabletop()
        #expect(c.pose == .tabletop)
        #expect(c.size == CGSize(width: 669, height: 835))
        let book = DuoReader<EmptyView>.context(size: CGSize(width: 951, height: 405), compact: false,
                                                division: CGRect(x: 455, y: 0, width: 40, height: 405), occlusions: [])
            .withStableSize(CGSize(width: 951, height: 669)).keyboardFreeInTabletop()
        #expect(book.size.height == 405, "a keyboard in Book still shapes the page")
        let closed = DuoReader<EmptyView>.context(size: CGSize(width: 466, height: 374), compact: true, division: nil, occlusions: [])
            .withStableSize(CGSize(width: 466, height: 678)).keyboardFreeInTabletop()
        #expect(closed.size.height == 374)
    }
}
