import Foundation
import Testing
@testable import Playscribe

/// s-world-lite-03: the premise block and the feed's World entries in Companion (docs/ux-acceptance.md R-7).
@MainActor
struct WorldLiteTests {
    private func info(summary: String? = nil, world: String? = nil) throws -> GameBasics {
        var json = "{"
        if let summary { json += "\"summary\": \"\(summary)\"," }
        if let world { json += "\"world\": \(world)," }
        json += "\"genres\": []}"
        return try JSONDecoder().decode(GameBasics.self, from: Data(json.utf8))
    }

    private func slots(_ i: GameBasics?, premise: Bool = true) -> [CompanionModel.Slot] {
        CompanionModel.build(entries: [], links: nil, info: i, premise: premise)
    }

    @Test("A game with a summary gets the premise block, with Game database as its only source")
    func premiseFromSummary() throws {
        let s = slots(try info(summary: "A world of salt and smoke."))
        guard case .premise(let text) = s.first else { Issue.record("premise first: \(s)"); return }
        #expect(text == "A world of salt and smoke.")
        guard case .sources(let names) = s.last else { Issue.record("sources last"); return }
        #expect(names == ["Game database"])
    }

    @Test("No summary, or the caller not asking for it, builds nothing: no heading for a game with neither")
    func noPremiseNoBlock() throws {
        #expect(slots(try info()).isEmpty)
        #expect(slots(try info(summary: "   ")).isEmpty)
        #expect(slots(try info(summary: "Text."), premise: false).isEmpty)
        #expect(CompanionModel.premiseLine(nil) == nil)
    }

    @Test("The premise reads the summary, never the storyline")
    func neverStoryline() throws {
        let i = try JSONDecoder().decode(GameBasics.self, from: Data(#"{"storyline": "Plot twist."}"#.utf8))
        #expect(CompanionModel.premiseLine(i) == nil)
    }

    @Test("World entries decode into World book entries; official and database both ship, anything else does not")
    func worldEntries() throws {
        let i = try info(world: """
        [{"id":"a","section":"Lore","title":"A","body":"Body A","verification":"official","spoiler":false},
         {"id":"b","section":"Locations","title":"B","body":"Body B","verification":"database","spoiler":false},
         {"id":"c","section":"Factions","title":"C","body":"Body C","verification":"wiki","spoiler":false},
         {"id":"d","section":"Characters","title":"","body":"No title","verification":"official"}]
        """)
        let entries = (i.world ?? []).compactMap { $0.entry(gameID: "g") }
        #expect(entries.map(\.id) == ["world-g-a", "world-g-b", "world-g-c"])
        #expect(entries.allSatisfy { $0.chapter == .world })
        let s = CompanionModel.build(entries: entries, links: nil)
        let shown = s.flatMap { slot -> [BookEntry] in if case .guide(let g) = slot { g.entries } else { [] } }
        #expect(shown.map(\.title) == ["A", "B"])
        guard case .sources(let names) = s.last else { Issue.record("sources last"); return }
        #expect(names == ["Official game material", "Game database"])
    }

    @Test("A shard with no world key, or one broken entry, still decodes")
    func lenientDecoding() throws {
        #expect(try info().world == nil)
        let i = try info(world: #"[{"id":"x","title":5}]"#)
        #expect((i.world ?? []).compactMap { $0.entry(gameID: "g") }.isEmpty)
    }
}
