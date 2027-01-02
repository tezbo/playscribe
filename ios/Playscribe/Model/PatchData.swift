import Foundation

// The patch data contract shared with the backend. See docs/ps5-patch-data.md.
// Field names and cases follow that spec exactly; the few app-only fields are optional
// so records from the backend decode without them.

nonisolated enum Platform: String, Codable, CaseIterable, Hashable {
    case ps5, xboxSeries, switch2, pc

    var label: String {
        switch self {
        case .ps5: "PS5"
        case .xboxSeries: "Xbox Series X|S"
        case .switch2: "Nintendo Switch 2"
        case .pc: "PC"
        }
    }
}

nonisolated enum ReleaseKind: String, Codable, Hashable {
    case dayOne, hotfix, patch, major, silent

    var label: String {
        switch self {
        case .dayOne: "Day-one patch"
        case .hotfix: "Hotfix"
        case .patch: "Patch"
        case .major: "Major update"
        case .silent: "Silent update"
        }
    }

    /// "Major only" notifications cover major updates and day-one patches (N-3).
    var countsAsMajor: Bool { self == .major || self == .dayOne }
}

nonisolated enum KindBasis: String, Codable, Hashable { case studio, inferred }

nonisolated enum Trust: String, Codable, Hashable { case official, secondary }

