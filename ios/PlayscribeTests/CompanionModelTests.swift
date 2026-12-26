import Foundation
import Testing
@testable import Playscribe

/// companion-scaffold (0.7, Nadia 29 Nov): Companion is the guide groups, Trophies, Maps and a Sources footer, in that order.
/// Empty slots render nothing; About, links, trailers and similar games stay on What's new and Gallery.
@MainActor
struct CompanionModelTests {
    private let book = Fixtures.shared.book
    private func entries(_ game: String) -> [BookEntry] { book.filter { $0.gameID == game } }
    private func entry(_ section: String, _ verification: String = "official", id: String = UUID().uuidString) -> BookEntry {
        BookEntry(id: id, gameID: "g", chapter: .world, section: section, title: "T \(id)", body: "B", spoiler: false, verification: verification)
    }
    private func groups(_ slots: [CompanionModel.Slot]) -> [CompanionModel.Group] {
        slots.compactMap { slot -> CompanionModel.Group? in if case .guide(let g) = slot { g.group } else { nil } }
    }
    private func sources(_ slots: [CompanionModel.Slot]) -> [String]? {
        slots.compactMap { slot -> [String]? in if case .sources(let s) = slot { s } else { nil } }.first
    }

    // MARK: Three real games

    @Test("Dawnwalker: the four guide groups in order, then the Sources footer last; no Trophies or Maps without a source")
    func dawnwalkerBuildsGroupsInOrder() {
        let slots = CompanionModel.build(entries: entries("dawnwalker"), links: nil)
        #expect(groups(slots) == [.story, .characters, .places, .howToPlay])
        #expect(slots.last.map { slot -> Bool in if case .sources = slot { true } else { false } } == true)
        #expect(!slots.contains { slot -> Bool in if case .trophies = slot { true } else { false } })
        #expect(!slots.contains { slot -> Bool in if case .maps = slot { true } else { false } })
    }

    @Test("Dawnwalker: the illustrative entry never ships; every other entry does")
    func dawnwalkerDropsIllustrative() {
        let all = entries("dawnwalker")
        let shown: [BookEntry] = CompanionModel.build(entries: all, links: nil).flatMap { slot -> [BookEntry] in
            if case .guide(let g) = slot { g.entries } else { [] }
        }
        #expect(all.contains { $0.verification == "illustrative" }, "book.json still carries the illustrative entry this guards")
        #expect(!shown.contains { $0.verification == "illustrative" })
        #expect(shown.count == all.filter { $0.verification != "illustrative" }.count)
    }

