import Testing
@testable import Playscribe

/// bug-223: the Add sheet's re-ask after a fold. Focus counts as held only with the keyboard drawn; a field left first responder with no
/// keyboard is let go and asked again, at most twice per re-ask, and never once the person has typed (a hardware keyboard draws little
/// or none, so "focused, height 0" while typing must stay held).
@MainActor struct AddFocusStepTests {
    typealias Sheet = AddGameSheet

    @Test func focusedWithTheKeyboardDrawnIsHeld() {
        #expect(Sheet.focusStep(focused: true, firstResponder: true, keyboardShown: true, typedRecently: false, letGos: 0) == .held)
    }

    @Test func focusedHeightZeroIsLetGoUpToTheCap() {
        #expect(Sheet.focusStep(focused: true, firstResponder: true, keyboardShown: false, typedRecently: false, letGos: 0) == .letGoAndAsk)
        #expect(Sheet.focusStep(focused: true, firstResponder: true, keyboardShown: false, typedRecently: false, letGos: 1) == .letGoAndAsk)
        #expect(Sheet.focusStep(focused: true, firstResponder: true, keyboardShown: false, typedRecently: false, letGos: Sheet.letGoCap) == .held)
    }

    @Test func focusedHeightZeroWhileTypingIsNeverLetGo() {
        for n in 0...Sheet.letGoCap {
            #expect(Sheet.focusStep(focused: true, firstResponder: true, keyboardShown: false, typedRecently: true, letGos: n) == .held)
        }
    }

    @Test func noFirstResponderAsksAgain() {
        #expect(Sheet.focusStep(focused: true, firstResponder: false, keyboardShown: false, typedRecently: false, letGos: 0) == .ask)
        #expect(Sheet.focusStep(focused: false, firstResponder: false, keyboardShown: true, typedRecently: false, letGos: 0) == .ask)
    }

    @Test func anotherFieldHoldingTheKeyboardIsNotHeldForThisOne() {
        #expect(Sheet.focusStep(focused: false, firstResponder: true, keyboardShown: true, typedRecently: false, letGos: 0) == .ask)
    }
}
