import Foundation

/// Companion scaffold (companion-scaffold, 0.7; structure approved by Terry 13 Nov, scoped by Nadia 29 Nov against the 0.6 page).
/// The Companion section's blocks, in a fixed order: the guide groups, Trophies, Maps, then a Sources footer. About, Story,
/// links, trailers and similar games are not here: What's new and Gallery already show them, so Companion never repeats them.
/// Every slot is evaluated for every game and an empty one renders nothing, so adding a source later changes data only.
/// Pure, so the rules are unit tested apart from the view (CompanionModelTests).
enum CompanionModel {
    /// The guide groups, in order. Hand-written entries map to them by their `section`; Tips is Priya's per-game tips
    /// (s-07-companion-tips-every-game), empty until that feed lands.
    enum Group: String, CaseIterable, Hashable {
        case story, characters, places, howToPlay, tips

        var title: String {
            switch self {
            case .story: "Story and world"
            case .characters: "Characters"
            case .places: "Places"
            case .howToPlay: "How to play"
            case .tips: "Tips"
            }
        }

        /// The group a hand-written entry belongs to, by its `section` (book.json): Lore and Factions are Story and world,
        /// Locations are Places, Mechanics, Tutorials and Help are How to play. Nil for a section we don't know.
        static func of(section: String) -> Group? {
            switch section.lowercased() {
            case "lore", "factions", "story": .story
            case "characters": .characters
            case "locations", "places": .places
            case "mechanics", "tutorials", "help": .howToPlay
            case "tips": .tips
            default: nil
            }
        }
    }

    struct GuideGroup: Hashable, Identifiable {
        var group: Group
        var entries: [BookEntry]
        var id: Group { group }
    }

    /// A link row named by the destination's brand (the V-3 link-row exception), never an address.
    struct LinkRow: Hashable {
        var title: String
        var brand: String
        var url: URL
    }

    /// How a Trophies or Maps slot resolved: the first tier with data wins.
    enum Tier: Hashable {
        /// Tier 1: our own list or map, bundled or in the feed. No game has one yet.
        case own(URL)
        /// Tier 2: a page a person opened and confirmed, from the registry's optional `links.trophies` / `links.maps`.
        case link(LinkRow)
        /// Tier 3: nothing; the slot renders nothing.
        case skipped
    }

    enum Slot: Hashable {
        /// "At a glance" (companion-igdb-base-b, Iris 7 Dec): the game's base facts, the first block, not tappable.
        case glance([Fact])
        /// "Setting and premise" (s-world-lite-03): the game database's own summary of the game, the block after At a glance.
        /// Only where the caller asks for it (`premise: true`): Companion does, the comeback page's world block does not.
        case premise(String)
        case guide(GuideGroup)
        case trophies(Tier)
        case maps(Tier)
        /// The source of every block shown above, and nothing else (Terry, 13 Nov: the page names its sources).
        case sources([String])
    }

    /// Inputs that have no source yet: our own trophy list and map, per game. Nil for every game today.
    struct Owned: Hashable {
        var trophies: URL?
        var map: URL?
    }

    /// Source labels for the footer, by verification tag. Illustrative entries never ship, so they have none.
    static func sourceLabel(verification: String) -> String? {
        switch verification {
        case "official": "Official game material"
        case "secondary": "Press coverage"
        // World entries the feed takes from the game database (s-world-lite-03): the same label as At a glance (V-3, never the database's name).
        case "database": glanceSource
        default: nil
        }
    }

    /// The slots to show, in order. Empty when the game has nothing for any slot (the section then hides).
    /// - entries: the game's hand-written entries (book.json); `illustrative` ones are dropped.
    /// - tips: Priya's tips for the game; empty today.
    /// - links: the game's feed links (`info/<n>.json`); only `trophies` and `maps` are read here.
    static func build(entries: [BookEntry], tips: [BookEntry] = [], links: GameBasics.Links?, owned: Owned = Owned(), info: GameBasics? = nil, premise: Bool = false) -> [Slot] {
        let shippable = (entries + tips).filter { sourceLabel(verification: $0.verification) != nil }
        let glance = facts(info)
        let premiseText = premise ? premiseLine(info) : nil
        var slots: [Slot] = (glance.isEmpty ? [] : [.glance(glance)]) + (premiseText.map { [Slot.premise($0)] } ?? []) + Group.allCases.compactMap { g in
            let inGroup = shippable.filter { Group.of(section: $0.section) == g }
            return inGroup.isEmpty ? nil : .guide(GuideGroup(group: g, entries: inGroup))
        }
        let trophies = tier(own: owned.trophies, link: links?.trophies, title: "Trophies")
        let maps = tier(own: owned.map, link: links?.maps, title: "Map")
        if trophies != .skipped { slots.append(.trophies(trophies)) }
        if maps != .skipped { slots.append(.maps(maps)) }
        guard !slots.isEmpty else { return [] }

        var sources: [String] = []
        func add(_ s: String?) { if let s, !sources.contains(s) { sources.append(s) } }
        for slot in slots {
            switch slot {
            case .glance, .premise: add(glanceSource)
            case .guide(let g): g.entries.forEach { add(sourceLabel(verification: $0.verification)) }
            case .trophies(let t), .maps(let t):
                switch t {
                case .own: add("Official game material")
                case .link(let row): add(row.brand)
                case .skipped: break
                }
            case .sources: break
            }
        }
        slots.append(.sources(sources))
        return slots
    }

