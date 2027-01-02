import Testing
import Foundation
@testable import Playscribe

/// mf-08 (Jun as Aiko at the largest text): "Likely on PS5" ran one word a line and "Released 14 Dec" lost its "Released". The layout itself is
/// checked on stills; these hold the rules in the source so a later edit does not bring the old candidates back.
struct TileCaptionWrapTests {
    private func caption() throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/LibraryView.swift")
        let all = try String(contentsOf: ui, encoding: .utf8)
        let start = try #require(all.range(of: "struct TileCaption: View"))
        let end = try #require(all.range(of: "struct TileCover: View"))
        return String(all[start.lowerBound..<end.lowerBound])
    }

    @Test func aStatusLeadWrapsByWordsBeforeItGoesOneWordALine() throws {
        let src = try caption()
        #expect(src.contains("wrapSafe(text, lines: 4)"))
        // The one-word-per-line candidate used a fixedSize-wide Text per word; only the scaled one remains.
        #expect(!src.contains("Text($0.element).lineLimit(1).fixedSize(horizontal: true, vertical: true)"))
    }

    @Test func aDateNeverLosesItsLead() throws {
        let src = try caption()
        #expect(!src.contains("Text(date).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(3)"))
    }

    @Test func theWordsOfTheCaptionsAreUnchanged() {
        #expect(AppModel.pcOnlyTileLine == "Seen on PC only")
        #expect(AppModel.announcedTileLine == "Announced only")
    }

    /// bug-315 (Jun's replay of 0.8.1): "Reported / on / PS5". Every line a tile can show breaks into phrases, and none is a lone short word.
    @MainActor @Test func everyTileLineBreaksByPhrase() {
        for parts in AppModel.everyTileLine {
            let phrases = parts.phraseLines.flatMap(\.phrases)
            #expect(!phrases.contains { $0.contains(" ") }, "a phrase that can break: \(phrases)")
            #expect(!phrases.contains { $0.count < 4 }, "a lone short word: \(phrases)")
        }
        func said(_ p: AppModel.TileCaptionParts) -> [String] { p.phraseLines.flatMap(\.phrases).map { $0.replacingOccurrences(of: "\u{00A0}", with: " ") } }
        #expect(said(.init(lead: "Reported on PS5", statusLead: true, date: "May\u{00A0}2026")) == ["Reported", "on PS5", "May 2026"])
        #expect(said(.init(lead: "Was expected", date: "Q4\u{00A0}2026")) == ["Was expected", "Q4 2026"])
        #expect(said(.init(lead: "Seen on PC only", date: "")) == ["Seen on", "PC only"])
        #expect(said(.init(newUpdate: true, newUpdateInline: true, lead: nil, date: "16\u{00A0}Dec")) == ["New update", "16 Dec"])
    }

    /// The phrases say exactly what the caption says, in its order.
    @MainActor @Test func thePhrasesKeepTheWords() {
        for parts in AppModel.everyTileLine {
            let words = parts.phraseLines.flatMap(\.phrases).joined(separator: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
            var plain = parts; plain.status = nil
            #expect(words == plain.plain.replacingOccurrences(of: " / ", with: " "))
        }
    }

    /// Iris, bug-315: two tiles to a row in Closed upright from AX3; three everywhere else in Closed.
    @Test func closedUprightShowsTwoTilesFromAX3() {
        #expect(LibraryShelf.closedColumns(.accessibility5, landscape: false) == 2)
        #expect(LibraryShelf.closedColumns(.accessibility3, landscape: false) == 2)
        #expect(LibraryShelf.closedColumns(.accessibility2, landscape: false) == 3)
        #expect(LibraryShelf.closedColumns(.large, landscape: false) == 3)
        #expect(LibraryShelf.closedColumns(.accessibility5, landscape: true) == 3)
    }
}
