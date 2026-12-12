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
        #expect(!AppModel.sourceSearchFound(ps5Updates: 0))
        #expect(AppModel.sourceSearchFound(ps5Updates: 1))
        #expect(SourceSearch(startedAt: .now, phase: .searching).isSearching)
        #expect(!SourceSearch(startedAt: .now, phase: .found).isSearching)
    }

    /// Nadia: "This can take up to N minutes." must match the real timeout; the number changes, never the sentence.
    @Test func theWaitSentenceMatchesTheRealTimeout() {
        #expect(SourceCopy.wait == "This can take up to \(Int(SourceSearch.timeout / 60)) minutes.")
        #expect(SourceCopy.wait == "This can take up to 2 minutes.")
        #expect(SourceCopy.waitAfter == 10)
    }

    @Test func theWordsAreTheAgreedOnesWithNoPromise() {
        #expect(SourceCopy.searching == "Looking for PS5 updates…")
        #expect(SourceCopy.failed == "Couldn’t look for PS5 updates.")
        let now = Date()
        let line = SourceCopy.nothing(checkedAt: now.addingTimeInterval(-60), now: now)
        #expect(line == "No PS5 updates found yet. Checked 1 min ago.")
        for words in [SourceCopy.searching, SourceCopy.wait, SourceCopy.failed, line] {
            #expect(!words.localizedCaseInsensitiveContains("soon"))
            #expect(!words.contains("will"))
            #expect(!words.contains("We’ll"))
        }
    }

    /// The 2-minute timeout always lands on a fallback, never a spinner: at the limit the phase is not .searching.
    @Test func foundIsNotShownAndFallbacksAre() {
        #expect(!SourceSearch(startedAt: .now, phase: .found).isShown)
        #expect(SourceSearch(startedAt: .now, phase: .nothingFound(checkedAt: .now)).isShown)
        #expect(SourceSearch(startedAt: .now, phase: .requestFailed).isShown)
        #expect(!SourceSearch(startedAt: .now, phase: .nothingFound(checkedAt: .now)).isSearching)
    }

    @Test func spokenStatesAreOneSentenceEach() {
        #expect(SourceSearchLine.spoken(.searching, showWait: false) == "Looking for PS5 updates…")
        #expect(SourceSearchLine.spoken(.searching, showWait: true) == "Looking for PS5 updates… This can take up to 2 minutes.")
        #expect(SourceSearchLine.spoken(.requestFailed, showWait: false) == "Couldn’t look for PS5 updates.")
    }
}

/// Iris on #732: the deck card keeps its title and drops the wait line; the tile swaps its words for a glass from AX3.
struct SourceOnAddLayoutTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test func theDeckCardDropsTheWaitLineAndKeepsItsTitle() throws {
        let deck = try source("LatestUpdatesDeck.swift")
        #expect(deck.components(separatedBy: "touchable: false, showsWait: false").count == 3)   // both uses
        #expect(deck.contains(".layoutPriority(1)"))
    }

    @Test func theTileUsesAGlassFromAX3() throws {
        let tile = try source("LibraryView.swift")
        #expect(tile.contains("typeSize >= .accessibility3"))
        #expect(tile.contains("Image(systemName: \"magnifyingglass\")"))
    }

    @Test("The deck card holds no Retry button; its hint points to the game page (#732)")
    func deckHasNoRetry() throws {
        let line = try source("SourceSearchLine.swift")
        #expect(line.contains("var showsRetry = true"))
        let deck = try source("LatestUpdatesDeck.swift")
        #expect(deck.contains("showsRetry: false"))
        #expect(deck.contains("Opens the game, where you can try again."))
    }
}

@Suite struct SourceOnAddDeckCopyTests {
    @Test("The deck card's nothing-found line drops the Checked time; the page keeps it (#732)")
    func deckLineIsOneSentence() {
        let p = SourceSearch.Phase.nothingFound(checkedAt: .now)
        #expect(SourceSearchLine.words(p, showsChecked: false) == "No PS5 updates found yet.")
        #expect(SourceSearchLine.spoken(p, showWait: false, showsChecked: false) == "No PS5 updates found yet.")
        #expect(SourceSearchLine.words(p).hasPrefix("No PS5 updates found yet. "))
    }
}

/// bug-093: a tracked game added from search must never read "No patch notes yet" on the hero while its notes are loading.
@MainActor
struct HistoryLoadOnAddTests {
    @Test("A held history ends the in-between state; a missing one reads as a failed look, never as no notes (bug-093)")
    func theResultNeverClaimsNoNotes() {
        #expect(AppModel.historyLoadResult(historyHeld: true) == nil)
        #expect(AppModel.historyLoadResult(historyHeld: false) == .requestFailed)
    }

    @Test("The in-between state is the hero's searching line, not the no-release line (bug-093)")
    func theHeroShowsTheSearchingStateInBetween() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hist-\(UUID().uuidString).json"))
        m.sourceSearches["minecraft"] = SourceSearch(startedAt: .now, phase: .searching)
        #expect(m.sourceSearchShown("minecraft"))
        #expect(m.isSearchingSource("minecraft"))
    }

    @Test("A search ends at its deadline even when the polling loop never returns (bug-133)")
    @MainActor func theDeadlineEndsAHungSearch() async throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hist-\(UUID().uuidString).json"))
        m.sourceSearches["gt7"] = SourceSearch(startedAt: .now, phase: .searching)
        m.armSourceDeadline("gt7", after: .milliseconds(50))
        try await Task.sleep(for: .milliseconds(400))
        if case .nothingFound = m.sourceSearches["gt7"]?.phase {} else { Issue.record("still \(String(describing: m.sourceSearches["gt7"]?.phase))") }
    }

    @Test("A Retry's new search is not cut short by the old search's deadline (bug-133)")
    @MainActor func anOldDeadlineLeavesARetryAlone() async throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hist-\(UUID().uuidString).json"))
        m.sourceSearches["gt7"] = SourceSearch(startedAt: .now.addingTimeInterval(-60), phase: .searching)
        m.armSourceDeadline("gt7", after: .milliseconds(100))
        m.sourceSearches["gt7"] = SourceSearch(startedAt: .now, phase: .searching)
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.isSearchingSource("gt7"))
    }
}
