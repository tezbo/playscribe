import Foundation
import Testing
@testable import Playscribe

/// bug-202 (Iris, Jun's beta 6 session): one game's neighbouring updates fold into one Updates row.
@MainActor
struct UpdateRunTests {
    private func release(_ id: String, game: String, day: Int) -> Release {
        let at = Date(timeIntervalSince1970: 1_797_000_000 - Double(day) * 86_400)
        let live = Field(value: at, verification: Verification.official, sourceID: "t", checkedAt: at)
        return Release(id: id, gameID: game, displayName: "Update \(id)", kind: .patch, kindBasis: .studio, announcedAt: at, notes: [],
                       sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)],
                       headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: at)
    }

    @Test("neighbouring updates of one game fold under the newest; another game between them breaks the run")
    func foldsNeighboursOnly() {
        let list = [release("f4", game: "fortnite", day: 1), release("f3", game: "fortnite", day: 2), release("f2", game: "fortnite", day: 3),
                    release("m1", game: "minecraft", day: 4), release("f1", game: "fortnite", day: 5)]
        let runs = UpdateRun.runs(list)
        #expect(runs.map(\.lead.id) == ["f4", "m1", "f1"])
        #expect(runs[0].earlier.map(\.id) == ["f3", "f2"])
        #expect(runs[1].earlier.isEmpty && runs[1].line == nil)
    }

    @Test("the line counts the earlier updates and names the oldest day with a non-breaking space; one reads singular")
    func lineWords() throws {
        let run = UpdateRun.runs([release("a", game: "g", day: 1), release("b", game: "g", day: 2), release("c", game: "g", day: 3)])[0]
        let line = try #require(run.line)
        #expect(line.hasPrefix("2 earlier updates since "))
        #expect(line.contains("\u{00A0}") && !line.dropFirst("2 earlier updates since ".count).contains(" "))
        let one = UpdateRun.runs([release("a", game: "g", day: 1), release("b", game: "g", day: 2)])[0]
        #expect(one.line?.hasPrefix("1 earlier update since ") == true)
        #expect(run.spokenLine?.hasPrefix("and 2 earlier updates since ") == true)
    }
}
