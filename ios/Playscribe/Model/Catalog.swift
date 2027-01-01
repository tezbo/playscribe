import Foundation

enum OwnershipStatus: String, Codable, CaseIterable, Hashable, Identifiable {
    case owned, wishlist, watching
    var id: String { rawValue }
    var label: String {
        switch self {
        case .owned: "Owned"
        case .wishlist: "Wishlist"
        case .watching: "Watching"
        }
    }
}

enum NotifyLevel: String, Codable, CaseIterable, Hashable, Identifiable {
    case all, major, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "All updates"
        case .major: "Major only"
        case .off: "Off"
        }
    }
}

enum Coverage: String, Codable, Hashable { case full, partial, none }

enum DatePrecision: String, Codable, Hashable { case day, month, quarter, year, tbd }

struct CatalogGame: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var developer: String?
    var publisher: String?
    var platforms: [Platform]
    var releaseDate: String?
    /// How precise `releaseDate` is; year and quarter dates are stored as the period's last day.
    var releasePrecision: DatePrecision?
    /// Earlier PS4 release date for games playable on PS5 before their PS5 release.
    var playableSince: String?
    /// First release on any platform (ISO day) and its platform name, for a game that is out
    /// elsewhere but has no PS5 or PS4 version. Never a TBA (Terry: a released game is not TBA).
    var releasedElsewhere: String?
    var releasedElsewhereOn: String?
    /// The PS5 date is early access with no full release yet.
    var earlyAccess: Bool?
    var igdbID: Int?
    /// Bundled artwork in the asset catalogue.
    var coverAsset: String?
    var heroAsset: String?
    var featureAsset: String?
    /// IGDB image id for covers served from the IGDB CDN.
    var coverImageID: String?
    var tones: [String]?
    var coverage: Coverage
    /// Backdrop artwork per chapter: [wide, tall].
    var chapterArt: [String: [String]]?
    /// The Closed front cover's focal point on the key art (Iris, #467): x and y from 0 to 1, and an optional zoom (1 or
    /// more); nil centres it. A wide image on the tall cover loses most of its width, so an off-centre subject needs this.
    var coverFocus: CoverFocus?
    /// bug-189 (Iris): where the game page's art band crops the key art, 0 (top) to 1; nil is the default 0.3, which keeps faces
    /// and the top of most art. Only for the odd piece of art whose subject sits lower.
    var headerFocusY: Double?
    /// Added by the person: no catalogue record behind it.
    var custom: Bool?
    /// 6a: the publisher's official trailer mp4 (https), played muted and looping on the Closed front cover in Trailer loop
    /// mode, from its source only (docs/api.md `coverLoop`). Nil: the cover shows Key-art motion.
    var coverLoop: String? = nil
    /// Scene 2 (docs/cover-motion-open.md): the official trailer the OPEN-pose outer cover loops, and the part of it to loop.
    /// Separate from `coverLoop` so the Closed cover is unchanged by it (Terry, 15 Dec). Nil: the outer cover uses `coverLoop`.
    var outerLoop: OuterLoop? = nil
    /// bug-308: true when the app holds a live PS5 update for a game whose own date is only a month, a quarter or a year, which proves
    /// the game is out (`AppModel.games` sets it). Nil for every other game.
    var seenOnPS5: Bool? = nil

    struct OuterLoop: Codable, Hashable {
        /// The publisher's official trailer (https), streamed from its source only, like `coverLoop`.
        var url: String
        /// docs/cover-motion.md `startSec`/`endSec`: the playback range, seconds from the start. Optional; see LoopRange.
        var startSec: Double? = nil
        var endSec: Double? = nil
    }

    /// D-12 tile art, in order of preference (docs/api.md): the studio's square cover, else
    /// official key art to crop, else nil (the portrait cover over a blurred fill).
    enum TileArt: Equatable { case square(URL), keyArt(URL) }
    var tileArt: TileArt? {
        guard let id = igdbID, let e = PS5Index.shared.entry(igdb: id) else { return nil }
        if let sq = e.s { return .square(URL(string: "https://images.igdb.com/igdb/image/upload/t_720p/\(sq).jpg")!) }
        if let a = e.a { return .keyArt(URL(string: "https://images.igdb.com/igdb/image/upload/t_720p/\(a).jpg")!) }
        return nil
    }

    /// Official landscape key art from the index (`a`), for stages and art bands.
    var heroArtURL: URL? {
        guard let id = igdbID, let a = PS5Index.shared.entry(igdb: id)?.a else { return nil }
        return URL(string: "https://images.igdb.com/igdb/image/upload/t_1080p/\(a).jpg")
    }

    /// The IGDB cover: the record's own image id, else the PS5 index's by igdbID. A catalogue record with no bundled cover
    /// (Astro Bot, Ghost of Yōtei) kept the plate's initial on its Library tile while its page showed the index art (Terry, beta 3).
    var coverURL: URL? {
        (coverImageID ?? igdbID.flatMap { PS5Index.shared.entry(igdb: $0)?.c })
            .map { URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\($0).jpg")! }
    }

    /// The PS5 launched on 12 Nov 2020; no "on PS5" date can be earlier.
    static let ps5Launch = "2020-11-12".isoDay!

    /// The date line for a catalogue game: its native PS5 release, else when it became playable
    /// on PS5 through its PS4 version. Dates before the PS5 launch are never shown.
    var ps5DateLine: String? {
        if earlyAccess == true { return "Early access" }
        if let line = notOnPS5Line { return line }
        // bug-148 (Iris): a game the player typed in has no date to wait for; "Release date TBA" made it look broken.
        if isAddedByYou { return Self.addedByYou }
        if releasePrecision == .tbd || releaseDate == nil && playableSince == nil { return "Release date TBA" }
        // GR-5: a future date never says "Released", and says only as much as is known.
        if releaseState() == .upcoming, let d = releaseDate?.isoDay { return Self.outLine(d, precision: releasePrecision ?? .day) }
        if let line = wasExpectedLine { return line }
        if let d = releaseDate?.isoDay, let p = releasePrecision, p != .day, d >= Self.ps5Launch {
            return "Released " + Self.period(d, p)
        }
        let launch = Self.ps5Launch
        if let d = releaseDate?.isoDay, d >= launch, playableSince.flatMap(\.isoDay).map({ $0 >= launch && $0 < d }) != true {
            // An older game's native PS5 edition (it had an earlier PS4 release) vs a PS5 first.
            if let b = playableSince?.isoDay, b < d { return "PS5 version since \(d.shortDay)" }
            return "Released \(d.shortDay)"
        }
        if let b = playableSince?.isoDay { return Self.playsLine(since: b) }
        if let d = releaseDate?.isoDay, d < launch { return Self.playsLine(since: nil) }
        return nil
    }

    /// bug-148: added by hand from Add's "Add … yourself" (its id is "custom-<time>"), with no date of its own. The PS Plus lineup's
    /// invented store-set titles are `custom` too, but nobody added them (screen diffs at 01519b1).
    var isAddedByYou: Bool { custom == true && id.hasPrefix("custom-") && releaseDate == nil && playableSince == nil }
    static let addedByYou = "Added by you"

    /// bug-148 (Iris): a name typed all in lowercase is saved in title case ("dome keeper" → "Dome Keeper"); small joining words stay
    /// lowercase unless first. Any other casing is the player's own ("eFootball", "NBA 2K26") and is kept.
    static func titleCased(_ typed: String) -> String {
        let name = typed.trimmingCharacters(in: .whitespaces)
        guard name == name.lowercased(), name != name.uppercased() else { return name }
        let small: Set<String> = ["a", "an", "and", "at", "for", "in", "of", "on", "or", "the", "to"]
        return name.split(separator: " ", omittingEmptySubsequences: true).enumerated().map { i, w in
            let word = String(w)
            return i > 0 && small.contains(word) ? word : word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// bug-148: the words of a name for matching a typed one: lowercase letters and digits, everything else a space.
    static func matchKey(_ name: String) -> String {
        String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }).split(separator: " ").joined(separator: " ")
    }

    /// bug-148 (Iris, pick B): the game a typed name means, from games the feed knows but search may lack (Upcoming, release day).
    static func typedMatch(_ typed: String, in games: [CatalogGame]) -> CatalogGame? {
        let key = matchKey(typed)
        guard !key.isEmpty else { return nil }
        // Only a single match is offered (Iris): two games with that name would make the question a guess.
        let found = games.filter { matchKey($0.name) == key }
        return found.count == 1 ? found[0] : nil
    }

    /// "Plays on PS5 since Mar 2021" for a date on or after the PS5 launch (never a future one);
    /// otherwise "Plays on PS5 as the PS4 version". A pre-launch PS4 date is never shown.
    static func playsLine(since b: Date?) -> String {
        guard let b, b >= ps5Launch, b <= .now else { return "Plays on PS5 as the PS4 version" }
        return "Plays on PS5 since " + b.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).month(.abbreviated).year())
    }

    /// Out elsewhere, not on PS5 or PS4: "Not on PS5 (PC, 2012)". Nil when the game has a PS5 or PS4
    /// release, or no release anywhere (that one is genuinely TBA).
    var notOnPS5Line: String? {
        guard releaseDate?.isoDay == nil, playableSince?.isoDay == nil,
              let o = releasedElsewhere?.isoDay, o <= .now else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        let year = cal.component(.year, from: o)
        // "PC (Microsoft Windows)" reads "PC": drop the parenthetical.
        let platform = releasedElsewhereOn.map { String($0.split(separator: "(").first ?? "").trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        return "Not on PS5 (" + [platform, String(year)].compactMap { $0 }.joined(separator: ", ") + ")"
    }

    /// A PS4-only game that plays on PS5: no PS5 release date, but not "TBA".
    var playsOnPS5AsPS4: Bool { releasePrecision != .tbd && releaseDate?.isoDay == nil && playableSince?.isoDay != nil }

    /// "Out 19 Nov" this year, "Out 19 Nov 2027" for a later year; "Coming Nov 2026",
    /// "Coming Q2 2027" or "Coming 2027" when only the month, quarter or year is known (GR-5).
    static func outLine(_ d: Date, precision: DatePrecision = .day) -> String {
        switch precision {
        case .day:
            let sameYear = Date.sameUTCYear(d, .now)
            return "Out " + (sameYear ? d.dayMonth : d.shortDay)
        case .tbd: return "Release date TBA"
        default: return "Coming " + period(d, precision)
        }
    }

    /// "Nov 2026", "Q2 2027" or "2027".
    static func period(_ d: Date, _ p: DatePrecision) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        let year = cal.component(.year, from: d), month = cal.component(.month, from: d)
        switch p {
        case .month: return d.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: .gmt).month(.abbreviated).year())
        case .quarter: return "Q\((month - 1) / 3 + 1) \(year)"
        case .year: return "\(year)"
        case .day: return d.shortDay
        case .tbd: return "TBA"
        }
    }

    /// "Nov\u{00A0}2026", "Q4\u{00A0}2026" or "2026" for a date known only to its month, quarter or year; nil for an exact day. Such a date is stored as the
    /// period's last day, so a place that prints a day asks this first: 31 Dec is not when the game came out (bug-307).
    static func vague(_ d: Date, _ p: DatePrecision?) -> String? {
        switch p {
        case .month, .quarter, .year: return period(d, p ?? .day).replacingOccurrences(of: " ", with: "\u{00A0}")
        case .day, .tbd, nil: return nil
        }
    }
    var hasVagueDate: Bool { releasePrecision == .month || releasePrecision == .quarter || releasePrecision == .year }
    var vagueRelease: String? { releaseDate?.isoDay.flatMap { Self.vague($0, releasePrecision) } }

    /// bug-149: the one rule for "is the game out", read by the stage eyebrow, the tile line, the date line, the Upcoming lists and
    /// the sorts, so no place says "Not out yet" while another says "Out today". A release date is a UTC calendar day (r060-utc-day-labels):
    /// the day is out from its UTC midnight, and `outToday` for the rest of that UTC day (day precision only; a month, quarter or year
    /// is never "today"). nil when the game has no date.
    /// bug-308 (Nadia): time passing never makes a game out. One known only to a month, a quarter or a year is `periodPassed` once that
    /// period ends, "Was expected Q4 2026", until it has a live PS5 update or an exact day.
    nonisolated enum ReleaseState: Equatable { case upcoming, outToday, out, periodPassed }

    func releaseState(now: Date = .now) -> ReleaseState? {
        releaseDate?.isoDay.map { Self.releaseState(day: $0, precision: releasePrecision, seenOnPS5: seenOnPS5 == true, now: now) }
    }

    /// "Was expected Q4 2026" (Ezra); nil for every other state.
    var wasExpectedLine: String? {
        guard releaseState() == .periodPassed, let when = vagueRelease else { return nil }
        return "\(ReleaseWord.wasExpected) \(when)"
    }

    /// The word before a release date, on tiles, cards and in VoiceOver.
    nonisolated enum ReleaseWord {
        static let released = "Released", expected = "Expected", wasExpected = "Was expected"
        static func of(_ s: ReleaseState?) -> String {
            switch s {
            case .out, .outToday: released
            case .periodPassed: wasExpected
            case .upcoming, nil: expected
            }
        }
    }

    /// The rule itself, for a caller that already holds the day (the Library's sort key).
    nonisolated static func releaseState(day d: Date, precision: DatePrecision?, seenOnPS5: Bool = false, now: Date) -> ReleaseState {
        // A date is held at 12:00 UTC (isoDay), so compare UTC days, not instants: the whole release day is out from its UTC midnight.
        // 86 400 s from the epoch, no calendar: this runs in the sort, off the main actor.
        let day = (d.timeIntervalSince1970 / 86_400).rounded(.down), today = (now.timeIntervalSince1970 / 86_400).rounded(.down)
        if day > today { return .upcoming }
        switch precision ?? .day {
        case .day:
            return day == today ? .outToday : .out
        case .month, .quarter, .year:
            if seenOnPS5 { return .out }
            return day == today ? .upcoming : .periodPassed   // the period's last day still belongs to it
        case .tbd:
            return .out
        }
    }

    var isUpcoming: Bool { releaseState() == .upcoming }

    /// The Upcoming tile's date line (Ezra's copy): "Out today" on the release day, otherwise the date line ("Out" only for dated, near
    /// releases). A date is one unit: "Out" may drop to its own line, but "5 Feb 2027" never splits (Quinn, #357).
    func upcomingTileLine(now: Date = .now) -> String {
        if releaseState(now: now) == .outToday { return "Out today" }
        let line = ps5DateLine ?? "Date to be announced"
        if line == "Release date TBA" { return "Date to be announced" }
        if line.hasPrefix("Out ") { return "Out " + line.dropFirst(4).replacingOccurrences(of: " ", with: "\u{00A0}") }
        return line
    }

    /// The Upcoming stage's eyebrow and date line: "Not out yet" with the date, or "Out today" over the title and then the day itself
    /// ("15 Dec", the short form used elsewhere; Iris on #985) on the release day, never "Out today" twice (bug-149).
    /// "Was expected Q4 2026" stands alone (Ezra, bug-308): "Not out yet" is more than anyone knows.
    func upcomingStage(now: Date = .now) -> (eyebrow: String?, line: String) {
        if releaseState(now: now) == .outToday { return ("Out today", releaseDate?.isoDay?.dayMonthOrYear(now: now) ?? "Out today") }
        if releaseState(now: now) == .periodPassed { return (nil, ps5DateLine ?? "Date to be announced") }
        return ("Not out yet", ps5DateLine ?? "Date to be announced")
    }

    /// The Upcoming tab's stage and lists: not out yet, or out today (the day it arrives it says so and leaves the list tomorrow).
    var isOnUpcomingList: Bool { releaseState() == .upcoming || releaseState() == .outToday }

    /// GR-1: when the game is (or will be) out on PS5, for games with no notes yet.
    var ps5AvailabilityLine: String {
        if let line = notOnPS5Line { return line }
        if isAddedByYou { return Self.addedByYou }
        // A PS4-only game that plays on PS5 has no PS5 date, and is not "TBA" (Terry: PS4 games on PS5 count).
        if playsOnPS5AsPS4, let b = playableSince?.isoDay { return Self.playsLine(since: b) }
        guard releasePrecision != .tbd, let d = releaseDate?.isoDay else { return "Release date TBA" }
        if d > .now || releaseState() == .upcoming { return Self.outLine(d, precision: releasePrecision ?? .day) }
        if let line = wasExpectedLine { return line }
        if let p = releasePrecision, p != .day, d >= Self.ps5Launch { return "Out on PS5 since " + Self.period(d, p) }
        let since = max(d, Self.ps5Launch)
        return "Out on PS5 since \(since.shortDay)"
    }

    /// copy-alerts-offer-and-about-wording (Aiko 15, Iris 2b A): About text written before release ("an upcoming open-world…")
    /// reads wrong under "Out on PS5 since …". Once the game is out, only the word "upcoming" goes, in the first sentence only;
    /// "an upcoming" becomes "a" or "an" by the next word. Everything else is the text as served.
    func aboutText(_ summary: String, now: Date = .now) -> String {
        guard !isAddedByYou, releasePrecision != .tbd, let d = releaseDate?.isoDay, d <= now,
              releaseState(now: now) != .upcoming, releaseState(now: now) != .periodPassed else { return summary }
        return Self.withoutUpcoming(summary)
    }

    static func withoutUpcoming(_ text: String) -> String {
        let end = text.range(of: ". ")?.lowerBound ?? text.endIndex
        var first = String(text[..<end])
        guard first.range(of: "upcoming ", options: .caseInsensitive) != nil else { return text }
        let vowel: (Character?) -> Bool = { $0.map { "aeiouAEIOU".contains($0) } ?? false }
        // "an upcoming X" / "a upcoming X": the article follows X.
        while let r = first.range(of: #"\b([Aa])n? upcoming (?=\S)"#, options: .regularExpression) {
            let capital = first[r].first == "A"
            let next = first[r.upperBound...].first
            first.replaceSubrange(r, with: (capital ? "A" : "a") + (vowel(next) ? "n " : " "))
        }
        // "Upcoming X" opening the sentence: X takes the capital.
        if first.hasPrefix("Upcoming "), let next = first.dropFirst(9).first {
            first = String(next).uppercased() + first.dropFirst(10)
        }
        first = first.replacingOccurrences(of: #"\b[Uu]pcoming "#, with: "", options: .regularExpression)
        return first + text[end...]
    }

    /// The tile form of the availability line (D-12): month and year, never a day.
    var ps5ShortLine: String {
        if notOnPS5Line != nil { return "Not on PS5" }
        if playsOnPS5AsPS4 { return "Plays on PS5" }
        guard releasePrecision != .tbd, let d = releaseDate?.isoDay else { return "Date TBA" }
        if d > .now || releaseState() == .upcoming { return Self.outLine(d, precision: releasePrecision ?? .day) }
        if let line = wasExpectedLine { return line }
        let since = max(d, Self.ps5Launch)
        return "On PS5 since " + since.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).month(.abbreviated).year())
    }

    /// Key art for stages and the Continue tile, falling back to the cover.
    var keyArtAsset: String? { featureAsset ?? heroAsset ?? coverAsset }
}

