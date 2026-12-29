import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose3 on cba0f9a): Close after a fold from Closed with Add open left the system's keyboard inset behind, and
/// the Library's split arranged side by side. Add closing in Tabletop ends editing; Add open, or any other pose, never does, so typed
/// words and picks survive the fold (#1122, #1133).
struct TabletopEndEditingTests {
    @Test func addClosingInTabletopEndsEditing() {
        #expect(AppModel.endsEditingAfterAdd(pose: .tabletop, addWasOpen: true, addOpen: false))
    }

    @Test func addStillOpenInTabletopKeepsTheKeyboard() {
        #expect(!AppModel.endsEditingAfterAdd(pose: .tabletop, addWasOpen: true, addOpen: true))
        #expect(!AppModel.endsEditingAfterAdd(pose: .tabletop, addWasOpen: false, addOpen: true))
    }

    @Test func otherPosesNeverEndEditing() {
        for pose in [Pose.closed, .book, .flat] {
            #expect(!AppModel.endsEditingAfterAdd(pose: pose, addWasOpen: true, addOpen: false))
        }
    }
}
