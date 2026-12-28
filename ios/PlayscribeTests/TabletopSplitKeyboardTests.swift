import SwiftUI
import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose3 on cba0f9a): a stale system keyboard inset after Close (live 605 of 835, no keyboard drawn) set the
/// Library's Tabletop split side by side. The split ignores the keyboard's bottom edge unless the Library's search field is in use.
struct TabletopSplitKeyboardTests {
    @Test func theSplitIgnoresAKeyboardItDidNotAskFor() {
        #expect(AppModel.splitKeyboardEdges(fieldFocused: false) == .bottom)
    }

    @Test func libraryTypingStillMakesRoomForTheKeyboard() {
        #expect(AppModel.splitKeyboardEdges(fieldFocused: true).isEmpty)
    }
}
