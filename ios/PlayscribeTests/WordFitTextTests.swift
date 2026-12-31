import SwiftUI
import Testing
import UIKit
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

    /// The height a view takes in a column `width` wide at the largest text.
    @MainActor private static func height(_ view: some View, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view.environment(\.dynamicTypeSize, .accessibility5)).sizeThatFits(in: CGSize(width: width, height: 5000)).height
    }

    /// bug-285: "Dawnwalker’s" stays on one line in columns where plain text splits it, in both of the app's headline views, and in
    /// WholeWordText also when it is the first of several words.
    @MainActor @Test(arguments: [200, 240, 280] as [CGFloat]) func aLongWordIsNeverSplit(width: CGFloat) {
        let font = PlayscribeFont.title3.weight(.semibold), word = "Dawnwalker\u{2019}s"
        let line = Self.height(Text("Ag").font(font), width: width)
        #expect(Self.height(Text(word).font(font).fixedSize(horizontal: false, vertical: true), width: width) > line * 1.5, "SETUP: plain text splits it")
        #expect(Self.height(WordFitText(text: word, font: font), width: width) <= line + 1)
        #expect(Self.height(WholeWordText(text: word, font: font, lines: 4), width: width) <= line + 1)
        #expect(Self.height(WholeWordText(text: word + " timer is here to stay", font: font, lines: 4), width: width) <= line + 1)
    }

    /// The whole headline shows, with no line limit: ten times the words take many times the height.
    @MainActor @Test func aLongHeadlineIsNeverShortened() {
        let once = "The Blood of Dawnwalker\u{2019}s timer is here to stay"
        let one = Self.height(WordFitText(text: once, font: PlayscribeFont.title3), width: 294)
        let ten = Self.height(WordFitText(text: Array(repeating: once, count: 10).joined(separator: " "), font: PlayscribeFont.title3), width: 294)
        #expect(ten > one * 6, "\(one) \(ten)")
    }
}
