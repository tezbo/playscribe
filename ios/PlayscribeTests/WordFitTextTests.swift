import SwiftUI
import Testing
@testable import Playscribe

/// bug-112: a word wider than the column steps the type size down until it fits, never below xxxLarge, and is never broken by letter.
struct WordFitTextTests {
    @Test func stepsRunFromTheCurrentSizeDownToXXXLarge() {
        let s = WordFitText.steps(from: .accessibility5)
        #expect(s.first == .accessibility5)
        #expect(s.last == .xxxLarge)
        #expect(s.count == 6)
        #expect(WordFitText.steps(from: .large) == [.large], "standard sizes never step down")
        #expect(WordFitText.steps(from: .xxxLarge) == [.xxxLarge])
    }

    @Test func pickTakesTheLargestSizeWhoseWidestWordFits() {
        let widest: [CGFloat] = [300, 260, 230, 200]
        #expect(SizeStepPicker.pick(widest: widest, available: 400) == 0, "fits at the current size: unchanged")
        #expect(SizeStepPicker.pick(widest: widest, available: 240) == 2)
        #expect(SizeStepPicker.pick(widest: widest, available: 100) == 3, "nothing fits: the floor, then the layout")
        #expect(SizeStepPicker.pick(widest: widest, available: nil) == 0, "unknown width: unchanged")
        #expect(SizeStepPicker.pick(widest: [], available: 100) == 0)
    }
}
