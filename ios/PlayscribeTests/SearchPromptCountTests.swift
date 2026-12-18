import Foundation
import Testing
@testable import Playscribe

/// bug-168 (Jun, Takashi): the Add sheet's search prompt groups the index count with a comma whatever the device region.
struct SearchPromptCountTests {
    @Test("the count reads 9,756 under any region, never 9.756", arguments: [9_756, 12_345])
    func commaGrouped(_ n: Int) {
        let prompt = AddGameSheet.searchPrompt(n)
        let expected = n == 9_756 ? "Search 9,756 PS5 games" : "Search 12,345 PS5 games"
        #expect(prompt == expected)
    }

    @Test("a small count has no separator")
    func small() {
        #expect(AddGameSheet.searchPrompt(950) == "Search 950 PS5 games")
    }
}
