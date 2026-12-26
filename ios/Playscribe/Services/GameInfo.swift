import Foundation
import Observation

/// Every game's basics (docs/api.md `info/<n>.json`): description, storyline, genres, first
/// release and YouTube videos with the launch trailer first, so no game page is ever blank.
struct GameBasics: Codable, Hashable {
    /// A genre as shown: curly apostrophes, like every other word in the app ("Hack and slash/Beat ’em up").
    static func displayGenre(_ g: String) -> String { DisplayText.curly(g) }
    /// The same basics with curly genre names, so the Library menu, the capsules, the filter and a saved choice all agree.
    func curlyGenres() -> GameBasics { var c = self; c.genres = genres?.map(Self.displayGenre); return c }

    struct Video: Codable, Hashable { var youtubeId: String; var name: String }
    var summary: String?
    var storyline: String?
    var genres: [String]?
    var firstRelease: String?
    var videos: [Video]?
    /// `trophies` and `maps`: a trophy list and a map page a person opened and confirmed for this game (registry only, never
    /// derived), for Companion's link rows. Absent for most games.
    struct Links: Codable, Hashable { var official: URL?; var patchNotes: URL?; var trophies: URL? = nil; var maps: URL? = nil }
    var links: Links?
    struct Similar: Codable, Hashable { var igdbId: Int; var name: String; var coverId: String? }
    /// Up to 8 related games (feed `similar`); nil on older data.
    var similar: [Similar]?
    /// Companion base info (docs/api.md `info/<n>.json`, companion-igdb-base): IGDB's own names for game modes, themes and franchises, and
    /// the time to beat in hours to the nearest tenth. Each is absent where the feed has nothing, so older data decodes as before.
    var modes: [String]?
    var themes: [String]?
    var franchises: [String]?
    /// IGDB's time to beat, hours to the nearest tenth; each key only where IGDB has it ("hastily" is the rushed run).
    struct TimeToBeat: Codable, Hashable { var hastily: Double?; var normally: Double?; var completely: Double? }
    var timeToBeat: TimeToBeat?
    /// World entries for a few games (docs/api.md `info/<n>.json` `world`, s-world-lite-03): the same shape as a hand-written World entry
    /// without chapter and game. Absent where the game has none.
    struct WorldEntry: Codable, Hashable {
        var id = ""
        var section = ""
        var title = ""
        var body = ""
        /// `official` or `database`; anything else never shows (CompanionModel.sourceLabel).
        var verification = ""
        var spoiler = false

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decode(String.self, forKey: .id)) ?? ""
            section = (try? c.decode(String.self, forKey: .section)) ?? ""
            title = (try? c.decode(String.self, forKey: .title)) ?? ""
            body = (try? c.decode(String.self, forKey: .body)) ?? ""
            verification = (try? c.decode(String.self, forKey: .verification)) ?? ""
            spoiler = (try? c.decode(Bool.self, forKey: .spoiler)) ?? false
        }

        /// A Companion World entry for this game; nil for an entry with no id, title or body, so a half-written one never shows.
        func entry(gameID: String) -> BookEntry? {
            guard !id.isEmpty, !title.isEmpty, !body.isEmpty else { return nil }
            return BookEntry(id: "world-\(gameID)-\(id)", gameID: gameID, chapter: .world, section: section, title: title, body: body,
                             spoiler: spoiler, verification: verification)
        }
    }
    var world: [WorldEntry]?
    /// s-11a (#1081): landscape stills, screenshots first (up to 8) then key art (up to 4); absent where IGDB has none.
    struct Still: Codable, Hashable { var imageId: String; var kind: String }
    var stills: [Still]?
}

@MainActor @Observable
final class GameInfoStore {
    static let shared = GameInfoStore()
    private(set) var basics: [Int: GameBasics] = [:]
    @ObservationIgnored private var loaded: Set<Int> = []
    @ObservationIgnored private let created = Date.now
    /// Shards whose last fetch failed: the page shows "Details need a connection" with Retry.
    private(set) var failedShards: Set<Int> = []

    private struct Shard: Codable { var games: [String: GameBasics] }

    private static func cacheURL(_ shard: Int) -> URL { URL.cachesDirectory.appending(path: "info-\(shard).json") }

