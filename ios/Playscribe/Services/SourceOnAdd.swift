import Foundation
import SwiftUI

/// Source on add (0.7 story s-07-source-on-add, app part): a game the player adds that the feed has no page for is read now
/// instead of waiting for the slow rotation. docs/api.md "Source on add".
///
/// Privacy: the request carries the game's IGDB id and nothing else. No device key, no token, no follow record, so the relay
/// stores nothing about this device, and a 400 comes back for any other field (the backend checks that too).
enum SourceCheckClient {
    /// The only field the relay accepts.
    struct Body: Encodable { var igdbId: Int }

    enum Outcome: Equatable {
        /// 202: the Feed will read the game's sources and publish, normally within a few minutes.
        case queued
        /// 429: the game was checked in the last 10 minutes, or a limit was hit. The feed may already hold the answer.
        case rateLimited(retryAfter: Int?)
        /// Anything else, or no relay: nothing was asked, so nothing is claimed.
        case failed
    }

    static func body(igdbID: Int) -> Data { (try? JSONEncoder().encode(Body(igdbId: igdbID))) ?? Data() }

    static func outcome(status: Int, retryAfter: String?) -> Outcome {
        switch status {
        case 200..<300: .queued
        case 429: .rateLimited(retryAfter: retryAfter.flatMap(Int.init))
        default: .failed
        }
    }

    @discardableResult
    static func request(igdbID: Int) async -> Outcome {
        guard PushRegistrar.appCallsEnabled,
              let url = PushRegistrar.relayURL?.appending(path: "v1/sources/check") else { return .failed }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body(igdbID: igdbID)
        guard let (_, response) = try? await PushRegistrar.session.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        return outcome(status: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }
}

/// Where one added game's search stands. Kept in memory for the session only: a relaunch shows what the feed holds.
struct SourceSearch: Equatable {
    enum Phase: Equatable {
        /// Asked, reading now.
        case searching
        /// Its updates arrived.
        case found
        /// The 2 minutes passed with nothing: the plain fallback with the time of the last look. No promise.
        case nothingFound(checkedAt: Date)
        /// The app's own request failed (the player's connection): "Couldn’t look for PS5 updates." with Retry.
        case requestFailed
    }
    var startedAt: Date
    var phase: Phase

    var isSearching: Bool { phase == .searching }
    /// Whether the page, card or tile shows this state (found hands over to the game's own updates).
    var isShown: Bool { phase != .found }

    /// How long the app keeps asking the feed before it says plainly that nothing was found.
    static let timeout: TimeInterval = 120
    /// The pause between feed refreshes while searching.
    static let interval: Duration = .seconds(8)
}

extension AppModel {
    /// Whether adding this game should start a search: it names an IGDB game, the feed's index has been seen and has no page for
    /// it, and no history is held. (A tracked game with no notes is the honest-miss states' job, not this one's.)
    func needsSourceSearch(_ game: CatalogGame) -> Bool {
        guard game.igdbID != nil, feedIndexGames != nil else { return false }
        // bug-150: the index already lists a sourceless game (patchSource false: the Call of Duty games); searching for two minutes
        // would only end where it starts, so it says "can’t get PS5 updates" at once (Jun: "Looking for…" at 16 s, then a different line).
        if hasNoPatchSource(game.id) { return false }
        return !feedTracksGame(game.id) && (gameReleases[game.id] ?? []).isEmpty
    }

    func startSourceSearch(_ game: CatalogGame) {
        guard PushRegistrar.appCallsEnabled, needsSourceSearch(game), let igdb = game.igdbID else { return }
        sourceSearchTasks[game.id]?.cancel()
        let id = game.id
        sourceSearches[id] = SourceSearch(startedAt: .now, phase: .searching)
        armSourceDeadline(id)
        sourceSearchTasks[id] = Task { [weak self] in
            // Failed: nothing was asked, so the state says so, with Retry, and claims no search.
            if case .failed = await SourceCheckClient.request(igdbID: igdb) {
                self?.finishSourceSearch(id, .requestFailed)
                return
            }
            await self?.pollSourceSearch(id)
        }
    }