struct BookEntry: Codable, Hashable, Identifiable {
    enum Chapter: String, Codable, Hashable { case world, companion }
    var id: String
    var gameID: String
    var chapter: Chapter
    var section: String
    var title: String
    var body: String
    var spoiler: Bool
    var verification: String
}

struct GalleryItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, Hashable { case artwork, video }
    var id: String
    var gameID: String
    var kind: Kind
    var asset: String
    var title: String
    var alt: String
    var href: String?

    /// The YouTube video ID from `href`: youtube.com (or a *.youtube.com host) /watch?v=, /embed/ or /shorts/, or youtu.be/.
    /// Nil for anything else, and then the row is not a button.
    var youtubeID: String? { href.flatMap(YouTubeLink.id(from:)) }
}

/// R-11 (Terry, 20 Nov: "all videos playing inside our own player from now on"): the video ID in a YouTube link, so any such link
/// the app is asked to open plays in our player instead of the YouTube app.
enum YouTubeLink {
    /// youtube.com (or a *.youtube.com host) /watch?v=, /embed/, /shorts/ or /live/, or youtu.be/. Nil for anything else.
    nonisolated static func id(from href: String) -> String? {
        guard let c = URLComponents(string: href), let host = c.host?.lowercased() else { return nil }
        let path = c.path.split(separator: "/").map(String.init)
        if host == "youtu.be" { return path.first.flatMap { $0.isEmpty ? nil : $0 } }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") else { return nil }
        if path.count >= 2, ["embed", "shorts", "live"].contains(path[0]) { return path[1].isEmpty ? nil : path[1] }
        return c.queryItems?.first { $0.name == "v" }?.value.flatMap { $0.isEmpty ? nil : $0 }
    }
    nonisolated static func id(from url: URL) -> String? { id(from: url.absoluteString) }
}