nonisolated enum Verification: String, Codable, Hashable, Comparable {
    /// A person confirmed it against an official post that names this platform.
    case official
    /// Press only.
    case reported
    /// Extracted automatically, not confirmed yet.
    case pending
    /// A Steam patch with no word on PS5, taken as out on PS5 too (Steam rule, 27 Oct).
    case assumed

    /// Unknown values from a newer feed decode as pending rather than failing the whole feed.
    init(from decoder: Decoder) throws {
        self = Verification(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .pending
    }

    private var rank: Int { switch self { case .pending: 0; case .reported: 1; case .assumed: 2; case .official: 3 } }
    static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
}

nonisolated enum PlatformStatus: String, Codable, Hashable { case live, announced, notPlanned, unknown }

nonisolated struct Field<T: Codable & Hashable>: Codable, Hashable {
    var value: T
    var verification: Verification
    var sourceID: String
    var checkedAt: Date

    enum CodingKeys: String, CodingKey { case value, verification, sourceID = "sourceId", checkedAt }
}

nonisolated struct NoteItem: Codable, Hashable {
    init(text: String, platforms: [Platform]? = nil, ps5ProOnly: Bool = false, spoiler: Bool? = nil) {
        self.text = text; self.platforms = platforms; self.ps5ProOnly = ps5ProOnly; self.spoiler = spoiler
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = DisplayText.curly(try c.decode(String.self, forKey: .text))
        platforms = try c.decodeIfPresent([Platform].self, forKey: .platforms)
        ps5ProOnly = try c.decodeIfPresent(Bool.self, forKey: .ps5ProOnly) ?? false
        spoiler = try c.decodeIfPresent(Bool.self, forKey: .spoiler)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        pcOnly = try c.decodeIfPresent(Bool.self, forKey: .pcOnly) ?? false
        note = ((try? c.decodeIfPresent(Bool.self, forKey: .note)) ?? nil) ?? false
    }

    /// bug-188 (product owner, beta 5; Priya and Theo, rule on the card): a technical line is never a story spoiler, even after a
    /// warning. It is a heading-style line ("Performance & Stability", "Bug fixes"), a platform-prefixed line ("PC: Addressed … VRAM
    /// meter"), or a line naming a technical fault (crash, performance, text, UI…) with no name or quoted title after its first word.
    /// A plain "Fixed …" line is not enough: studios write real spoilers as fixes ("Fixed the epilogue map not showing the secret
    /// room"), and named quests, levels and places stay hidden. Same rule as the feed's notes.ts.
    static func isTechnical(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces), low = t.lowercased()
        if low.range(of: #"\b(endings?|epilogue|final|end of the game|story|quests?|chapters?|cutscenes?|dies|death|killed|boss(es)?|reveal(s|ed)?|secrets?)\b"#, options: .regularExpression) != nil { return false }
        if low.range(of: #"^(?:performance|stability|bug fixes|fixes|general fixes|misc(?:ellaneous)?\.?(?: fixes)?)(?:\s*(?:&|and)\s*(?:performance|stability|fixes))?:?$"#, options: .regularExpression) != nil { return true }
        if low.range(of: #"^(?:pc|xbox|ps5|ps4|playstation|steam|switch|mac)(?: only)?\s*:"#, options: .regularExpression) != nil { return true }
        guard low.range(of: #"\b(performance|stability|crash(es)?|hardlocks?|freezes?|framerate|frame rate|fps|vram|memory|ui|tooltips?|typos?|text|voice acting|locali[sz]ation|subtitles?)\b"#, options: .regularExpression) != nil else { return false }
        // No name or quoted title after the first word: a capitalised word (acronyms and platforms aside) or quote marks keep it hidden.
        if t.contains(where: { "\"“”‘’«»".contains($0) }) { return false }
        let platforms: Set<String> = ["PlayStation", "Xbox", "Steam", "Switch", "Mac", "Windows", "DualSense", "I"]
        for w in t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).dropFirst() {
            let word = String(w)
            guard let f = word.first, f.isUppercase, word != word.uppercased(), !platforms.contains(word) else { continue }
            return false
        }
        return true
    }

    /// "Be advised, the following notes contain spoilers..."
    static func isSpoilerWarning(_ text: String) -> Bool {
        // Cheap first: almost no line says "spoiler", and cleaning one (regex rules) for every line of the feed decoded on the main thread, a stall of up to a second on a pop (bug-pop-start-stall).
        guard text.range(of: "spoiler", options: .caseInsensitive) != nil else { return false }
        let t = Self.plain(text)
        // A hedged warning ("some of the descriptions below may contain spoilers") hides nothing: only a definite one does (Quinn, 7 Dec 2026).
        let hedged = [" some ", " may ", " might ", " could ", " certain ", " a few ", " possibly ", " potentially "].contains { " \(t) ".contains($0) }
        return t.count < 200 && !hedged && t.contains("spoiler") && (t.hasPrefix("be advised") || t.hasPrefix("spoiler warning") || t.hasPrefix("warning") || t.hasPrefix("note:") || t.hasPrefix("heads up") || t.hasPrefix("the following"))
    }
    /// A developer's greeting, such as "Hello!".
    static func isGreeting(_ text: String) -> Bool {
        ["hello", "hi", "hi all", "hey", "hello everyone", "hi everyone"].contains(plain(text))
    }
    private static func plain(_ text: String) -> String {
        LinkedText.clean(text).lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    var text: String
    /// nil means every platform.
    var platforms: [Platform]?
    var ps5ProOnly: Bool
    /// App extension: story content that is hidden until revealed.
    var spoiler: Bool?
    /// The feed's change group: new, fixed, balance or other (other when unclear). nil on older data.
    var category: String?
    /// The feed marks a line that is only about PC (docs/api.md); a missing key is false.
    var pcOnly: Bool = false
    /// bug-313: the feed marks a line that is a note or an instruction, not a change ("IMPORTANT NOTE: New Game+ will only appear…"). It
    /// shows in the notes; the break page neither counts nor lists it. A missing or unreadable key is false.
    var note: Bool = false
}

nonisolated struct NoteSection: Codable, Hashable {
    var title: String
    var items: [NoteItem]

    init(title: String, items: [NoteItem]) {
        self.title = title
        self.items = Self.hidingSpoilers(items)
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = DisplayText.curly(try c.decode(String.self, forKey: .title))
        items = Self.hidingSpoilers(try c.decode([NoteItem].self, forKey: .items))
    }
    private enum CodingKeys: String, CodingKey { case title, items }

    /// bug-330: the feed's notes, with every line that our own copy of the same update marks as a spoiler still marked. A line the feed
    /// wrote with other words around it ("Spoiler: click to reveal quest fixes Fixed an issue…") counts as the same line.
    static func keepingSpoilers(_ feed: [NoteSection], markedIn curated: [NoteSection]) -> [NoteSection] {
        let marked = Set(curated.flatMap(\.items).filter { $0.spoiler == true }.map(\.text))
        guard !marked.isEmpty else { return feed }
        let missing = marked.subtracting(feed.flatMap(\.items).map(\.text)).filter { $0.count >= 40 }
        return feed.map { section in
            var section = section
            for i in section.items.indices {
                let text = section.items[i].text
                if marked.contains(text) || missing.contains(where: { text.contains($0) }) { section.items[i].spoiler = true }
            }
            return section
        }
    }

    /// Studios often write "Be advised, the following notes contain spoilers" and then list the
    /// story changes. Every line after that warning is marked as a spoiler, so it hides behind the
    /// same "Story spoilers hidden / Show" switch as any other story content (R-5).
    static func hidingSpoilers(_ items: [NoteItem]) -> [NoteItem] {
        guard let warn = items.firstIndex(where: { NoteItem.isSpoilerWarning($0.text) }) else { return items }
        return items.enumerated().map { i, item in
            var item = item
            if i > warn && item.spoiler == nil && !NoteItem.isTechnical(item.text) { item.spoiler = true }
            return item
        }
    }
}

nonisolated struct PlatformRelease: Codable, Hashable {
    init(platform: Platform, status: PlatformStatus, version: Field<String>? = nil, sizeBytes: Field<Int64>? = nil,
         liveAt: Field<Date>? = nil, bundles: [String] = [], verification: Verification) {
        self.platform = platform; self.status = status; self.version = version; self.sizeBytes = sizeBytes
        self.liveAt = liveAt; self.bundles = bundles; self.verification = verification
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try c.decode(Platform.self, forKey: .platform)
        status = try c.decode(PlatformStatus.self, forKey: .status)
        version = try c.decodeIfPresent(Field<String>.self, forKey: .version)
        sizeBytes = try c.decodeIfPresent(Field<Int64>.self, forKey: .sizeBytes)
        liveAt = try c.decodeIfPresent(Field<Date>.self, forKey: .liveAt)
        bundles = try c.decodeIfPresent([String].self, forKey: .bundles) ?? []
        verification = try c.decode(Verification.self, forKey: .verification)
        alert = try c.decodeIfPresent(Alert.self, forKey: .alert)
    }

    /// Which one alert this row earns (docs/api.md): `standard` when live and official, `quiet`
    /// (tag "Unconfirmed") when the press reports it live.
    struct Alert: Codable, Hashable {
        var style: String
        /// When the 72 hour guard counts from (feed contract): the moment a consoles-later update
        /// went live, else `liveAt`. nil on older data.
        var from: Date?
        var tag: String?
        var isQuiet: Bool { style == "quiet" }
    }
    var alert: Alert?

    var platform: Platform
    var status: PlatformStatus
    /// As the platform shows it, for example "01.004.000".
    var version: Field<String>?
    var sizeBytes: Field<Int64>?
    var liveAt: Field<Date>?
    /// Ids of PC-side releases folded into this console patch.
    var bundles: [String]
    /// Overall verification of this platform row.
    var verification: Verification
}

/// One update as the studio announces it (for example "Update 1.1").
nonisolated struct Release: Codable, Hashable, Identifiable {
    var id: String
    var gameID: String
    var displayName: String
    var kind: ReleaseKind
    var kindBasis: KindBasis
    var announcedAt: Date
    var notes: [NoteSection]
    var sourceIDs: [String]
    var platforms: [PlatformRelease]

    // App extensions: Playscribe's editorial layer and media.
    var headline: String?
    var summary: String?
    var keyChanges: [String]?
    var video: ReleaseVideo?
    var videoNote: String?
    /// The short line a notification carries after "is live on PS5:" (N-4).
    var pushLine: String?
    /// Where the notes came from (Terry, 27 Oct): the Steam post and the studio's PS5 page.
    struct Links: Codable, Hashable { var steamNotes: URL?; var ps5Page: URL? }
    var links: Links?
    /// Set on releases created by the internal "Simulate update" tool.
    var simulated: Bool?
    /// A simulated release stays hidden until its notification is due.
    var arrivesAt: Date?
    /// Counts of what changed for a PS5 player (feed `digest`); nil on older data.
    struct Digest: Codable, Hashable {
        var new = 0, fixed = 0, balance = 0, other = 0, ps5 = 0
        var topNew: [String]?
        init(new: Int = 0, fixed: Int = 0, balance: Int = 0, other: Int = 0, ps5: Int = 0, topNew: [String]? = nil) {
            self.new = new; self.fixed = fixed; self.balance = balance; self.other = other; self.ps5 = ps5; self.topNew = topNew
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            new = try c.decodeIfPresent(Int.self, forKey: .new) ?? 0
            fixed = try c.decodeIfPresent(Int.self, forKey: .fixed) ?? 0
            balance = try c.decodeIfPresent(Int.self, forKey: .balance) ?? 0
            other = try c.decodeIfPresent(Int.self, forKey: .other) ?? 0
            ps5 = try c.decodeIfPresent(Int.self, forKey: .ps5) ?? 0
            topNew = DisplayText.curly(try c.decodeIfPresent([String].self, forKey: .topNew))
        }
    }
    var digest: Digest?
    /// A PS4 patch for a game that plays on PS5 through backward compatibility (feed `ps4`, docs/api.md).
    var ps4: Bool?
    /// A launch marker (the game's release day on its platforms), not an update: it stays in the Updates history and never
    /// becomes a Latest updates deck card (bug-061). Set by the curated fixtures only; the feed does not send it.
    var launch: Bool?
    /// The label the app shows on a PS4 patch; nil otherwise. Never a version number.
    var ps4Label: String? { ps4 == true ? "PS4 update" : nil }
    /// A PS4 patch on a PS5 row (the game plays it through backward compatibility): its PS5 line says so in these words, where
    /// any other reported row says "Reported on PS5" (Ezra, 27 Nov).
    static let ps4PlaysOnPS5 = "PS4 update, plays on PS5"
    var isPS4PlayingOnPS5: Bool { ps4 == true && ps5State == .reported }
    /// bug-178: a PS5 update only the press reports. It shows on its game's page and list only: never the Updates tab, the hero,
    /// a tile date, unread, an alert or the comeback page (product owner, 18 Dec).
    var isPressOnlyPS5: Bool { ps4 != true && ps5State == .reported }

    // JSON keys follow docs/api.md (camelCase "Id").
    enum CodingKeys: String, CodingKey {
        case id, gameID = "gameId", displayName, kind, kindBasis, announcedAt, notes, sourceIDs = "sourceIds", platforms
        case headline, summary, keyChanges, video, videoNote, pushLine, links, simulated, arrivesAt, digest, ps4, launch
    }

    init(id: String, gameID: String, displayName: String, kind: ReleaseKind, kindBasis: KindBasis, announcedAt: Date,
         notes: [NoteSection], sourceIDs: [String], platforms: [PlatformRelease], headline: String? = nil, summary: String? = nil,
         keyChanges: [String]? = nil, video: ReleaseVideo? = nil, videoNote: String? = nil, pushLine: String? = nil, simulated: Bool? = nil, arrivesAt: Date? = nil) {
        self.id = id; self.gameID = gameID; self.displayName = displayName; self.kind = kind; self.kindBasis = kindBasis
        self.announcedAt = announcedAt; self.notes = notes; self.sourceIDs = sourceIDs; self.platforms = platforms
        self.headline = headline; self.summary = summary; self.keyChanges = keyChanges; self.video = video
        self.videoNote = videoNote; self.pushLine = pushLine; self.simulated = simulated; self.arrivesAt = arrivesAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        gameID = try c.decode(String.self, forKey: .gameID)
        displayName = DisplayText.curly(try c.decode(String.self, forKey: .displayName))
        kind = try c.decode(ReleaseKind.self, forKey: .kind)
        kindBasis = try c.decodeIfPresent(KindBasis.self, forKey: .kindBasis) ?? .inferred
        announcedAt = try c.decode(Date.self, forKey: .announcedAt)
        notes = try c.decodeIfPresent([NoteSection].self, forKey: .notes) ?? []
        sourceIDs = try c.decodeIfPresent([String].self, forKey: .sourceIDs) ?? []
        platforms = try c.decodeIfPresent([PlatformRelease].self, forKey: .platforms) ?? []
        // Text from data reads like text in code: curly apostrophes (copy-lint-feed-strings).
        headline = DisplayText.curly(try c.decodeIfPresent(String.self, forKey: .headline))
        summary = DisplayText.curly(try c.decodeIfPresent(String.self, forKey: .summary))
        keyChanges = DisplayText.curly(try c.decodeIfPresent([String].self, forKey: .keyChanges))
        // Every line the app quotes (alert, share card, What's new, search) is a change a player can read without a spoiler: a heading or
        // lead-in that slipped in as a line, or a line the notes mark as a spoiler, is dropped here once, so no surface repeats it.
        let spoilers = Set(notes.flatMap(\.items).filter { $0.spoiler == true }.map { FeedLine.key($0.text) })
        if let h = headline, FeedLine.isNotAChange(h) || spoilers.contains(FeedLine.key(h)) { headline = nil }
        if let k = keyChanges { keyChanges = k.filter { !FeedLine.isNotAChange($0) && !spoilers.contains(FeedLine.key($0)) } }
        video = try c.decodeIfPresent(ReleaseVideo.self, forKey: .video)
        videoNote = DisplayText.curly(try c.decodeIfPresent(String.self, forKey: .videoNote))
        pushLine = DisplayText.curly(try c.decodeIfPresent(String.self, forKey: .pushLine))
        links = try c.decodeIfPresent(Links.self, forKey: .links)
        simulated = try c.decodeIfPresent(Bool.self, forKey: .simulated)
        arrivesAt = try c.decodeIfPresent(Date.self, forKey: .arrivesAt)
        digest = try? c.decodeIfPresent(Digest.self, forKey: .digest)
        ps4 = try? c.decodeIfPresent(Bool.self, forKey: .ps4)
        launch = try? c.decodeIfPresent(Bool.self, forKey: .launch)
    }

    /// Combines a feed record with Playscribe's curated record for the same release: the feed's
    /// platform rows win where present, curated rows fill the gaps, and editorial fields are kept.
    /// bug-330 (Nadia): where the feed has notes, its notes and types win. The curated copy of Dawnwalker 1.1 types no line, so a break
    /// page said 359 of 367 changes "aren’t sorted" when the feed marks 229 as fixes. The curated spoiler marks are kept: the feed has none.
    func merged(withFeed feed: Release) -> Release {
        var out = feed
        var rows = feed.platforms
        for row in platforms {
            if let i = rows.firstIndex(where: { $0.platform == row.platform }) {
                // V-4: an official curated row is never downgraded by a press-reported feed row.
                if row.verification == .official && rows[i].verification != .official { rows[i] = row }
            } else {
                rows.append(row)
            }
        }
        out.platforms = rows
        out.notes = feed.notes.isEmpty ? notes : NoteSection.keepingSpoilers(feed.notes, markedIn: notes)
        out.headline = feed.headline ?? headline
        out.summary = feed.summary ?? summary
        out.keyChanges = feed.keyChanges ?? keyChanges
        out.video = feed.video ?? video
        out.videoNote = feed.videoNote ?? videoNote
        out.pushLine = feed.pushLine ?? pushLine
        out.links = feed.links ?? links
        out.launch = launch ?? feed.launch
        return out
    }
}

nonisolated struct ReleaseVideo: Codable, Hashable {
    var youtubeID: String
    var label: String
    var duration: String?
    var posted: String
    var posterAsset: String?

    var watchURL: URL { URL(string: "https://www.youtube.com/watch?v=\(youtubeID)")! }
}

// MARK: - PS5-only content (GR-2)

nonisolated enum PCOnly {
    /// Terms that mark a line as PC-only: PC hardware, upscalers and frame generation, mouse and
    /// keyboard, Steam and Steam Deck, GPU vendors. Such lines never lead a PS5 page or a push.
    nonisolated(unsafe) static let pattern = try! Regex(#"(?i)\b(frame ?gen\w*|dlss|fsr|xess|amd|radeon|nvidia|geforce|rtx|intel arc|steam( deck)?|mouse|keyboard|ultrawide|vram|directx|dx1[12]|vulkan)\b"#)

    static func matches(_ text: String) -> Bool { text.contains(pattern) }
}

/// Lines the feed quotes (headline, key changes), checked again in the app for data written before the feed learned the same rules
/// (backend/src/notes.ts `LEAD_IN`).
nonisolated enum FeedLine {
    static func key(_ t: String) -> String {
        LinkedText.clean(t).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
    }
    private static let leadIn = try! NSRegularExpression(pattern: #"(?i)(this|the) (update|patch|hotfix|release) (also )?(includes?|contains?)|^in terms of other|^the following( changes| fixes| improvements)?$"#)
    private static let changeVerb = try! NSRegularExpression(pattern: #"(?i)^(available|version|fix|add|improv|remov|chang|updat|resolv|adjust|increas|reduc|enabl|disabl|correct|rework|introduc)|\b(is|are|was|were|has|have|can|wil{2}|now|no longer)\b"#)
    private static let small: Set<String> = ["and", "or", "of", "the", "for", "to", "in", "on", "a", "an", "with", "&", "–", "—", "-"]
    /// A sub-heading ("Multiplayer Balance – Nik Skandaro") or a lead-in ("…this update includes:") is no change. The same rule as the feed's
    /// (digest.ts `headingLike`); a line that begins "Available" or "Version" is a real line ("Available on PC, PlayStation 5 and Xbox").
    static func isNotAChange(_ raw: String) -> Bool {
        let t = LinkedText.clean(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(t.startIndex..., in: t)
        if t.hasSuffix(":") || leadIn.firstMatch(in: t, range: range) != nil { return true }
        guard let last = t.last, !".!?,;".contains(last), changeVerb.firstMatch(in: t, range: range) == nil else { return false }
        return t.split(separator: " ").allSatisfy { w in
            small.contains(w.lowercased()) || (w.first.map { $0.isUppercase || $0.isNumber || "“\"‘'(".contains($0) } ?? false)
        }
    }
}

nonisolated extension NoteItem {
    /// Applies only to PC: tagged so, or naming PC-only hardware or features.
    var isPCOnly: Bool {
        if pcOnly { return true }
        if let p = platforms, !p.contains(.ps5) { return true }
        return PCOnly.matches(text)
    }
}

nonisolated extension Release {
    /// Key changes fit for a PS5 page: PC-only lines removed.
    var ps5KeyChanges: [String] { (keyChanges ?? []).filter { !PCOnly.matches($0) } }

    /// bug-097 (Iris): What's new without the line the headline already shows, matched on cleaned text. The groups stay whole.
    func whatsNew(ps5Page: Bool) -> [String] {
        let keys = ps5Page ? ps5KeyChanges : (keyChanges ?? [])
        guard let h = ps5Page ? ps5Headline : headline else { return keys }
        let norm = { (t: String) in LinkedText.clean(t).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased() }
        let head = norm(h)
        return keys.filter { norm($0) != head }
    }

    /// The headline for a PS5 page: the feed's own, unless it is PC-only. bug-219 (Jun's Aiko, beta 8): never the first key change as a
    /// stand-in, which put "Reduced likelihood of Coglings targeting off-screen enemies" over Silksong; no headline, no second line.
    var ps5Headline: String? {
        if let h = headline, !PCOnly.matches(h) { return h }
        return nil
    }

    var ps5Summary: String? { summary.flatMap { PCOnly.matches($0) ? nil : $0 } }
}

// MARK: - PS5 state (docs/ux-acceptance.md, "PS5 verification states")

nonisolated enum PS5State: Hashable {
    /// live + official: unread, badge, push.
    case onPS5
    /// official announcement for PS5.
    case announced
    /// press only. A silent update is reported with no notes.
    case reported
    /// not shown anywhere: no PS5 row, or one without an official PS5 announcement. Never a status shown to the player.
    case pending
    /// An official post says it is not coming to PS5.
    case notPlanned
}

nonisolated extension Release {
    var ps5: PlatformRelease? { platforms.first { $0.platform == .ps5 } }
    /// The date the 72 hour alert guard counts from: the feed's `alert.from`, else the PS5 date.
    var alertDate: Date { ps5?.alert?.from ?? ps5Date }

    /// bug-152 (Iris, 15 Dec): live on PS5 but not confirmed by the publisher: assumed from a PC post, pending (the post doesn't
    /// name PS5 yet), or counted live only because another platform has it. Worded "Likely on PS5", never "Out on PS5", and never
    /// called a PS5 update on the comeback page. It still counts as released (alerts, badge).
    var isLikelyOnPS5: Bool {
        guard ps5State == .onPS5, let p = ps5 else { return false }
        return p.verification == .assumed || p.verification == .pending || p.status != .live
    }

    /// bug-167 (Nadia's rule, Ezra's words, 18 Dec): "Likely on PS5" holds only while the update is under 30 days old. After that the
    /// phrase goes, and the row says what we do know without reading as a confirmed PS5 update: "Out on PC <date>" for a row seen on PC
    /// only, "Announced <date>" for a post that names no platform yet. Neither says PS5. A later PS5 confirmation makes the row official,
    /// which ends `isLikelyOnPS5` and so this at once. The update still counts as released (sort, unread, badge, alerts unchanged).
    enum StaleLikely: Equatable {
        case outOnPC(Date)
        case announced(Date)

        /// bug-234 (Ezra, Iris): "PC update" says it is not the game's release and where it was seen; the pair with
        /// `notConfirmed` says where PS5 stands without claiming it did or didn't arrive.
        var lead: String { switch self { case .outOnPC: "PC update"; case .announced: "Update announced" } }
        static let notConfirmed = "Not confirmed on PS5"
        func spoken(day said: String) -> String { "\(lead), \(said), not confirmed on PS5" }
        /// The update page's second line.
        var pageNote: String {
            switch self {
            case .outOnPC: "This update was seen on PC. Not confirmed on PS5."
            case .announced: "No platform named. Not confirmed on PS5."
            }
        }
        var day: Date { switch self { case .outOnPC(let d), .announced(let d): d } }
    }

    static let likelyDays = 30

    /// bug-320: live on PC with no PS5 row at all. Never a PS5 update, and not a launch marker.
    var isPCPatch: Bool { ps5 == nil && launch != true && platforms.contains { $0.platform == .pc && $0.status == .live } }

    /// The day a row of the "PC updates" group is dated by, so the group sorts by the dates it shows.
    var listDate: Date { isPS5Listed ? ps5Date : latestDate }

    func staleLikely(now: Date = .now) -> StaleLikely? {
        guard isLikelyOnPS5, let p = ps5, now.timeIntervalSince(ps5Date) >= Double(Self.likelyDays) * 86_400 else { return nil }
        // "Out on PC" only when a PC row is live (a PC release we saw); a pending post, or no PC sighting, is "Announced".
        let pc = platforms.first { $0.platform == .pc && $0.status == .live }
        guard !(p.verification == .pending && p.status == .live), let pc else { return .announced(announcedAt) }
        return .outOnPC(pc.liveAt?.value ?? ps5Date)
    }

    var ps5State: PS5State {
        // Terry, 26 Oct: Steam is the source of truth. A release live on Steam counts as released
        // on PS5 unless we can confirm otherwise.
        let liveElsewhere = platforms.contains { $0.platform != .ps5 && $0.status == .live }
        // docs/ps5-patch-data.md: a Steam post that predates the PS5 release creates no PS5 row, and a release with
        // no PS5 row at all (a PC port, a post before the PS5 launch) is not a PS5 update: no On PS5, no unread, no
        // alert. It stays in the game's history. From the PS5 launch on the backend writes the row (Steam stays the source).
        guard let p = ps5 else { return .pending }
        // Released (docs/ps5-patch-data.md): live and official, assumed, pending, or reported on
        // a release Steam or the studio has.
        if p.verification == .pending && p.status != .live { return .pending }
        switch p.status {
        // V-4 stays rare: Unconfirmed only when the press reports it and neither Steam nor the
        // studio has it.
        case .live:
            let hasSource = links?.steamNotes != nil || links?.ps5Page != nil
            return p.verification != .reported || liveElsewhere || hasSource ? .onPS5 : .reported
        // Steam rule: unless an official post says otherwise, an update live on Steam is released.
        case .announced: return p.verification == .official ? .announced : (liveElsewhere ? .onPS5 : .pending)
        case .notPlanned: return p.verification == .official ? .notPlanned : (liveElsewhere ? .onPS5 : .pending)
        case .unknown: return liveElsewhere ? .onPS5 : .pending
        }
    }


    /// Shown in the main journal (above the "PC only so far" group).
    var isPS5Listed: Bool { [.onPS5, .announced, .reported].contains(ps5State) }

    /// The date this release went live on PS5, or was announced.
    var ps5Date: Date { ps5?.liveAt?.value ?? announcedAt }

    /// The newest date on any platform, for sorting PC-only releases.
    var latestDate: Date { platforms.compactMap { $0.liveAt?.value }.max() ?? announcedAt }

    var ps5Version: String? { ps5?.version?.value }

    var isSilent: Bool { kind == .silent || (ps5State == .reported && notes.isEmpty && (keyChanges ?? []).isEmpty && headline == nil) }

    var noteCount: Int { notes.reduce(0) { $0 + $1.items.count } }
}
