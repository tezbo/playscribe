import Testing
import Foundation
@testable import Playscribe

/// bug-148 (Jun's beta 4, Aiko): a game added by hand is no longer a dead end.
@MainActor
struct AddedByYouTests {
    @Test func typedLowercaseNamesGetTitleCase() {
        #expect(CatalogGame.titleCased("dome keeper") == "Dome Keeper")
        #expect(CatalogGame.titleCased("  the legend of the shadow  ") == "The Legend of the Shadow")
        #expect(CatalogGame.titleCased("eFootball") == "eFootball", "the player's own casing is kept")
        #expect(CatalogGame.titleCased("NBA 2K26") == "NBA 2K26")
        #expect(CatalogGame.titleCased("2077") == "2077")
    }

    @Test func aTypedNameMatchesOneKnownGameOnly() {
        let dome = CatalogGame(id: "igdb-1", name: "Dome Keeper", platforms: [.ps5], coverage: .none)
        let silver = CatalogGame(id: "igdb-2", name: "Silver Palace: Rebirth", platforms: [.ps5], coverage: .none)
        #expect(CatalogGame.typedMatch("dome keeper", in: [dome, silver])?.id == "igdb-1")
        #expect(CatalogGame.typedMatch("Silver Palace Rebirth", in: [dome, silver])?.id == "igdb-2", "punctuation is ignored")
        #expect(CatalogGame.typedMatch("dome", in: [dome, silver]) == nil, "only the whole name matches")
        let twin = CatalogGame(id: "igdb-3", name: "Dome Keeper", platforms: [.ps5], coverage: .none)
        #expect(CatalogGame.typedMatch("Dome Keeper", in: [dome, twin]) == nil, "two matches: no question")
        #expect(CatalogGame.typedMatch("  ", in: [dome]) == nil)
    }

    @Test func aGameAddedByHandSaysSoInsteadOfTBA() {
        let mine = CatalogGame(id: "custom-1", name: "Dome Keeper", platforms: [.ps5], coverage: .none, custom: true)
        #expect(mine.isAddedByYou)
        #expect(mine.ps5DateLine == "Added by you")
        #expect(mine.ps5AvailabilityLine == "Added by you")
        let lineup = CatalogGame(id: "plus-lineup-1", name: "Invented", platforms: [.ps5], coverage: .none, custom: true)
        #expect(!lineup.isAddedByYou, "the PS Plus store-set titles are custom but nobody added them")
        let catalogue = CatalogGame(id: "x", name: "Unknown", platforms: [.ps5], coverage: .none)
        #expect(!catalogue.isAddedByYou)
        #expect(catalogue.ps5DateLine == "Release date TBA")
        #expect(DeckCard.noReleaseLine(tracked: false, addedByYou: true) == "Playscribe can’t get PS5 updates for this game, so none show here")
        #expect(NoUpdatesLine.addedByYouLine.hasSuffix("."))
    }
}