struct CollectionEntry: Codable, Hashable {
    var gameID: String
    var status: OwnershipStatus
    var addedAt: Date
    /// s-09-play-status: what the player told us about playing this game. nil = never asked or skipped (`unset`); older saves have no key.
    var play: PlayStatus?
    /// "Still playing?" was asked or dismissed for this game: it is asked once, ever.
    var stillPlayingAsked: Bool?
    /// bug-finish-date-never-given (Jun's Leah, candidate 2): true only when the player answered "When did you stop?" or "When did you finish?". A break or
    /// finish with no answer keeps the tap's moment as `since` (the comeback page counts from it) but the status line names no month.
    /// Older saves have no key and can't tell an answer from a tap, so they read as unanswered ("A year or more" excepted: it is the epoch).
    var playDated: Bool?

    init(gameID: String, status: OwnershipStatus, addedAt: Date, play: PlayStatus? = nil, stillPlayingAsked: Bool? = nil, playDated: Bool? = nil) {
        self.gameID = gameID; self.status = status; self.addedAt = addedAt; self.play = play; self.stillPlayingAsked = stillPlayingAsked
        self.playDated = playDated
    }

    /// bug-finish-date-never-given: the game page's status line; a month only when the player gave one.
    var playStatusLine: String { playStatus.ownedLine(dated: playDated == true) }