    /// Whether an added game needs its history fetched now: the feed follows it, but none is held yet (bug-093: a tracked game
    /// added from search showed "No patch notes yet" on the hero until the next refresh, while its page already had notes).
    func needsHistoryLoad(_ game: CatalogGame) -> Bool {
        // Jun's Leah, c689dd1a: only the feed's history counts as held. Bundled releases (Dawnwalker's Update 1.1) are a starting point, not
        // the newest update, so a bundled game added from search used to skip this and led its cover with a stale update until a restart.
        guard gameReleases[game.id] == nil else { return false }
        if feedTracksGame(game.id) { return true }
        // bug-199 (Jun, beta 6): a game the feed lists with no notes source (Gran Turismo 7, Astro Bot) can still hold PS5 rows the press
        // reports. feedTracksGame reads "no" until such a history is held, so its history was never fetched on add and the tile, deck card
        // and hero said "Can’t get PS5 updates" while the page, which loads it, showed Update 1.71. Fetch it too; an empty history
        // still reads "Can’t get".
        let igdb = game.igdbID
        return feedIndexGames?.contains { ($0.id == game.id || (igdb != nil && $0.igdbId == igdb)) && $0.patchSource == false } ?? false
    }

    /// What the in-between state becomes once the history fetch returns: a held history ends it (the updates show, or the
    /// honest "No patch notes yet" for a game that truly has none); no history means the fetch failed, so say that.
    static func historyLoadResult(historyHeld: Bool) -> SourceSearch.Phase? { historyHeld ? nil : .requestFailed }

    /// bug-093: show the searching state on the hero, tile and page while the added game's history loads, then settle it.
    func startHistoryLoad(_ game: CatalogGame) {
        guard PushRegistrar.appCallsEnabled, needsHistoryLoad(game) else { return }
        let id = game.id
        sourceSearchTasks[id]?.cancel()
        sourceSearches[id] = SourceSearch(startedAt: .now, phase: .searching)
        armSourceDeadline(id)
        sourceSearchTasks[id] = Task { [weak self] in
            guard let self else { return }
            await self.refreshHistories([id])
            guard !Task.isCancelled else { return }
            self.sourceSearchTasks[id] = nil
            if let phase = Self.historyLoadResult(historyHeld: self.gameReleases[id] != nil) {
                // The index (read just now) does not follow this game after all: it is a source-on-add game, so search as one.
                if !self.feedTracksGame(id), self.feedIndexGames != nil {
                    self.sourceSearches[id] = nil
                    self.startSourceSearch(game)
                } else {
                    self.finishSourceSearch(id, phase)
                }
            } else {
                self.sourceSearches[id] = nil
            }
        }
    }

    /// bug-133 (Jun, beta 3): the 2 minutes are counted by the clock, not by the polling loop. A feed or history request that hangs
    /// kept the loop from ever reaching its own timeout check, so Gran Turismo 7 and Astro Bot could read "Looking for PS5 updates…"
    /// for good. This ends THIS search (matched by its start time, so a Retry's new search is not cut short) with the plain
    /// "No PS5 updates found yet" and stops the stuck task.
    func armSourceDeadline(_ id: String, after: Duration = .seconds(SourceSearch.timeout)) {
        guard let started = sourceSearches[id]?.startedAt else { return }
        Task { [weak self] in
            try? await Task.sleep(for: after)
            guard let self, let now = self.sourceSearches[id], now.startedAt == started, now.isSearching else { return }
            self.sourceSearchTasks[id]?.cancel()
            self.finishSourceSearch(id, self.deadlinePhase(id))
        }
    }

