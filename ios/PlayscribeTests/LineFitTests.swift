import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// The type size each probe was last drawn at.
@MainActor private final class SizeLog {
    var size: [String: DynamicTypeSize] = [:]
    func note(_ name: String, _ s: DynamicTypeSize) { size[name] = s }
}
private struct SizeProbe: View {
    var name: String
    var log: SizeLog
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let _ = log.note(name, type)
        Text(name)
    }
}

/// bug-289: every line of a list of changes shares one size, the largest at which the list's widest word fits the column.
@MainActor @Suite(.serialized) struct LineFitTests {
    /// Lines like the ones in the break page's still, each of a length nothing else on that page has ("Fixed a crash on launch" has the 23
    /// characters of "What this update brings", so the check read the heading's wrap as a split).
    nonisolated static let changes = [
        "Performance optimizations across the whole of the open world",
        "Fixed a crash on launch after a long rest",
        "Better loading times in every region",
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

    /// Quinn on #1204: a word with fewer letters can be the wider one, however many longer words the list holds.
    @Test func aShortWideWordBeatsManyLongNarrowOnes() throws {
        let narrow = (0..<40).map { "illi" + String(repeating: "il", count: 5) + "\($0)" }
        let fit = LineFit(narrow + ["MMWWMMWWMM"], face: .body, from: .accessibility5)
        let alone = LineFit(["MMWWMMWWMM"], face: .body, from: .accessibility5)
        #expect(LineFit(narrow, face: .body, from: .accessibility5).widest[0] < alone.widest[0], "SETUP: the short word is the wider")
        #expect(fit.widest == alone.widest)
    }

    /// Iris on #1204: the bullet shrinks with its line, so its room counts at each size.
    @Test func aBulletTakesRoomAtEverySize() {
        let plain = LineFit(Self.changes, face: .body, from: .accessibility5)
        let bullet = LineFit(Self.changes, face: .body, bullet: true, from: .accessibility5)
        #expect(zip(plain.widest, bullet.widest).allSatisfy { $1 > $0 + LineFit.bulletGap })
    }

    /// Iris's pass bar on #1204: heading, then change, then label, each smaller than the one before, at every accessibility size. The page
    /// draws the real rows; each probe writes the size it was given.
    @Test(.timeLimit(.minutes(2)), arguments: sizes) func aListsRowsAndLabelsShareOneSizeAndItsHeadingKeepsThePlayers(type: UIContentSizeCategory) async throws {
        let seen = SizeLog()
        let player = try #require(DynamicTypeSize(type))
        let fit = LineFit(Self.changes, face: .body, from: player)
        let list = VStack(alignment: .leading) {
            SizeProbe(name: "heading", log: seen)
            SizeProbe(name: "label", log: seen).lineFitLabel()
            SizeProbe(name: "wide", log: seen).lineFitRow()
            HStack { SizeProbe(name: "narrow", log: seen).lineFitRow(); Color.clear.frame(width: 90, height: 10) }   // a Follow button's room
        }
        .lineFitList(fit).frame(width: 300)
        let r = try #require(await FoldHost.renderView(list, pose: HarnessPose.named("closed"), type: type, model: FoldHost.demoModel()))
        defer { FoldHost.dispose(r) }
        let wanted = try #require(fit.size(in: 300 - 90 - 8))
        #expect(wanted < player, "SETUP: the list steps down")
        #expect(seen.size["heading"] == player)
        for row in ["label", "wide", "narrow"] { #expect(seen.size[row] == wanted, "\(row)") }
        // At any one size the label's type is smaller than the change's, and the change's is never larger than a heading at the player's size.
        for step in WordFitText.steps(from: .accessibility5) {
            #expect(UIFontMetrics(forTextStyle: .caption1).scaledValue(for: 12, compatibleWith: Self.traits(step)) < LineFit.Face.body.font(step).pointSize)
        }
    }
    private static func traits(_ s: DynamicTypeSize) -> UITraitCollection { UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(s)) }

    // MARK: The check itself

    @Test func theCheckKnowsASplitFromAWrap() {
        let s = "New optimizations for co-op play"
        #expect(SplitWordCheck.splits(s, starts: [0, 4]).isEmpty, "a new line at a word")
        #expect(SplitWordCheck.splits(s, starts: [0, 25]).isEmpty, "after the hyphen")
        #expect(SplitWordCheck.splits(s, starts: [0, 4, 14]) == ["optimizati | ons"])
        #expect(SplitWordCheck.isCollapsed(starts: Array(0..<s.count), length: s.count), "a size that was not picked")
        #expect(!SplitWordCheck.isCollapsed(starts: [0, 4, 14, 18, 22, 28], length: s.count), "a real split still counts")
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

    /// bug-310: the Library as a list. The tag sat beside the update line, which split "Patc / h" and "1.0.20 / .2202 / 3" in Closed.
    @Test(.timeLimit(.minutes(3)), arguments: sizes, ["closed", "book", "open"]) func theLibraryListSplitsNoWord(type: UIContentSizeCategory, pose: String) async throws {
        let m = FoldHost.demoModel()
        var r = Self.release([])
        r.displayName = "Patch 1.0.20.22023"
        let game = CatalogGame(id: "listrow", name: "Kingdom Come: Deliverance II", platforms: [.ps5], releaseDate: "2025-02-04", releasePrecision: .day, coverage: .none)
        let row = AppModel.LibraryRow(game: game, status: .watching, addedAt: .now, unread: 0, latest: r)
        let line = m.shelfLine(row)
        #expect(line.hasPrefix("Patch 1.0.20.22023"), "SETUP: \(line)")
        // A page of Book and of Open is about 330 pt wide, Closed's list about 350.
        let list = VStack { GameRow(row: row).frame(width: pose == "closed" ? 350 : 330); Spacer() }
        let texts = try #require(await SplitWordCheck.lines(on: list, pose: pose, type: type, model: m))
        SplitWordCheck.require([game.name.gluingTrailingNumeral, line], in: texts, "Library list, \(pose) \(type.rawValue)")
    }

    /// The three dots: level with the name's first line, at the trailing edge, 8 pt clear of the words.
    @Test(.timeLimit(.minutes(2)), arguments: sizes) func theLibraryListsDotsSitOnTheNamesFirstLine(type: UIContentSizeCategory) async throws {
        let m = FoldHost.demoModel()
        let game = CatalogGame(id: "listrow", name: "Kingdom Come: Deliverance II", platforms: [.ps5], releaseDate: "2025-02-04", releasePrecision: .day, coverage: .none)
        let row = AppModel.LibraryRow(game: game, status: .watching, addedAt: .now, unread: 0, latest: Self.release([]))
        let r = try #require(await FoldHost.renderView(VStack { GameRow(row: row).frame(width: 350); Spacer() }, pose: HarnessPose.named("closed"), type: type, model: m))
        defer { FoldHost.dispose(r) }
        let dots = try #require(r.frames.first { abs($0.width - 44) < 1 && abs($0.height - 44) < 1 }, "frames \(r.frames)")
        let words = try #require(r.frames.first { $0.width > 200 }, "frames \(r.frames)")
        #expect(dots.minX - words.maxX >= 8 - 0.5, "clear of the words: \(words) \(dots)")
        // The name starts under the cover: 6 pt, the 44 pt cover at 3:4, 8 pt. Its first line is about 62 pt tall at the largest size.
        let nameTop = words.minY + 6 + 44 * 4 / 3 + 8
        #expect(dots.midY > nameTop && dots.midY < nameTop + 50, "on the first line from \(nameTop): \(dots)")
        #expect(dots.midY < words.midY, "not in the middle of the row: \(words) \(dots)")
    }
}