    /// Only an Owned game has a play status; Wishlist and Watching read as unset whatever was stored.
    var playStatus: PlayStatus { status == .owned ? (play ?? .unset) : .unset }
}

/// Why the player stopped (s-09-play-status): optional, only ever from the player's own tap.
nonisolated enum BreakReason: String, Codable, CaseIterable, Hashable, Identifiable {
    // Order is the order of the chips (bug-214: stuck and other added; raw values of the first three are already stored).
    case bug, waitingForContent, stuck, drifted, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .bug: "A bug or crash"
        case .waitingForContent: "Waiting for new content"
        case .stuck: "Got stuck or found it too hard"
        case .drifted: "Just drifted off"
        case .other: "Something else"
        }
    }
    /// bug-164 (Jun, Takashi): the reason after the date on the game page's status line, so the player sees it was heard
    /// ("Owned, taking a break since Oct 2026, waiting for new content"). bug-214 (Iris): stuck reads "after getting stuck";
    /// "something else" adds none, the status line ends at the date.
    var statusClause: String? {
        switch self {
        case .bug: "after a bug or crash"
        case .waitingForContent: "waiting for new content"
        case .stuck: "after getting stuck"
        case .drifted: "drifted off"
        case .other: nil
        }
    }
    /// The line under the comeback stage (Ezra, 18 Dec; bug-214): what we heard, in the player's terms. A drift or "something else"
    /// gets no line at all. It never says the game got easier.
    var comebackLine: String? {
        switch self {
        case .bug: "You took a break because of a bug or crash."
        case .waitingForContent: "You were waiting for new content."
        case .stuck: "You got stuck or found it too hard."
        case .drifted, .other: nil
        }
    }
    /// The quiet line the comeback page shows back ("You took a break for a bug or crash.").
    var sentence: String? {
        switch self {
        case .bug: "a bug or crash"
        case .waitingForContent: "new content"
        case .stuck: "getting stuck"
        case .drifted: "no particular reason"
        case .other: nil
        }
    }
}

