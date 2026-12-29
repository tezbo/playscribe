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
}
