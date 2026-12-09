import Foundation
import Testing
@testable import Playscribe

/// bug-115: a game's name typed the way players type it (no apostrophes, colons, accents or hyphens) still finds it.
struct SearchPunctuationTests {
    @Test("Jun's search: \"assassins creed odyssey\" finds Assassin’s Creed Odyssey")
    func apostropheLeftOut() {
        let hits = PS5Index.shared.search("assassins creed odyssey").map(\.name)
        #expect(hits.first == "Assassin\u{2019}s Creed Odyssey")
    }

    @Test("Apostrophes join their word, other marks split, accents and case drop")
    func foldRules() {
        #expect(PS5Index.fold("Assassin\u{2019}s Creed") == "assassins creed")
        #expect(PS5Index.fold("Marvel's Spider-Man 2") == "marvels spider man 2")
        #expect(PS5Index.fold("Pokémon: Legends") == "pokemon legends")
        #expect(PS5Index.fold("Tom Clancy's Rainbow Six® Siege") == "tom clancys rainbow six siege")
    }

    @Test("Typed without the name's own spaces or hyphens still finds it")
    func squashedNames() {
        #expect(PS5Index.shared.search("spiderman").contains { $0.name.hasPrefix("Marvel\u{2019}s Spider-Man") })
    }

    @Test("Library search matches with or without punctuation")
    func librarySearch() {
        let key = { DisplayText.searchKey($0) }
        #expect(AppModel.nameMatches("Assassin\u{2019}s Creed Odyssey", key("assassins creed")))
        #expect(AppModel.nameMatches("Assassin\u{2019}s Creed Odyssey", key("assassin's creed")))
        #expect(AppModel.nameMatches("Marvel\u{2019}s Spider-Man 2", key("spiderman")))
        #expect(!AppModel.nameMatches("Elden Ring", key("spiderman")))
    }

    @Test("Generalised: each of the 300 most popular index games is found by its name with no punctuation at all")
    func topThreeHundredWithoutPunctuation() {
        var missed: [String] = []
        for e in PS5Index.shared.entries.prefix(300) {
            // The way a player types it: lower case, no accents, every mark simply left out.
            let plain = e.n.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber || $0 == " " }
                .split(separator: " ").joined(separator: " ")
            guard plain.count >= 2 else { continue }
            if !PS5Index.shared.search(plain, limit: 30).contains(where: { $0.name == e.n }) { missed.append("\(e.n) <- \(plain)") }
        }
        #expect(missed.isEmpty, "not found: \(missed)")
    }
}