/// We ask, never guess: Playscribe never infers a break, it only records what the player chose.
nonisolated enum PlayStatus: Codable, Hashable {
    case unset
    case playing
    case onBreak(reason: BreakReason?, since: Date)
    case finished(since: Date)

    /// The three chips of "Playing it now?" and the Play status menu.
    nonisolated enum Choice: String, CaseIterable, Identifiable {
        case playing, onBreak, finished
        var id: String { rawValue }
        var label: String {
            switch self { case .playing: "Playing now"; case .onBreak: "Taking a break"; case .finished: "Finished" }
        }
    }

    var choice: Choice? {
        switch self {
        case .unset: nil
        case .playing: .playing
        case .onBreak: .onBreak
        case .finished: .finished
        }
    }

    var reason: BreakReason? {
        if case let .onBreak(reason, _) = self { return reason }
        return nil
    }

    /// The new status for a tapped chip; tapping the chosen one again clears it. A break keeps its earlier reason and date.
    func toggling(_ c: Choice, now: Date = .now) -> PlayStatus {
        if choice == c { return .unset }
        switch c {
        case .playing: return .playing
        case .onBreak: return .onBreak(reason: nil, since: now)
        case .finished: return .finished(since: now)
        }
    }

    /// The same break with another reason (tapping the chosen reason again clears it). Not a break: unchanged.
    func choosing(_ r: BreakReason) -> PlayStatus {
        guard case let .onBreak(old, since) = self else { return self }
        return .onBreak(reason: old == r ? nil : r, since: since)
    }

    /// s-09-break-since-when (Iris, comeback spec "When did you stop?"): an optional estimate that back-dates a break or a finish,
    /// so a player who adds or marks a game they stopped long ago sees "Since your break" at once. No chip: `since` stays today.
    nonisolated enum StopEstimate: Int, CaseIterable, Identifiable {
        case month = 1, threeMonths = 3, sixMonths = 6, yearOrMore = 12
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .month: "About a month ago"
            case .threeMonths: "About 3 months ago"
            case .sixMonths: "About 6 months ago"
            case .yearOrMore: "A year or more"
            }
        }
        /// `now` less this many months (UTC calendar, as release dates). "A year or more" has no date (bug-214, Jun's Aiko: 14 months
        /// became exactly a year and the older updates fell off): it is `PlayStatus.openEnded`, which counts every update held.
        func date(from now: Date) -> Date {
            if self == .yearOrMore { return PlayStatus.openEnded }
            var cal = Calendar(identifier: .gregorian); cal.timeZone = .gmt
            return cal.date(byAdding: .month, value: -rawValue, to: now) ?? now
        }
    }

    /// bug-214: the `since` of "A year or more": the Unix epoch, before every update, so the comeback page and alert count all of them.
    /// Words that name the date never print it: see `isOpenEnded`.
    nonisolated static let openEnded = Date(timeIntervalSince1970: 0)
    var isOpenEnded: Bool { since == Self.openEnded }

    /// The row's question: "When did you stop?" on a break, "When did you finish?" when finished, nil otherwise.
    var stopQuestion: String? {
        switch self {
        case .onBreak: "When did you stop?"
        case .finished: "When did you finish?"
        default: nil
        }
    }

    /// bug-235: the Add sheet's folded row once every play question on screen is answered, when then why, as on the game page (Iris; words
    /// Ezra's, 1 Jan): "Taking a break for a year or more, after getting stuck", "Finished about 3 months ago", "Playing now". Nil while
    /// one is still open (no choice, or no answer to when).
    func answeredSummary(now: Date = .now) -> String? {
        guard let c = choice else { return nil }
        if c == .playing { return c.label }
        guard let e = stopEstimate(now: now) else { return nil }
        let length = switch e {
        case .month: "about a month"
        case .threeMonths: "about 3 months"
        case .sixMonths: "about 6 months"
        case .yearOrMore: "a year or more"
        }
        if c == .finished { return "\(c.label) \(length) ago" }
        return (["\(c.label) for \(length)"] + [reason?.statusClause].compactMap { $0 }).joined(separator: ", ")
    }

    /// bug-164 (Iris): what the rail's Status button adds after the ownership ("Status: Owned, taking a break").
    var spokenClause: String {
        switch self {
        case .unset: ""
        case .playing: ", playing now"
        case .onBreak: ", taking a break"
        case .finished: ", finished"
        }
    }

    var since: Date? {
        switch self {
        case let .onBreak(_, s), let .finished(s): s
        default: nil
        }
    }

    /// The estimate this status was back-dated with today, if any (same UTC day as `now` less its months). After a day passes nothing
    /// shows as chosen, and the stored month-only date stands.
    func stopEstimate(now: Date = .now) -> StopEstimate? {
        guard let since else { return nil }
        if isOpenEnded { return .yearOrMore }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .gmt
        return StopEstimate.allCases.first { cal.isDate(since, inSameDayAs: $0.date(from: now)) }
    }

    /// The same break or finish back-dated by `e`; choosing the chosen estimate again clears it (since = today). Reason kept.
    func choosing(_ e: StopEstimate, now: Date = .now) -> PlayStatus {
        let since = stopEstimate(now: now) == e ? now : e.date(from: now)
        switch self {
        case let .onBreak(r, _): return .onBreak(reason: r, since: since)
        case .finished: return .finished(since: since)
        default: return self
        }
    }

    /// "Owned", "Owned, playing now", "Owned, taking a break since Aug 2026", "Owned, finished in Oct 2026" (UTC month, as release dates).
    /// bug-finish-date-never-given: `dated` false (the player left "When did you stop/finish?" unanswered) names no month: "Owned, taking a break",
    /// "Owned, finished". "A year or more" is always an answer, so it keeps its words.
    func ownedLine(dated: Bool = true, monthFormat: (Date) -> String = PlayStatus.monthYear) -> String {
        switch self {
        case .unset: "Owned"
        case .playing: "Owned, playing now"
        case let .onBreak(reason, since):
            "Owned, taking a break\(since == Self.openEnded ? " for over a year" : dated ? " since \(monthFormat(since))" : "")\(reason?.statusClause.map { ", \($0)" } ?? "")"
        case let .finished(since): since == Self.openEnded ? "Owned, finished over a year ago" : dated ? "Owned, finished in \(monthFormat(since))" : "Owned, finished"
        }
    }

    /// bug-finish-date-never-given: whether a newly set status carries the player's own answer to "When did you stop/finish?". A status with the same
    /// `since` as before (only the reason changed) keeps the earlier flag; otherwise it is dated only if `since` is one of today's
    /// answers (`stopEstimate`), never the tap's own moment or a date Playscribe inferred.
    func datedAfterSet(from old: PlayStatus, wasDated: Bool, now: Date = .now) -> Bool {
        guard let since else { return false }
        if old.since == since { return wasDated }
        return stopEstimate(now: now) != nil
    }

    nonisolated static func monthYear(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = .gmt; f.dateFormat = "MMM yyyy"
        return f.string(from: d)
    }

    /// "Still playing <Game>?": 3 PS5 updates in a row unopened, the first at least 21 days ago, asked once per game.
    static let stillPlayingUnopened = 3
    static let stillPlayingDays = 21
    /// `updates` are the game's live PS5 update dates, newest first; `opened` says whether each was opened in Playscribe.
    nonisolated static func stillPlayingDue(status: PlayStatus, asked: Bool, updates: [(at: Date, opened: Bool)], now: Date = .now) -> Date? {
        guard status == .playing, !asked else { return nil }
        let run = updates.prefix(stillPlayingUnopened)
        guard run.count == stillPlayingUnopened, run.allSatisfy({ !$0.opened }), let first = run.last?.at else { return nil }
        return now.timeIntervalSince(first) >= Double(stillPlayingDays) * 86_400 ? first : nil
    }
}

