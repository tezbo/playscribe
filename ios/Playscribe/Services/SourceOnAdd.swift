import Foundation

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
        guard NotificationService.appCallsEnabled,
              let url = NotificationService.relayURL?.appending(path: "v1/sources/check") else { return .failed }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body(igdbID: igdbID)
        guard let (_, response) = try? await NotificationService.session.data(for: request),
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
    }
    var startedAt: Date
    var phase: Phase

    var isSearching: Bool { phase == .searching }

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
        return !feedTracksGame(game.id) && (gameReleases[game.id] ?? []).isEmpty
    }

    func startSourceSearch(_ game: CatalogGame) {
        guard NotificationService.appCallsEnabled, needsSourceSearch(game), let igdb = game.igdbID else { return }
        sourceSearchTasks[game.id]?.cancel()
        let id = game.id
        sourceSearches[id] = SourceSearch(startedAt: .now, phase: .searching)
        sourceSearchTasks[id] = Task { [weak self] in
            // Failed: nothing was asked, so go back to the page's ordinary line rather than claim a search.
            if case .failed = await SourceCheckClient.request(igdbID: igdb) {
                self?.sourceSearches[id] = nil
                return
            }
            await self?.pollSourceSearch(id)
        }
    }

    /// Refreshes the feed until the game's updates arrive or the timeout passes.
    private func pollSourceSearch(_ id: String) async {
        let started = sourceSearches[id]?.startedAt ?? .now
        while !Task.isCancelled {
            await refreshFeed()
            await refreshHistories([id])
            if Self.sourceSearchFound(releases: releases(id).count) {
                finishSourceSearch(id, .found)
                return
            }
            if Date.now.timeIntervalSince(started) >= SourceSearch.timeout { break }
            try? await Task.sleep(for: SourceSearch.interval)
        }
        if !Task.isCancelled { finishSourceSearch(id, .nothingFound(checkedAt: .now)) }
    }

    static func sourceSearchFound(releases: Int) -> Bool { releases > 0 }

    private func finishSourceSearch(_ id: String, _ phase: SourceSearch.Phase) {
        sourceSearches[id]?.phase = phase
        sourceSearchTasks[id] = nil
        guard phase == .found else { return }
        // The found state is shown for a beat, then the page is simply the game's updates.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.sourceSearches[id]?.phase == .found { self?.sourceSearches[id] = nil }
        }
    }

    func isSearchingSource(_ gameID: String) -> Bool { sourceSearches[gameID]?.isSearching == true }
}
