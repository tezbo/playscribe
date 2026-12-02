import Testing
import Foundation
@testable import Playscribe

/// s-07-source-on-add-app: the request holds the game id only, the 429 and failure answers, and the search's end states.
struct SourceOnAddTests {
    @Test func theRequestBodyHoldsTheGameIDOnly() throws {
        let json = try #require(JSONSerialization.jsonObject(with: SourceCheckClient.body(igdbID: 329130)) as? [String: Any])
        #expect(json.count == 1)
        #expect(json["igdbId"] as? Int == 329130)
    }

    @Test func statusesMapToOutcomes() {
        #expect(SourceCheckClient.outcome(status: 202, retryAfter: nil) == .queued)
        #expect(SourceCheckClient.outcome(status: 429, retryAfter: "600") == .rateLimited(retryAfter: 600))
        #expect(SourceCheckClient.outcome(status: 429, retryAfter: nil) == .rateLimited(retryAfter: nil))
        #expect(SourceCheckClient.outcome(status: 400, retryAfter: nil) == .failed)
        #expect(SourceCheckClient.outcome(status: 502, retryAfter: nil) == .failed)
    }

    @Test func theSearchEndsAtTwoMinutesAndFindsOnAnyRelease() {
        #expect(SourceSearch.timeout == 120)
        #expect(!AppModel.sourceSearchFound(releases: 0))
        #expect(AppModel.sourceSearchFound(releases: 1))
        #expect(SourceSearch(startedAt: .now, phase: .searching).isSearching)
        #expect(!SourceSearch(startedAt: .now, phase: .found).isSearching)
    }
}