/// Everything bundled with the app. The backend replaces releases and the catalogue later.
struct Fixtures {
    var games: [CatalogGame]
    var seedCollection: [CollectionEntry]
    var releases: [Release]
    var book: [BookEntry]
    var gallery: [GalleryItem]

    static let shared: Fixtures = load()

    private struct CatalogFile: Decodable {
        var games: [CatalogGame]
        var seedCollection: [CollectionEntry]
    }

    private static func load() -> Fixtures {
        let catalog: CatalogFile = decode("catalog")
        let book: [BookEntry] = decode("book")
        return Fixtures(
            games: catalog.games.map { var g = $0; g.name = DisplayText.curly(g.name); g.developer = DisplayText.curly(g.developer); g.publisher = DisplayText.curly(g.publisher); return g },
            seedCollection: catalog.seedCollection,
            releases: decode("releases"),
            // GR-2: the game book is a PS5 page, so PC-only help (GPU crashes, frame generation) stays out.
            book: book.filter { !PCOnly.matches($0.title + " " + $0.body) },
            gallery: decode("gallery")
        )
    }

    static func decode<T: Decodable>(_ name: String) -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            fatalError("Missing bundled \(name).json")
        }
        do {
            return try JSONCoding.decoder.decode(T.self, from: Data(contentsOf: url))
        } catch {
            fatalError("Bundled \(name).json does not decode: \(error)")
        }
    }
}