    /// The state a search ends in when its time is up. A game that holds bundled releases but no feed history asked for it and got no
    /// answer: that is a failed look ("Couldn’t look for PS5 updates."), never "No PS5 updates found yet" under an update it shows.
    func deadlinePhase(_ id: String, now: Date = .now) -> SourceSearch.Phase {
        gameReleases[id] == nil && !ps5Releases(id).isEmpty ? .requestFailed : .nothingFound(checkedAt: now)
    }

    /// Refreshes the feed until the game's updates arrive or the timeout passes.
    private func pollSourceSearch(_ id: String) async {
        let started = sourceSearches[id]?.startedAt ?? .now
        while !Task.isCancelled {
            await refreshFeed()
            await refreshHistories([id])
            if Self.sourceSearchFound(ps5Updates: ps5Releases(id).count) {
                finishSourceSearch(id, .found)
                return
            }
            if Date.now.timeIntervalSince(started) >= SourceSearch.timeout { break }
            try? await Task.sleep(for: SourceSearch.interval)
        }
        if !Task.isCancelled { finishSourceSearch(id, .nothingFound(checkedAt: .now)) }
    }

    /// Found means PS5 updates: a game whose only releases are PC ones is still, plainly, "No PS5 updates found yet".
    static func sourceSearchFound(ps5Updates: Int) -> Bool { ps5Updates > 0 }

    func retrySourceSearch(_ id: String) {
        guard let g = game(id) else { return }
        sourceSearches[id] = nil
        // A tracked game whose history failed to load asks for that history again; any other asks the search again.
        if needsHistoryLoad(g) { startHistoryLoad(g) } else { startSourceSearch(g) }
    }

    /// Whether this game's page, card or tile shows a source-on-add state right now.
    func sourceSearchShown(_ gameID: String) -> Bool { sourceSearches[gameID]?.isShown == true }

    /// What VoiceOver announces on each change: one sentence, the singular for one update, the game's own title.
    func sourceSearchAnnouncement(_ id: String, _ phase: SourceSearch.Phase) -> String {
        switch phase {
        case .found:
            let n = ps5Releases(id).count
            return "Found \(n) PS5 update\(n == 1 ? "" : "s") for \(gameDisplayName(id))."
        case .nothingFound: return "No PS5 updates found yet."
        case .requestFailed: return SourceCopy.failed
        case .searching: return SourceCopy.searching
        }
    }

    func finishSourceSearch(_ id: String, _ phase: SourceSearch.Phase) {
        sourceSearches[id] = SourceSearch(startedAt: sourceSearches[id]?.startedAt ?? .now, phase: phase)
        sourceSearchTasks[id] = nil
        AccessibilityNotification.Announcement(sourceSearchAnnouncement(id, phase)).post()
        guard phase == .found else { return }
        // The found state is shown for a beat, then the page is simply the game's updates.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.sourceSearches[id]?.phase == .found { self?.sourceSearches[id] = nil }
        }
    }

    func isSearchingSource(_ gameID: String) -> Bool { sourceSearches[gameID]?.isSearching == true }
}

/// The agreed words (Iris and Ezra, Nadia's no-promise sign, 2 Dec): what is happening now, never what will happen.
enum SourceCopy {
    static let searching = "Looking for PS5 updates…"
    /// Describes the check, so the number is the real timeout (SourceSearch.timeout, 120 s). Change the number, never the sentence.
    static let wait = "This can take up to \(Int(SourceSearch.timeout / 60)) minutes."
    /// After this many seconds of searching the second line shows.
    static let waitAfter: TimeInterval = 10
    static let failed = "Couldn’t look for PS5 updates."
    static func nothing(checkedAt: Date, now: Date = .now) -> String { "No PS5 updates found yet. \(AppModel.checkedSentence(checkedAt, now: now))" }
    static func nothingSpoken(checkedAt: Date, now: Date = .now) -> String { "No PS5 updates found yet. \(AppModel.checkedSentenceSpoken(checkedAt, now: now))" }
}
