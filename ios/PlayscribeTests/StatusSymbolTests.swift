import Testing
@testable import Playscribe

/// bug-198 (Iris): the rail's Status button never changes shape with the status.
struct StatusSymbolTests {
    @Test func statusButtonKeepsOneSymbol() {
        let symbols = Set([OwnershipStatus.owned, .wishlist, .watching].map(\.symbol))
        #expect(symbols == ["gamecontroller"])
    }
}