    @Test("Kingdom Come II and Astro Bot: no entries and no links, so nothing at all (the section hides)")
    func gamesWithNothingBuildNothing() {
        for game in ["kcd2", "astro-bot"] {
            #expect(entries(game).isEmpty, "\(game) has no hand-written entries today")
            #expect(CompanionModel.build(entries: entries(game), links: nil).isEmpty, "\(game)")
            #expect(CompanionModel.build(entries: entries(game), links: GameBasics.Links(official: URL(string: "https://www.playstation.com/x"))).isEmpty,
                    "\(game): official and patch-notes links stay on What's new")
        }
    }

    @Test("Astro Bot with a confirmed trophy page: one Trophies row, then the footer naming its brand")
    func astroBotWithTrophyLink() throws {
        let links = GameBasics.Links(trophies: URL(string: "https://www.playstationtrophies.org/game/astro-bot/trophies/"))
        let slots = CompanionModel.build(entries: entries("astro-bot"), links: links)
        #expect(slots.count == 2)
        guard case .trophies(.link(let row)) = slots[0] else { Issue.record("Trophies first: \(slots)"); return }
        #expect(row.title == "Trophies on PlayStation Trophies")
        #expect(sources(slots) == ["PlayStation Trophies"])
    }

    // MARK: Order and empty slots

    @Test("Every slot in order when all have data: groups, Trophies, Maps, Sources")
    func fullOrder() {
        let tips = [entry("Tips", id: "tip")]
        let all = ["Lore", "Characters", "Locations", "Mechanics"].map { entry($0, id: $0) }
        let links = GameBasics.Links(trophies: URL(string: "https://www.exophase.com/game/x-psn/trophies/"),
                                     maps: URL(string: "https://mapgenie.io/x"))
        let slots = CompanionModel.build(entries: all, tips: tips, links: links)
        #expect(groups(slots) == [.story, .characters, .places, .howToPlay, .tips])
        let kinds = slots.map { s -> String in
            switch s { case .glance: "glance"; case .premise: "premise"; case .guide: "guide"; case .trophies: "trophies"; case .maps: "maps"; case .sources: "sources" }
        }
        #expect(kinds == ["guide", "guide", "guide", "guide", "guide", "trophies", "maps", "sources"])
    }

    @Test("Tips is a slot that stays empty with no tips")
    func tipsEmptyWithoutTips() {
        let slots = CompanionModel.build(entries: [entry("Lore")], links: nil)
        #expect(groups(slots) == [.story])
    }

    @Test("An entry in a section we don't know is not shown, and no empty header is made for it")
    func unknownSectionSkipped() {
        #expect(CompanionModel.build(entries: [entry("Recipes")], links: nil).isEmpty)
    }

    // MARK: Trophies and Maps tiers

    @Test("Tier 1: our own list or map wins over a link")
    func tierOwnWins() {
        let own = URL(string: "playscribe-asset://trophies/x")!
        let link = URL(string: "https://www.psnprofiles.com/trophies/1-x")!
        #expect(CompanionModel.tier(own: own, link: link, title: "Trophies") == .own(own))
    }

    @Test("Tier 2: a confirmed link, named by brand, never an address")
    func tierLinkByBrand() {
        let t = CompanionModel.tier(own: nil, link: URL(string: "https://mapgenie.io/the-blood-of-dawnwalker/maps/world"), title: "Map")
        guard case .link(let row) = t else { Issue.record("\(t)"); return }
        #expect(row.title == "Map on MapGenie")
        #expect(!row.title.contains("mapgenie.io") && !row.title.contains("http") && !row.title.contains("/"))
    }

    @Test("Tier 3: no data, an unknown host or a non-https link is skipped")
    func tierSkipped() {
        #expect(CompanionModel.tier(own: nil, link: nil, title: "Trophies") == .skipped)
        #expect(CompanionModel.tier(own: nil, link: URL(string: "https://example-trophy-site.com/x"), title: "Trophies") == .skipped)
        #expect(CompanionModel.tier(own: nil, link: URL(string: "http://www.exophase.com/x"), title: "Trophies") == .skipped)
    }

    // MARK: Sources footer

    @Test("The footer lists the source of each block shown, once each, and nothing else")
    func footerListsOnlyShownSources() {
        let slots = CompanionModel.build(entries: [entry("Lore", "official", id: "a"), entry("Locations", "secondary", id: "b"),
                                                  entry("Help", "official", id: "c")], links: nil)
        #expect(sources(slots) == ["Official game material", "Press coverage"])
        let officialOnly = CompanionModel.build(entries: [entry("Lore", "official")], links: nil)
        #expect(sources(officialOnly) == ["Official game material"])
        let withMap = CompanionModel.build(entries: [entry("Lore", "official")], links: GameBasics.Links(maps: URL(string: "https://mapgenie.io/x")))
        #expect(sources(withMap) == ["Official game material", "MapGenie"])
    }

    @Test("Older feed data without trophies or maps still decodes, and the new fields decode when present")
    func linksDecodeOptionalFields() throws {
        let old = try JSONDecoder().decode(GameBasics.Links.self, from: Data(#"{"official":"https://a.example/"}"#.utf8))
        #expect(old.trophies == nil && old.maps == nil)
        let new = try JSONDecoder().decode(GameBasics.Links.self, from: Data(#"{"trophies":"https://www.exophase.com/g/","maps":"https://mapgenie.io/g"}"#.utf8))
        #expect(new.trophies?.host() == "www.exophase.com" && new.maps?.host() == "mapgenie.io")
    }
}
