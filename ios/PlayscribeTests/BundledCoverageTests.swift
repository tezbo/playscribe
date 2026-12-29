import Foundation
import Testing
@testable import Playscribe

/// bug-245 (Sam, 0.8 candidate 2): Add said "Full PS5 update coverage" for Dawnwalker while its newest update was only "Likely on PS5".
/// The word came from a hand-set "full" in the bundled catalogue, not the feed. No real game there may claim full coverage.
struct BundledCoverageTests {
    @Test("no game in the bundled catalogue is hand-set to full coverage")
    func noHandSetFull() throws {
        let url = try #require(Bundle.main.url(forResource: "catalog", withExtension: "json"))
        struct File: Decodable { var games: [CatalogGame] }
        let games = try JSONCoding.decoder.decode(File.self, from: Data(contentsOf: url)).games
        #expect(!games.isEmpty)
        #expect(games.filter { $0.coverage == .full }.map(\.id) == [])
        #expect(Fixtures.shared.games.filter { $0.coverage == .full }.map(\.id) == [])
    }
}
