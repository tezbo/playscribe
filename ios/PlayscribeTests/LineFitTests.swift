import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-289: every line of a list of changes shares one size, the largest at which the list's widest word fits the column.
@MainActor @Suite(.serialized) struct LineFitTests {
    /// Real lines from the break page's still, each a different length.
    nonisolated static let changes = [
        "Performance optimizations across the whole of the open world",
        "Fixed a crash on launch",
        "Better loading times",
    ]
    nonisolated static let sizes: [UIContentSizeCategory] = [.accessibilityExtraLarge, .accessibilityExtraExtraExtraLarge]

    // MARK: The size

    @Test func standardSizesAreUntouched() {
        for size in [DynamicTypeSize.large, .xxxLarge] {
            #expect(LineFit(Self.changes, face: .body, from: size).size(in: 40) == nil)
        }
    }

    @Test func aWideColumnKeepsTheCurrentSizeAndANarrowOneStepsDown() throws {
        let fit = LineFit(Self.changes, face: .body, from: .accessibility5)
        #expect(fit.size(in: 0) == nil, "no width yet")
        #expect(fit.size(in: 2000) == .accessibility5)
        let narrow = try #require(fit.size(in: 260))
        #expect(narrow < .accessibility5 && narrow >= .xxxLarge)
        let i = try #require(fit.steps.firstIndex(of: narrow))
        #expect(fit.widest[i] <= 260 && fit.widest[i - 1] > 260, "the largest size that fits: \(fit.widest)")
    }

    @Test func theLongestWordOfAnyLineSetsTheSizeOfAll() {
        let short = LineFit(["Fixed a crash on launch"], face: .body, from: .accessibility5).size(in: 260)
        let all = LineFit(Self.changes, face: .body, from: .accessibility5).size(in: 260)
        #expect(short == .accessibility5)
        #expect(all != short, "one size per list, set by \u{201C}optimizations\u{201D}")
    }

    @Test func piecesEndWhereALineMayBreakAndAddressesAreLeftOut() {
        let pieces = Set(LineFit.candidates(["Quality-of-life and/or https://example.com/a-very-long-address"]))
        #expect(pieces == ["Quality-", "of-", "life", "and/", "or"])
    }

    // MARK: The check itself

    @Test func theCheckKnowsASplitFromAWrap() {
        let s = "New optimizations for co-op play"
        #expect(SplitWordCheck.splits(s, starts: [0, 4]).isEmpty, "a new line at a word")
        #expect(SplitWordCheck.splits(s, starts: [0, 25]).isEmpty, "after the hyphen")
        #expect(SplitWordCheck.splits(s, starts: [0, 4, 14]) == ["optimizati | ons"])
    }

    /// The renderer sees a real split: plain text at the largest size in Closed breaks a word wider than the screen.
    @Test(.timeLimit(.minutes(2))) func theCheckCatchesPlainTextThatSplits() async throws {
        let s = "Fixed counterintuitively named optimizations"
        let texts = try #require(await SplitWordCheck.lines(on: Text(s).font(PlayscribeFont.title).padding(16), pose: "closed",
                                                            type: .accessibilityExtraExtraExtraLarge, model: FoldHost.demoModel()))
        let drawn = texts.filter { $0.length == s.count }
        #expect(!drawn.isEmpty, "SETUP: the text was drawn; lengths \(texts.map(\.length))")
        #expect(drawn.contains { !SplitWordCheck.splits(s, starts: $0.starts).isEmpty }, "SETUP: plain text splits it: \(drawn)")
    }

    // MARK: The screens

    private static func release(_ notes: [NoteSection]) -> Release {
        let day = Date(timeIntervalSince1970: 1_796_000_000)
        return Release(id: "linefit", gameID: "dawnwalker", displayName: "Update 9", kind: .patch, kindBasis: .studio, announcedAt: day,
                       notes: notes, sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, verification: .official)],
                       keyChanges: changes)
    }

    @Test(.timeLimit(.minutes(2)), arguments: sizes) func theBreakPageSplitsNoWord(type: UIContentSizeCategory) async throws {
        let r = Self.release([NoteSection(title: "Fixes", items: Self.changes.map { NoteItem(text: $0) })])
        let since = Date(timeIntervalSince1970: 1_795_000_000), now = Date(timeIntervalSince1970: 1_796_100_000)
        let summary = ComebackSummary(releases: [r], since: since, now: now)
        #expect(summary.brings(lead: .fixes).first?.changes.count == 3, "SETUP: the page lists the changes")
        let page = ComebackView(gameID: "dawnwalker", content: ComebackContent(summary: summary, lead: .fixes), onJumpBackIn: {}, onStillOnBreak: {}, onAllNotes: {})
        let texts = try #require(await SplitWordCheck.lines(on: page, pose: "closed", type: type, model: FoldHost.demoModel()))
        SplitWordCheck.require(Self.changes, in: texts, "break page \(type.rawValue)")
    }

    @Test(.timeLimit(.minutes(2)), arguments: sizes) func anUpdatesNotesSplitNoWord(type: UIContentSizeCategory) async throws {
        let section = NoteSection(title: "Fixes", items: Self.changes.map { NoteItem(text: $0) })
        let m = FoldHost.demoModel()
        m.setExpanded("linefit", true)
        let view = ScrollView { NoteSectionView(release: Self.release([section]), section: section, key: "linefit", kindName: "Fixed").padding(16) }
        let texts = try #require(await SplitWordCheck.lines(on: view, pose: "closed", type: type, model: m))
        SplitWordCheck.require(Self.changes, in: texts, "update notes \(type.rawValue)")
    }

    /// bug-291: "+7 more updates" is whole in Book, on as many lines as it needs, and the deck is tall enough for them.
    @Test(.timeLimit(.minutes(2)), arguments: sizes) func theMoreUpdatesLinkIsWholeInAPageOfBook(type: UIContentSizeCategory) async throws {
        let m = FoldHost.demoModel()
        let deck = VStack(alignment: .leading, spacing: 14) {
            LatestUpdatesDeck(cards: Array(m.latestDeck.prefix(3)), compact: true, maxHeight: 240, moreCount: 7).frame(width: 330)
            Spacer()
        }
        let texts = try #require(await SplitWordCheck.lines(on: deck, pose: "book", type: type, model: m))
        SplitWordCheck.require(["+7 more updates"], in: texts, "deck in Book \(type.rawValue)")
    }
}
