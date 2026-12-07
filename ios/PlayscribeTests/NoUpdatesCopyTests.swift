import Testing
@testable import Playscribe

/// The "No PS5 updates found yet" line (bug-104, Ezra; it was "No updates yet.", which read as "this game has not been patched") states a fact and promises nothing, in every pose and for any game (copy-promise-debt-17, Ezra; it once
/// promised an alert only for a library game in Tabletop, Iris #511 follow-up).
struct NoUpdatesCopyTests {
    @Test func noUpdatesLinePromisesNothing() {
        for (tabletop, inLibrary) in [(true, true), (true, false), (false, true), (false, false)] {
            #expect(NoUpdatesLine.checkedCopy(tabletop: tabletop, inLibrary: inLibrary) == "No PS5 updates found yet.")
        }
    }
}