    /// The block's heading and the one line under it, Ezra's finals (design/0.8-copy/world-entries-25dec.md, 25 Dec).
    static let premiseHeading = "Setting and premise"
    static let premiseIntro = "The setting and how the game begins."

    /// The game's premise: the feed's `summary` (never `storyline`, which carries plot), trimmed, curly, or nil when there is none.
    static func premiseLine(_ info: GameBasics?) -> String? {
        guard let text = info?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return DisplayText.curly(text)
    }

    /// One line of a game's base facts: a label and its value, as the Companion's "At a glance" block would show them.
    struct Fact: Hashable {
        var label: String; var value: String
        /// A second line in secondary text under the value (Time to beat: the rushed and complete runs), where the feed has them.
        var detail: String? = nil
    }

    /// The Sources footer's name for the base facts (V-3: never the database's own name).
    static let glanceSource = "Game database"

    /// The base facts the feed carries for every game, in Iris's fixed order: Time to beat, Modes, Franchise, Themes. A fact with no
    /// data is left out, so a game with none gives an empty list (the block then renders nothing; never blank, never a placeholder).
    static func facts(_ info: GameBasics?) -> [Fact] {
        guard let info else { return [] }
        func list(_ v: [String]?) -> String? {
            let names = (v ?? []).map { DisplayText.curly($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            return names.isEmpty ? nil : names.joined(separator: ", ")
        }
        var out: [Fact] = []
        if let t = info.timeToBeat, let f = timeFact(t) { out.append(f) }
        if let m = list(info.modes) { out.append(Fact(label: "Modes", value: m)) }
        if let f = list(info.franchises) { out.append(Fact(label: info.franchises?.count == 1 ? "Franchise" : "Franchises", value: f)) }
        if let t = list(info.themes) { out.append(Fact(label: "Themes", value: t)) }
        return out
    }

    /// "About 22 hours" for the normal run, with "Rushed about 15 hours, everything about 60 hours" under it where IGDB has either of
    /// the others; with only those, that line alone (Iris, 7 Dec).
    static func timeFact(_ t: GameBasics.TimeToBeat) -> Fact? {
        func has(_ h: Double?) -> Double? { h.flatMap { $0 > 0 ? $0 : nil } }
        func about(_ h: Double) -> String { let v = timeToBeat(h); return v == "Under an hour" ? "under an hour" : v.prefix(1).lowercased() + v.dropFirst() }
        var parts: [String] = []
        if let r = has(t.hastily) { parts.append("Rushed \(about(r))") }
        if let c = has(t.completely) { parts.append("everything \(about(c))") }
        let detail = parts.isEmpty ? nil : parts.joined(separator: ", ")
        if let n = has(t.normally) { return Fact(label: "Time to beat", value: timeToBeat(n), detail: detail) }
        return detail.map { Fact(label: "Time to beat", value: $0) }
    }

    /// Whole hours, never a false precision: "About 22 hours", "About 1 hour", "Under an hour" (Iris, 7 Dec).
    static func timeToBeat(_ hours: Double) -> String {
        if hours < 1 { return "Under an hour" }
        let n = Int(hours.rounded())
        return "About \(n) \(n == 1 ? "hour" : "hours")"
    }

    /// How VoiceOver reads a row, as one element: "Time to beat, about 22 hours".
    static func spoken(_ f: Fact) -> String {
        "\(f.label), \(f.value.prefix(1).lowercased() + f.value.dropFirst())" + (f.detail.map { ". \($0)" } ?? "")
    }

    /// Tier 1 (our own), else tier 2 (a confirmed link to a site we can name), else skipped. A link to a host we can't
    /// name by brand is skipped, never shown as an address or as "the developer's site".
    static func tier(own: URL?, link: URL?, title: String) -> Tier {
        if let own { return .own(own) }
        if let link, link.scheme == "https", let brand = LinkHost.name(link) {
            return .link(LinkRow(title: "\(title) on \(brand)", brand: brand, url: link))
        }
        return .skipped
    }
}

/// Companion tips from the feed (s-07-tips-app-wire). `games/<id>.json` carries `tips: [{ release, text }]`: one plain line an agent
/// wrote from one official note line of that release (docs/companion-tips.md). The feed publishes only tips whose release's live
/// PS5 row is official or reported; the app checks again against the history it holds, so a row that has since moved, or a
/// release it no longer has, never shows a tip (Nadia, 7 Dec: official or reported only; PC-only never).
nonisolated struct CompanionTip: Codable, Hashable {
    var release: String
    var text: String

    /// The tips that may show for this game, as Companion entries in the Tips group, in feed order. Each tip's release must be in
    /// `releases` with a live PS5 row that is official or reported. The entry is tagged official: its words come from the
    /// studio's own notes, so the Sources footer reads "Official game material" (V-3: no source name).
    /// A stable id for a tip (bookmarks keep it across launches and feed runs): its release and an FNV-1a hash of its text.
    static func id(_ release: String, _ text: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "tip-\(release)-\(String(h, radix: 16))"
    }

    static func entries(gameID: String, tips: [CompanionTip], releases: [Release]) -> [BookEntry] {
        let byID = Dictionary(releases.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        return tips.compactMap { tip in
            let text = tip.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text).inserted,
                  let row = byID[tip.release]?.ps5, row.status == .live,
                  row.verification == .official || row.verification == .reported else { return nil }
            return BookEntry(id: id(tip.release, text), gameID: gameID, chapter: .companion, section: "tips",
                             title: text, body: "", spoiler: false, verification: "official")
        }
    }
}

