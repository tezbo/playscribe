import Testing
@testable import Playscribe

/// The "No updates yet" line states a fact and promises nothing, in every pose and for any game (copy-promise-debt-17, Ezra; it once
/// promised an alert only for a library game in Tabletop, Iris #511 follow-up).
struct NoUpdatesCopyTests {
    @Test func noUpdatesLinePromisesNothing() {
        #expect(NoUpdatesLine.checkedCopy(tabletop: true, inLibrary: true) == "No updates yet.")
        #expect(NoUpdatesLine.checkedCopy(tabletop: true, inLibrary: false) == "No updates yet.")
        #expect(NoUpdatesLine.checkedCopy(tabletop: false, inLibrary: true) == "No updates yet.")
        #expect(NoUpdatesLine.checkedCopy(tabletop: false, inLibrary: false) == "No updates yet.")
    }
}
