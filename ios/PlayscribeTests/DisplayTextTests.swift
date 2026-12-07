import Testing
import Foundation
@testable import Playscribe

/// copy-lint-feed-strings: text that comes from data (the feed, the catalogue) gets curly apostrophes, the same as text in code.
@MainActor
struct DisplayTextTests {
    @Test("Straight apostrophes become curly; web addresses in the text are left as they are")
    func curly() {
        #expect(DisplayText.curly("Fixed Nora's shield") == "Fixed Nora\u{2019}s shield")
        #expect(DisplayText.curly("Beat 'em up") == "Beat \u{2019}em up")
        #expect(DisplayText.curly("See https://example.com/it's-here for more, it's live")
                == "See https://example.com/it's-here for more, it\u{2019}s live")
        #expect(DisplayText.curly("[Patch notes](https://x.test/a'b) don't") == "[Patch notes](https://x.test/a'b) don\u{2019}t")
        #expect(DisplayText.curly("No apostrophe") == "No apostrophe")
    }

    @Test("A quote opened at a word start and closed later gets an opening mark; elisions keep the apostrophe (Iris, #851)")
    func quotes() {
        #expect(DisplayText.curly("'Hardcore' mode") == "\u{2018}Hardcore\u{2019} mode")
        #expect(DisplayText.curly("Beat 'em up") == "Beat \u{2019}em up")
        #expect(DisplayText.curly("the '90s") == "the \u{2019}90s")
        #expect(DisplayText.curly("Assassin's Creed") == "Assassin\u{2019}s Creed")
        #expect(DisplayText.curly("players' gear") == "players\u{2019} gear")
        #expect(DisplayText.curly("'Rock 'n' Roll'") == "\u{2018}Rock \u{2019}n\u{2019} Roll\u{2019}")
        #expect(DisplayText.curly("Added the 'Hardcore' difficulty. Don't miss it") == "Added the \u{2018}Hardcore\u{2019} difficulty. Don\u{2019}t miss it")
        #expect(DisplayText.searchKey("\u{2018}Hardcore\u{2019}") == DisplayText.searchKey("'hardcore'"))
    }

    @Test("Search folds both kinds of apostrophe, so a typed straight one finds curly text")
    func search() {
        #expect(DisplayText.searchKey("Assassin\u{2019}s Creed").contains(DisplayText.searchKey("assassin's")))
        #expect(DisplayText.searchKey("Assassin's Creed").contains(DisplayText.searchKey("assassin\u{2019}s")))
    }

    @Test("A feed release with straight apostrophes decodes with none in any shown field")
    func feedRelease() throws {
        let json = """
        {"id":"r1","gameId":"g","displayName":"Patch 1.2 'Winter'","kind":"major","announcedAt":"2026-12-01T00:00:00Z",
         "headline":"Nora's back","summary":"It's here","keyChanges":["Don't panic"],"pushLine":"What's new","videoNote":"It's short",
         "digest":{"new":1,"topNew":["A boss's lair"]},
         "notes":[{"title":"Devs' notes","items":[{"text":"Fixed the boss's attack, see https://x.test/it's"}]}]}
        """
        let r = try JSONCoding.decoder.decode(Release.self, from: Data(json.utf8))
        let shown = [r.displayName, r.headline, r.summary, r.pushLine, r.videoNote].compactMap { $0 }
            + (r.keyChanges ?? []) + (r.digest?.topNew ?? []) + r.notes.flatMap { [$0.title] + $0.items.map(\.text) }
        #expect(shown.allSatisfy { $0 == DisplayText.curly($0) })
        #expect(r.notes[0].items[0].text == "Fixed the boss\u{2019}s attack, see https://x.test/it's")
    }

    @Test("No bundled game or PS5 index name shows a straight apostrophe")
    func bundledNames() {
        for g in Fixtures.shared.games { #expect(g.name == DisplayText.curly(g.name), "straight apostrophe in \(g.id): \(g.name)") }
        let straight = PS5Index.shared.entries.filter { $0.n.contains("'") || ($0.v ?? "").contains("'") || ($0.p ?? "").contains("'") }
        #expect(straight.isEmpty, "\(straight.prefix(3).map(\.n))")
    }

    @Test("No bundled release shows a straight apostrophe outside a web address")
    func bundled() {
        for r in Fixtures.shared.releases {
            let shown = [r.displayName, r.headline, r.summary, r.pushLine].compactMap { $0 } + (r.keyChanges ?? [])
                + r.notes.flatMap { [$0.title] + $0.items.map(\.text) }
            for s in shown { #expect(s == DisplayText.curly(s), "straight apostrophe in \(r.id): \(s)") }
        }
    }
}
