import CoreGraphics
import SwiftUI
import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose3 on cba0f9a and f3990e6): Close after a fold from Closed with Add open can leave a bottom inset the system
/// counts as keyboard, with no keyboard and nothing focused. In Tabletop the shell keeps the keyboard-free size and the splits ignore
/// the keyboard unless something that raises it is in use: Add's custom form or a focused field (Library search, the tour's pick screen).
struct TabletopKeyboardFreeTests {
    private let fold = CGRect(x: 0, y: 374, width: 669, height: 40)

    @Test("Close with the old inset still there: the shell keeps the keyboard-free size")
    func closeKeepsTheFullSize() {
        let live = DuoReader<EmptyView>.context(size: CGSize(width: 669, height: 605), compact: true, division: fold, occlusions: [])
            .withStableSize(CGSize(width: 669, height: 835))
        #expect(DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: false, fieldFocused: false))
        #expect(live.keyboardFreeInTabletop().size == CGSize(width: 669, height: 835))
        #expect(AppModel.splitKeyboardEdges(fieldFocused: false) == .bottom)
    }

    @Test("A focused Library or tour search: the keyboard shapes the shell and the splits")
    func aFocusedFieldKeepsTheLiveSize() {
        #expect(!DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: false, fieldFocused: true))
        #expect(AppModel.splitKeyboardEdges(fieldFocused: true).isEmpty)
    }

    @Test("Add's custom-game form: its fields still lift above a real keyboard")
    func theCustomFormKeepsTheLiveSize() {
        #expect(!DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: true, fieldFocused: false))
    }

    @Test("Add open in Tabletop (bug-247) is still keyboard-free")
    func addStillKeyboardFree() {
        #expect(DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: false, fieldFocused: false))
    }

    @Test("Other poses never take the keyboard-free size")
    func otherPoses() {
        for pose in [Pose.closed, .book, .flat] {
            #expect(!DuoContext.tabletopKeyboardFree(pose: pose, addCustomOpen: false, fieldFocused: false))
        }
    }
}
