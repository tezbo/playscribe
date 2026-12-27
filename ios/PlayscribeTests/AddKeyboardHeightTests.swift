import Testing
import CoreGraphics
@testable import Playscribe

/// bug-230: Tabletop has no text field (#973), so the Add sheet never keeps a keyboard height there, whatever the pose before the fold
/// had up. A leftover height hid the Add bar with a game picked. Elsewhere the height follows the keyboard as before.
@MainActor struct AddKeyboardHeightTests {
    typealias Sheet = AddGameSheet

    @Test func tabletopNeverKeepsAHeight() {
        for event in [Sheet.KeyboardEvent.willShow, .didShow, .changeFrame] {
            #expect(Sheet.keyboardHeight(after: event, end: 265, current: 0, pose: .tabletop) == 0)
            #expect(Sheet.keyboardHeight(after: event, end: 265, current: 265, pose: .tabletop) == 0)
        }
    }

    @Test func otherPosesFollowTheKeyboard() {
        for pose in [Pose.closed, .book, .flat] {
            #expect(Sheet.keyboardHeight(after: .willShow, end: 304, current: 0, pose: pose) == 304)
            // A sheet built after the show picks it up from didShow, but didShow never overrides a height already set.
            #expect(Sheet.keyboardHeight(after: .didShow, end: 304, current: 0, pose: pose) == 304)
            #expect(Sheet.keyboardHeight(after: .didShow, end: 350, current: 304, pose: pose) == 304)
            // Frame changes follow while up, a zero-height frame is down, and a frame change never raises a keyboard that is down.
            #expect(Sheet.keyboardHeight(after: .changeFrame, end: 230, current: 304, pose: pose) == 230)
            #expect(Sheet.keyboardHeight(after: .changeFrame, end: 0, current: 304, pose: pose) == 0)
            #expect(Sheet.keyboardHeight(after: .changeFrame, end: 304, current: 0, pose: pose) == 0)
        }
    }
}
