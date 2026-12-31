import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-274 (Iris): at the largest text a date broke between its parts ("Out on PS5 since 3 / Sep 2026").
/// bug-271 (Iris): the release heading was smaller than the lines under it.
@MainActor
@Suite(.serialized)
struct DateTextTests {
    @Test func findsTheDatesTheAppWrites() {
        #expect(DateText.dates(in: "Out on PS5 since 3 Sep 2026") == ["3 Sep 2026"])
        #expect(DateText.dates(in: "Free update 20 Nov 2026") == ["20 Nov 2026"])
        #expect(DateText.dates(in: "3 PS5 updates since 14 Aug 2026") == ["14 Aug 2026"])
        #expect(DateText.dates(in: "Last update 5 Nov") == ["5 Nov"])
        #expect(DateText.dates(in: "Plays on PS5 since Mar 2021") == ["Mar 2021"])
        #expect(DateText.dates(in: "Claim by 1 December") == ["1 December"])
        #expect(DateText.dates(in: "Checked 12 min ago").isEmpty)
        #expect(DateText.dates(in: "3 Marvel games and 2 decks").isEmpty, "a word that only starts like a month is no date")
        #expect(DateText.binding("Out on PS5 since 3 Sep 2026") == "Out on PS5 since 3\u{00A0}Sep\u{00A0}2026")
    }

    private static func height<V: View>(_ v: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: v.font(PlayscribeFont.subheadline).environment(\.dynamicTypeSize, .accessibility5))
            .sizeThatFits(in: CGSize(width: width, height: 4000)).height
    }
    private static func oneLine(_ s: String) -> CGFloat {
        UIHostingController(rootView: Text(verbatim: s).font(PlayscribeFont.subheadline).fixedSize().environment(\.dynamicTypeSize, .accessibility5))
            .sizeThatFits(in: CGSize(width: 4000, height: 4000)).width
    }

    /// In a column as wide as the date, the plain line is "On 3 Sep / 2026 too"; this one is "On / 3 Sep 2026 / too". Narrower than the date it is
    /// the plain line again.
    @Test func theDateDropsWholeAndANarrowColumnStillWrapsByWords() {
        let bound = "3\u{00A0}Sep\u{00A0}2026", line = "On 3 Sep 2026 too"
        let width = Self.oneLine(bound) + 4
        let whole = Self.height(Text(verbatim: "On\n" + bound + "\ntoo"), width: width)
        #expect(Self.height(Text(verbatim: line), width: width) < whole - 10, "SETUP: the plain line must break inside the date")
        #expect(abs(Self.height(DateText(line), width: width) - whole) < 1)
        let narrow = Self.oneLine(bound) - 8
        #expect(abs(Self.height(DateText("3 Sep 2026"), width: narrow) - Self.height(Text(verbatim: "3 Sep 2026"), width: narrow)) < 1)
        // One line where all of it fits: the hidden children add no size.
        #expect(abs(Self.height(DateText(line), width: 4000) - Self.height(Text(verbatim: "Ag"), width: 4000)) < 1)
    }

    /// bug-271: the heading and the lines under it share one cap, and at every size up to it the heading's type is the larger.
    @Test func theReleaseHeadingIsNeverSmallerThanTheLinesUnderIt() throws {
        for c in [UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge, .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge] {
            let t = UITraitCollection(preferredContentSizeCategory: c)
            let heading = UIFontMetrics(forTextStyle: .title3).scaledValue(for: 20, compatibleWith: t)
            let line = UIFontMetrics(forTextStyle: .subheadline).scaledValue(for: 15, compatibleWith: t)
            #expect(heading >= line, "\(c.rawValue): \(heading) under \(line)")
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe/UI/GameBookParts.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let page = try #require(src.range(of: "struct NoNotesPage"))
        let body = String(src[page.lowerBound...].prefix(2200))
        let block = try #require(body.range(of: "NoUpdatesLine(gameID: game.id)\n            }\n            .dynamicTypeSize(...DynamicTypeSize.accessibility3)"), "one cap for the whole block")
        #expect(!body[..<block.lowerBound].contains(".dynamicTypeSize("), "the heading has no cap of its own")
    }
}
