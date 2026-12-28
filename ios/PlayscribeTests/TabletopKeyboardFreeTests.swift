import CoreGraphics
import SwiftUI
import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose on 5bf0533): Add open in Closed with a search typed, fold to Tabletop, Close. The tree went back to the
/// live size, which still carried the keyboard frame left from Closed (b=264), so the Library's split arranged side by side with its
/// controls above the fold. Tabletop keeps the keyboard-free size unless a field that raises the keyboard is in use.
struct TabletopKeyboardFreeTests {
    private let fold = CGRect(x: 0, y: 455, width: 669, height: 40)

    @Test("Close with the old keyboard frame still there: the tree keeps the keyboard-free size, taller than wide")
    func closeKeepsTheFullSize() {
        let live = DuoReader<EmptyView>.context(size: CGSize(width: 669, height: 571), compact: true, division: fold, occlusions: [])
            .withStableSize(CGSize(width: 669, height: 835))
        // After Close: Add shut, no custom form, no field focused.
        #expect(DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: false, fieldFocused: false))
        let root = live.keyboardFreeInTabletop()
        #expect(root.size == CGSize(width: 669, height: 835))
        #expect(root.size.height > root.size.width, "a box wider than tall is what set the split side by side")
    }

    @Test("Library search or the tour's pick-screen search focused in Tabletop: the keyboard shapes the tree")
    func aFocusedFieldKeepsTheLiveSize() {
        #expect(!DuoContext.tabletopKeyboardFree(pose: .tabletop, addCustomOpen: false, fieldFocused: true))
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
