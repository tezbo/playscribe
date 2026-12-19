import Foundation
import Testing
@testable import Playscribe

/// bug-192: News said "check your connection" on every game with a good connection. A view leaving mid-download cancelled the
/// load and the cancellation was recorded as a failure. Cancellation is never a failure, and only a lost connection blames it.
@Suite struct NewsFailureTests {
    @Test func cancellationIsNeverAFailure() {
        #expect(NewsStore.failure(for: CancellationError()) == nil)
        #expect(NewsStore.failure(for: URLError(.cancelled)) == nil)
    }

    @Test func noConnectionBlamesTheConnection() {
        for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost] {
            #expect(NewsStore.failure(for: URLError(code)) == .offline)
        }
        #expect(NewsStore.failureText(.offline) == "Couldn’t load news. Check your connection and try again.")
    }

    @Test func otherFailuresDoNotBlameTheConnection() {
        #expect(NewsStore.failure(for: URLError(.badServerResponse)) == .other)
        #expect(NewsStore.failure(for: DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "x"))) == .other)
        #expect(!NewsStore.failureText(.other).contains("connection"))
    }
}