    /// Loads the shard for this game: the cached copy first, then a refresh from the feed.
    func load(igdbID: Int) async {
        let shard = igdbID % 100
        if let raw = try? Data(contentsOf: Self.cacheURL(shard)) { merge(raw) }
        guard !loaded.contains(shard), let base = FeedClient.baseURL else { return }
        loaded.insert(shard)
        guard let (data, response) = try? await URLSession.shared.data(from: base.appending(path: "info/\(shard).json")),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            loaded.remove(shard)
            failedShards.insert(shard)
            return
        }
        failedShards.remove(shard)
        try? data.write(to: Self.cacheURL(shard), options: .atomic)
        merge(data)
    }

    private func merge(_ raw: Data) {
        guard let shard = try? JSONDecoder().decode(Shard.self, from: raw) else { return }
        #if INTERNAL
        // QA (INTERNAL): `-qaStillsAfter <seconds>` keeps every game's feed stills back until that long after launch, then merges
        // them, so the News lead can be shot before and after its stills arrive in one launch.
        let wait = UserDefaults.standard.double(forKey: "qaStillsAfter") - Date.now.timeIntervalSince(created)
        if wait > 0 { Task { try? await Task.sleep(for: .seconds(wait)); merge(raw) } }
        #endif
        for (key, value) in shard.games {
            guard let id = Int(key) else { continue }
            var b = Self.qaLinks(value.curlyGenres())
            #if INTERNAL
            if wait > 0 { b.stills = nil }
            #endif
            basics[id] = qaWorld(id, b)
        }
    }

    /// QA (INTERNAL, `-qaRoute world/<game>/<premise|entries>`, s-world-lite-03): invented premise and World entries for one game, so
    /// the Setting and premise block and the World entries can be shot with no network. Kept here so a later feed load keeps them.
    @ObservationIgnored private var qaWorldOverlay: [Int: (summary: String, world: [GameBasics.WorldEntry]?)] = [:]

    func qaSetWorld(igdbID: Int, premiseOnly: Bool) {
        #if INTERNAL
        let long = "QA text, not real game material. A line about the setting and its people that runs long enough to wrap onto several lines at the largest text size, so every word can be checked whole and nothing is cut by the fold."
        func entry(_ id: String, _ section: String, _ title: String, _ body: String, _ v: String) -> GameBasics.WorldEntry {
            var e = GameBasics.WorldEntry(); e.id = id; e.section = section; e.title = title; e.body = body; e.verification = v; return e
        }
        qaWorldOverlay[igdbID] = (
            "QA premise, not real game material. " + long,
            premiseOnly ? nil : [
                entry("qa-1", "Lore", "QA lore entry", long, "official"),
                entry("qa-2", "Locations", "QA place entry", "QA text. A short place entry.", "database"),
                entry("qa-3", "Characters", "QA character entry", long, "database"),
                entry("qa-4", "Factions", "QA faction entry", "QA text. A short faction entry.", "official"),
            ])
        basics[igdbID] = qaWorld(igdbID, basics[igdbID] ?? GameBasics())
        #endif
    }

    private func qaWorld(_ id: Int, _ b: GameBasics) -> GameBasics {
        guard let o = qaWorldOverlay[id] else { return b }
        var b = b
        b.summary = o.summary
        b.world = o.world
        return b
    }

    /// QA (INTERNAL): `-qaCompanionLinks YES` gives every game a Trophies and a Maps link (the two sites' home pages, not a
    /// per-game page), so Companion's link rows can be shot. Real rows come only from the registry.
    private static func qaLinks(_ b: GameBasics) -> GameBasics {
        #if INTERNAL
        var b = b
        // `-qaCompanionFacts all|modes`: invented base facts for every game (all four, or only Modes), so At a glance can be shot with no network.
        switch UserDefaults.standard.string(forKey: "qaCompanionFacts") {
        case "all": b.timeToBeat = .init(hastily: 14.6, normally: 21.6, completely: 60.2); b.modes = ["Single player", "Co-operative"]; b.franchises = ["The Dawnwalker"]; b.themes = ["Fantasy", "Action", "Open world"]
        case "modes": b.timeToBeat = nil; b.modes = ["Single player"]; b.franchises = nil; b.themes = nil
        default: break
        }
        guard UserDefaults.standard.bool(forKey: "qaCompanionLinks") else { return b }
        var links = b.links ?? GameBasics.Links()
        links.trophies = URL(string: "https://www.playstationtrophies.org/")
        links.maps = URL(string: "https://mapgenie.io/")
        b.links = links
        return b
        #else
        return b
        #endif
    }
}
