import SwiftUI
import Testing
@testable import Playscribe

/// Iris (27 Dec, bug-247 follow-up): in Tabletop from AX3 the Add list opens at its top with the search row, and a fold (only the
/// keyboard changed) keeps it there; a new letter or search brings the results up. AX1 and AX2 keep the results leading.
struct AXTabletopSearchLeadsTests {
    typealias Key = AddGameSheet.AXScrollKey
    private let typed = Key(letter: nil, query: "elden ring", keyboard: true)

    @Test func opensOnSearchFromAX3() {
        #expect(AddGameSheet.searchLeads(previous: nil, now: typed, typeSize: .accessibility3))
        #expect(AddGameSheet.searchLeads(previous: nil, now: typed, typeSize: .accessibility5))
        #expect(!AddGameSheet.searchLeads(previous: nil, now: typed, typeSize: .accessibility2))
        #expect(!AddGameSheet.searchLeads(previous: nil, now: typed, typeSize: .large))
    }

    @Test func foldKeepsSearch() {
        let folded = Key(letter: nil, query: "elden ring", keyboard: false)
        #expect(AddGameSheet.searchLeads(previous: typed, now: folded, typeSize: .accessibility5))
    }

    @Test func letterOrSearchBringsResults() {
        #expect(!AddGameSheet.searchLeads(previous: typed, now: Key(letter: "E", query: "elden ring", keyboard: true), typeSize: .accessibility5))
        #expect(!AddGameSheet.searchLeads(previous: typed, now: Key(letter: nil, query: "elden", keyboard: true), typeSize: .accessibility5))
    }
}