nonisolated enum JSONCoding {
    nonisolated(unsafe) static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        // The feed writes fractional seconds ("2026-10-22T09:17:48.000Z"); fixtures don't.
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(s, strategy: .iso8601) { return date }
            if let date = try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()
    nonisolated(unsafe) static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

// MARK: - PS5 catalogue search (IGDB snapshot bundled as ps5-index.json)

struct PS5Index {
    struct Entry: Decodable {
        var i: Int
        var n: String
        var d: String?
        /// The earlier PS4 release, when the game was playable on PS5 before its native release.
        var b: String?
        /// First release on any platform, and that platform's name, when the game is out
        /// elsewhere with no PS5 or PS4 version.
        var o: String?
        var ow: String?
        /// `d` is early access, beta or alpha with no full release yet.
        var e: Bool?
        /// The full release date, when `d` was early access.
        var f: String?
        /// Precision of `d`: month, quarter, year or tbd; absent means an exact day.
        var q: String?
        var v: String?
        var p: String?
        var c: String?
        var t: [String]?
        /// The studio's square cover (IGDB image id), rare.
        var s: String?
        /// Official landscape key art (IGDB image id), for a square crop.
        var a: String?
        /// Search aliases players type ("GTA V", "FF7", "COD"), matched like the name but only when the name did not match.
        var k: [String]?
    }
    private struct File: Decodable { var count: Int; var games: [Entry] }

    let entries: [Entry]
    private let folded: [String]
    private let foldedAliases: [[String]]

    static let shared = PS5Index()

    private init() {
        let file: File = Fixtures.decode("ps5-index")
        // Names, developers and publishers are shown, so they read like text in code: curly apostrophes (copy-lint-feed-strings).
        entries = file.games.map { var e = $0; e.n = DisplayText.curly(e.n); e.v = DisplayText.curly(e.v); e.p = DisplayText.curly(e.p); return e }
        folded = file.games.map { Self.fold($0.n) }
        foldedAliases = file.games.map { ($0.k ?? []).map { Self.fold($0) } }
    }

    var count: Int { entries.count }

    private static let igdbLookup: [Int: Int] = Dictionary(
        PS5Index.shared.entries.enumerated().map { ($1.i, $0) }, uniquingKeysWith: { a, _ in a })
    private var byIGDB: [Int: Int] { PS5Index.igdbLookup }

    func entry(igdb: Int) -> Entry? { byIGDB[igdb].map { entries[$0] } }

    /// Apostrophes players leave out: "assassins creed" must find "Assassin’s Creed" (bug-115), so they join their word
    /// instead of splitting it. Every other mark (colon, hyphen, full stop, ampersand) is a space.
    nonisolated private static let apostrophes: Set<Character> = ["'", "\u{2019}", "\u{2018}", "\u{02BC}", "\u{00B4}", "`"]

    nonisolated static func fold(_ s: String) -> String {
        let plain = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        let mapped = plain.compactMap { c -> Character? in apostrophes.contains(c) ? nil : c.isLetter || c.isNumber ? c : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// The folded text with its spaces gone, so "spiderman" finds "Spider-Man" and "farcry" finds "Far Cry" (bug-115).
    static func squashed(_ folded: String) -> String { folded.replacingOccurrences(of: " ", with: "") }

    /// Best matches, most relevant first: whole name, prefix, word prefix, substring; ties keep popularity order, except that
    /// the editions of one yearly series in the same tier take their slots newest released first (bug-105).
    func search(_ query: String, limit: Int = 30, now: Date = .now) -> [CatalogGame] {
        let q = Self.fold(query)
        guard q.count >= 2 else { return [] }
        let qs = Self.squashed(q)
        var scored: [(Int, Int)] = []
        for (k, name) in folded.enumerated() {
            var score = name == q ? 0 : name.hasPrefix(q) ? 1 : name.contains(" " + q) ? 2 : name.contains(q) ? 3 : -1
            // Typed without the name's own spaces or hyphens ("spiderman", "farcry 6"): a substring hit, after real ones.
            if score < 0, qs.count >= 4, Self.squashed(name).contains(qs) { score = 3 }
            // Aliases ("GTA", "AC") only count when the name itself did not match. An alias equal to the query or starting
            // with it ranks like a name prefix, so "ac" finds Assassin's Creed above substring hits; word-prefix aliases rank last.
            if score < 0 {
                for a in foldedAliases[k] {
                    let s = a == q || a.hasPrefix(q) ? 1 : a.contains(" " + q) ? 4 : -1
                    if s >= 0 { score = score < 0 ? s : min(score, s) }
                }
            }
            if score >= 0 { scored.append((score, k)) }
        }
        scored.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        return releasedFirst(newestEditionFirst(scored, now: now), now: now).prefix(limit).map { game(entries[$0.1]) }
    }

    /// Within one relevance tier a game that is out keeps its popularity slot ahead of one not out yet, for every title and
    /// not only yearly editions (bug-122: "god of war" listed the unreleased God of War Laufey above Ragnarök). Undated games
    /// count as out, since the index leaves old games undated. Order inside each group is unchanged.
    private func releasedFirst(_ scored: [(Int, Int)], now: Date) -> [(Int, Int)] {
        let today = now.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        func notOut(_ k: Int) -> Bool {
            guard let d = (entries[k].f ?? entries[k].d).map({ String($0.prefix(10)) }) else { return false }
            return d > today
        }
        var out: [(Int, Int)] = []
        var i = 0
        while i < scored.count {
            var j = i
            while j < scored.count, scored[j].0 == scored[i].0 { j += 1 }
            let tier = scored[i..<j]
            out += tier.filter { !notOut($0.1) } + tier.filter { notOut($0.1) }
            i = j
        }
        return out
    }

    /// The series a yearly edition belongs to: its folded name without the trailing year ("ea sports fc" for EA Sports FC 27,
    /// "nba 2k" for NBA 2K27, "football manager" for Football Manager 2024). Only a final
    /// 2-digit or 4-digit year from 2000 to 2040, optionally after "2k", counts, so numbered sequels (Resident Evil 4, Grand Theft Auto V, UFC 6) keep their popularity order.
    static func yearlySeries(_ folded: String) -> String? {
        let words = folded.split(separator: " ")
        guard words.count > 1, var last = words.last else { return nil }
        var prefix = ""
        if last.hasPrefix("2k") { prefix = "2k"; last = last.dropFirst(2) }
        guard last.count == 2 || last.count == 4, last.allSatisfy(\.isASCII), let n = Int(last) else { return nil }
        let year = n < 100 ? 2000 + n : n
        guard (2000...2040).contains(year) else { return nil }
        return (words.dropLast().joined(separator: " ") + " " + prefix).trimmingCharacters(in: .whitespaces)
    }

    /// Within one relevance tier, the hits from one yearly series keep the tier's slots but fill them newest released first
    /// (by release day), then editions not out yet by date, then undated ones. Players of FC, NBA 2K, Madden, MLB The Show, F1
    /// or NHL want this year's game (bug-105, Jun as Takashi: "ea sports fc" listed FC 26 above FC 27).
    private func newestEditionFirst(_ scored: [(Int, Int)], now: Date) -> [(Int, Int)] {
        let today = now.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        var groups: [String: [Int]] = [:]
        for (pos, hit) in scored.enumerated() {
            if let series = Self.yearlySeries(folded[hit.1]) { groups["\(hit.0) \(series)", default: []].append(pos) }
        }
        /// 0 = out by today (exact day), 1 = coming or only a month, quarter or year known, 2 = no date.
        func rank(_ k: Int) -> (bucket: Int, day: String) {
            let e = entries[k]
            guard let d = (e.f ?? e.d).map({ String($0.prefix(10)) }) else { return (2, "") }
            let exact = e.f != nil || (e.q ?? "day") == "day"
            return (exact && d <= today ? 0 : 1, d)
        }
        func before(_ a: Int, _ b: Int) -> Bool {
            let ra = rank(a), rb = rank(b)
            if ra.bucket != rb.bucket { return ra.bucket < rb.bucket }
            if ra.day != rb.day { return ra.bucket == 0 ? ra.day > rb.day : ra.day < rb.day }
            return a < b
        }
        var out = scored
        for slots in groups.values where slots.count > 1 {
            let ordered = slots.map { scored[$0].1 }.sorted(by: before)
            for (slot, k) in zip(slots, ordered) { out[slot].1 = k }
        }
        return out
    }

    /// Titles that start with `letter` ("A" to "Z", or "#" for digits and symbols), in popularity order.
    func titles(startingWith letter: String, limit: Int = 60) -> [CatalogGame] {
        var out: [CatalogGame] = []
        for (k, name) in folded.enumerated() where LetterIndex.matches(name, letter) {
            out.append(game(entries[k]))
            if out.count >= limit { break }
        }
        return out
    }

    func popular(limit: Int) -> [CatalogGame] {
        entries.prefix(limit).map(game)
    }

    func game(_ e: Entry) -> CatalogGame {
        CatalogGame(
            id: "igdb-\(e.i)", name: e.n, developer: e.v, publisher: e.p, platforms: [.ps5],
            releaseDate: e.f ?? e.d, releasePrecision: e.f != nil ? .day : DatePrecision(rawValue: e.q ?? "day"), playableSince: e.b, releasedElsewhere: e.o, releasedElsewhereOn: e.ow, earlyAccess: e.e == true && e.f == nil, igdbID: e.i, coverImageID: e.c, tones: e.t, coverage: .none
        )
    }
}
