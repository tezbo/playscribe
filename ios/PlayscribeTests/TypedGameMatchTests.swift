import Foundation
import Testing
@testable import Playscribe

/// bug-157: "Add it yourself" with a name the app already knows never makes a second, custom tile.
@MainActor
struct TypedGameMatchTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "typed-\(UUID().uuidString).json"))
    }

    @Test func aNameTheLibraryHoldsIsFoundInTheLibraryWhateverItsCaseOrPunctuation() throws {
        let m = model()
        m.resetDemo()
        let held = try #require(m.data.collection.compactMap { m.game($0.gameID) }.first)
        let typed = "  " + held.name.uppercased().replacingOccurrences(of: " ", with: "  ") + "! "
        #expect(m.typedGameMatch(typed) == .inLibrary(held))
        let before = m.data.collection.count
        m.showAlreadyInLibrary(held)
        #expect(m.data.collection.count == before, "nothing is added")
        #expect(m.toast?.text == "\(held.name.gluingTrailingNumeral) is already in your library.")
        #expect(m.highlight == held.id)
    }

    @Test func aCatalogueGameNotInTheLibraryIsAddedAsTheRealGame() throws {
        let m = model()
        m.resetDemo()
        // A catalogue game not in the library whose name no other catalogue game shares (two of one name stay a question, not a guess).
        let other = try #require(m.fixtures.games.first { g in
            m.entry(g.id) == nil && m.fixtures.games.filter { CatalogGame.matchKey($0.name) == CatalogGame.matchKey(g.name) }.count == 1
        })
        #expect(m.typedGameMatch(other.name.lowercased()) == .catalogue(other))
        #expect(m.typedGameMatch(other.name)?.isCustom == false)
    }

    @Test func aNameThatMatchesNothingStaysAsTyped() {
        let m = model()
        m.resetDemo()
        #expect(m.typedGameMatch("Zzyzx Quarry Tales") == nil)
        #expect(m.typedGameMatch("   ") == nil)
        #expect(m.typedGameMatch("!!!") == nil)
    }
}

private extension AppModel.TypedGameMatch {
    var isCustom: Bool {
        switch self { case .inLibrary(let g), .catalogue(let g): g.custom == true }
    }
}
