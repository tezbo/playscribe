import Testing
import UIKit
@testable import Playscribe

/// bug-111: the share card's change lines and game name end on a whole word, then "…", never inside a word.
struct ShareCardWholeWordsTests {
    /// Every character is 10 pt wide, so a 100 pt line holds 9 characters after the 4% spare (96 pt).
    private func cut(_ text: String, lines: Int, width: CGFloat = 100) -> String {
        ShareText.wholeWords(text, lines: lines, width: width) { CGFloat($0.count) * 10 }
    }

    @Test func textThatFitsIsUnchanged() {
        #expect(cut("Fixes a crash", lines: 2) == "Fixes a crash")
    }

    @Test func overflowEndsOnAWholeWordWithEllipsis() {
        // Rows: "Fixes a" / "rare crash" would need a third row for "on load", so row 2 ends "…" on whole words.
        let out = cut("Fixes a rare crash on load", lines: 2)
        #expect(out.hasSuffix("…"))
        let kept = out.dropLast().split(separator: " ").map(String.init)
        let source = "Fixes a rare crash on load".split(separator: " ").map(String.init)
        #expect(Array(source.prefix(kept.count)) == kept, "only whole words from the start: \(out)")
    }

    @Test func everyRowFitsTheColumn() {
        let out = cut("Overencumbered horses now walk at their usual speed again", lines: 2)
        #expect(out.hasSuffix("…"))
        #expect(!out.contains("Overencumbere…"))
    }

    @Test func realFontKeepsTheCardsLongestLineToWholeWords() {
        let line = "Fixed an issue where the Overencumbered status could persist after dropping items from your saddlebags, horse inventory and camp stash"
        let out = ShareText.wholeWords(line, lines: 2, width: ShareCard.column, font: .systemFont(ofSize: 36))
        #expect(out.hasSuffix("…"))
        let last = String(out.dropLast()).split(separator: " ").last.map(String.init) ?? ""
        #expect(line.split(separator: " ").map(String.init).contains(last), "last kept word is whole: \(last)")
    }
}
