import Foundation

// s-09-comeback-page (Sprint 5, Iris's spec part 2): what changed in a game since the player's break, for the comeback page.
// The same rules as the feed's roll-up (backend/src/rollup.ts, GET /v1/games/:id/since), computed here from the releases the app
// already holds, so the page works from the static feed and offline:
//   - only updates with a LIVE PS5 row count; a PS4 update, an announced row, a launch marker and a PC-only line never do;
//   - official or reported rows are `confirmed`, assumed and pending ones `likely` (bug-141, bug-152), and the words never say "Out on PS5" for those;
//   - a spoiler line, a creator group, a heading or lead-in and a line quoted twice (same first 40 letters) are never shown.
// Nothing is written by Playscribe: each line is the studio's own, captioned with the update it came from.

/// Which group leads the page: fixes when the player said a bug stopped them, else what's new (spec part 2, "What changed").
/// bug-214 (Iris): a player who got stuck or found it too hard leads with Balance, then New; with no balance lines it leads as `.new`.
nonisolated enum ComebackLead: Hashable { case fixes, new, balance }

nonisolated struct ComebackLine: Hashable {
    var text: String
    var releaseID: String
    /// The update it came from, as a small caption ("Patch 2").
    var caption: String
}

nonisolated struct ComebackGroup: Hashable {
    /// "Fixes since your break", "New since your break".
    var heading: String
    /// "Lists 38 fixes", "Lists 6 new things". A fix is only ever "lists N fixes" (spec copy rules).
    var countLine: String
    /// Up to `ComebackSummary.shown` lines.
    var lines: [ComebackLine]
    /// bug-233: lines counted but not shown here ("and 3 more"); 0 when every counted line is shown.
    var more = 0
}

/// bug-173 (Jun, Leah, beta 5): what one update brings, from its own PS5 headline and key changes, shown whatever the break reason so
/// the page always makes the case to return ("This update lists no fixes" never stands alone).
nonisolated struct ComebackBrings: Hashable {
    var releaseID: String
    var title: String
    var headline: String?
    var changes: [String]
    var caption: String
    /// bug-214: "Not confirmed by the publisher." for an assumed update a week old or more, as on the update page (bug-206).
    var note: String? = nil
}

/// 0.9 idea-content-launches-on-break-page: a big content launch (expansion, DLC, major free update) the feed names, even when the studio
/// filed it as news and not as patch notes. Words for its label and alert are Ezra's; the field is agreed with Priya (games/<id>.json
/// `contentLaunches`, absent when none).
nonisolated struct ComebackLaunchRow: Hashable, Identifiable {
    var id: String
    var name: String
    var line: String
    var spoken: String
}

nonisolated struct ContentLaunch: Decodable, Hashable, Identifiable {
    enum Kind: String, Decodable {
        case expansion, dlc, freeUpdate = "free-update"
        /// Ezra: "Expansion", "DLC", "Free update".
        var label: String { switch self { case .expansion: "Expansion"; case .dlc: "DLC"; case .freeUpdate: "Free update" } }
    }
    var id: String
    var name: String
    var kind: Kind
    /// "YYYY-MM-DD", a UTC day.
    var date: String
    /// A formatter per call: `ISO8601DateFormatter` is not Sendable, so it cannot be a static in this nonisolated type (Precheck, dae66890).
    var day: Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = .gmt
        return f.date(from: date)
    }
}

nonisolated struct ComebackSummary: Hashable {
    static let shown = 5
    /// The creator group the feed folds add-on and mod lines into (backend/src/sources/creator-groups.json `title`).
    static let creatorGroup = "For creators and modders"

    var since: Date
    var finished: Bool
    /// Counted updates, newest first.
    var updates: [Release]
    var confirmed = 0
    var likely = 0
    /// The clock the 30-day "likely" rule reads (bug-167); tests pin it.
    var now: Date = .now
    var newCount = 0
    var fixedCount = 0
    var balanceCount = 0
    var balanceLines: [ComebackLine] = []
    var newLines: [ComebackLine] = []
    var fixLines: [ComebackLine] = []
    var withoutNotes = 0
    /// bug-224: lines in notes the feed never sorted into new, fixed or balance (one "N changes" group). They are neither fixes nor a
    /// reason to say there are none.
    var unsortedCount = 0
    /// Updates with any unsorted line, and every counted line (PC-only lines left out): the words for notes that are not sorted.
    var unsortedUpdates = 0
    var changeCount = 0
    /// bug-296: counted updates we hold no patch notes for at all (one with only PC lines has notes), and whether the feed says it can never
    /// read this game's notes (bug-169), which `AppModel` sets.
    var noNotesUpdates = 0
    var notesUnreadable = false
    /// s-082 (Nadia, Iris): the studio's own lines that mention difficulty or a story mode, by update, new things first, then balance, then
    /// the rest. They lead "What these updates bring" for a stuck break, word for word: the page never says anything got easier.
    var difficultyLines: [String: [String]] = [:]

    /// bug-173: what each update in range brings, newest first: up to three updates, each with its PS5 headline and up to three
    /// key changes that are not the headline again. An update with neither is skipped (the groups below still count it).
    /// For a bug break (bug-313, Nadia and Iris) the page already leads with the first five fixes. So each update's list is its own other
    /// fixes, crash, freeze and save first, then the feed's key changes that are not balance changes; no line repeats one above it.
    /// For a stuck break (s-082, Iris) up to two of an update's three lines are its `difficultyLines`, and no line repeats one above it. If
    /// none of the three updates has such a line and an older one does, the newest of those takes the third place.
    func brings(lead: ComebackLead) -> [ComebackBrings] {
        // The first group's lines sit above this section.
        var above: Set<String> = switch lead {
        case .fixes: Set(Self.urgentFirst(fixLines).prefix(Self.shown).map { Self.lineKey($0.text) })
        case .balance: Set(balanceLines.prefix(Self.shown).map { Self.lineKey($0.text) })
        case .new: []
        }
        var out: [ComebackBrings] = []
        var led = false
        for r in updates {
            if out.count == 3, lead != .balance || led { break }
            guard out.count < 3 || difficultyLines[r.id] != nil, let b = bring(r, lead: lead, above: above), out.count < 3 || b.led else { continue }
            if out.count == 3 { out.removeLast() }
            out.append(b.item)
            if lead != .new { above.formUnion(b.item.changes.map(Self.lineKey)) }
            led = led || b.led
        }
        return out
    }

    /// One update's entry, and whether one of its difficulty lines leads it; nil when it has neither a headline nor a line.
    private func bring(_ r: Release, lead: ComebackLead, above: Set<String>) -> (item: ComebackBrings, led: Bool)? {
        var head = r.ps5Headline.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        // The feed's count line ("20 new things, 15 balance changes and 129 other changes") counts items the app files as PC-only, so
        // it would not add up with the rest of this page. Say the page's own counts instead (Jun's Leah, c689dd1a).
        if let h = head, Self.isCountLine(h) { head = Self.countHeadline(r) }
        let headKey = head.map(FeedLine.key)
        var all = r.ps5KeyChanges.filter { FeedLine.key($0) != headKey }
        var led = false
        switch lead {
        case .new: break
        case .fixes: all = bugBreakLines(r, keyChanges: all, above: above).filter { FeedLine.key($0) != headKey }
        case .balance:
            let hard = difficultyLines[r.id] ?? []
            let leading = Array(hard.filter { FeedLine.key($0) != headKey && !above.contains(Self.lineKey($0)) }.prefix(2))
            let taken = above.union(leading.map(Self.lineKey))
            all = all.filter { !taken.contains(Self.lineKey($0)) }
            // A bundled key change can say the same in other words ("New Story mode with extra combat assist", Dawnwalker 1.1): with the
            // studio's own line on the page, one about difficulty that is not in the notes is left out.
            if !hard.isEmpty {
                let noted = Set(r.notes.flatMap(\.items).map { Self.lineKey($0.text) })
                all = all.filter { noted.contains(Self.lineKey($0)) || !Self.mentionsDifficulty($0) }
            }
            all = leading + all
            led = !leading.isEmpty
        }
        let changes = Array(all.prefix(3))
        guard head != nil || !changes.isEmpty else { return nil }
        return (ComebackBrings(releaseID: r.id, title: r.displayName, headline: head, changes: changes, caption: Self.caption(r, now: now),
                               note: PS5StatusLines.unconfirmedNote(r, now: now)), led)
    }

    private static let difficulty = try! NSRegularExpression(pattern: #"(?i)\bdifficult(y|ies)\b|\bstory mode\b"#)
    private static func mentionsDifficulty(_ t: String) -> Bool { difficulty.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    private static let fix = try! NSRegularExpression(pattern: #"(?i)^\W*(hot)?(fix(ed|es)?|resolved|corrected)\b"#)
    /// The word alone isn't enough: of the 103 lines it found on 69 games' pages (feed of 31 December), 42 were about something else. A line
    /// leads when it also says a choice or a change, and isn't a question, a reward, something on a screen or a song's number.
    private static let says = try! NSRegularExpression(pattern: #"(?i)\b(add(s|ed|itional)?|new|introduc\w+|choose|pick|select\w*|options?|settings?|presets?|custom\w*|available|levels?|default|easier|harder|tougher|reduc\w+|decreas\w+|lower\w*|increas\w+|adjust\w*|rebalanc\w+|balanc\w+|optimi[sz]ed|improve\w*|scal\w+|smoother|tweak\w*|chang\w+|removed|halved|no longer|is for you|pass)\b"#)
    private static let saysOther = try! NSRegularExpression(pattern: #"(?i)\?$|\b(rewards?|claim\w*|drops?|exp|loot|relic|infamy|difficulty (markers?|skulls?|card|change notifications?)|multipliers?|ratings?|charts?|shortcut|as completed|screen|displays?|scroll|telemetry|preselects?|multiplayer|mobile|handling|fishing|interaction|workaround|aware|in development|future update|keep working|icons?|leaderboards?|matchmaking|require)\b|\(difficulty \d+\)|\bdifficulties (with|in) "#)
    /// A line that makes no sense on its own (Iris): one that starts mid-sentence, leans on a line above it ("these difficulties", "keep in
    /// mind that these changes…"), or is a heading that names no change ("Difficulty Rebalance").
    private static let leans = try! NSRegularExpression(pattern: #"^[^\p{L}]*\p{Ll}|(?i:\b(this|these) difficult)|^\d+\.\s[^:.]*(?i:improvements|changes|adjustments)\s*(\([^)]*\))?$|(?i:^difficulty (rebalanc\w+|balanc\w+|changes|adjustments|settings|options|modes?|levels?|improvements)\W*$)|(?i:^keep in mind\b)"#)

    /// Where a line that mentions difficulty or a story mode comes in its update's list (0 new, 1 balance, 2 the rest); nil when it may not
    /// lead: a fix (also one the feed filed elsewhere), a line about something else (`saysOther`) or no sense alone (`leans`), a spoiler, a greeting or heading, or too long.
    static func difficultyRank(_ i: NoteItem, text: String) -> Int? {
        let all = NSRange(text.startIndex..., in: text)
        guard text.count >= 12, text.count <= longestLead, i.category != "fixed", i.spoiler != true,
              difficulty.firstMatch(in: text, range: all) != nil, fix.firstMatch(in: text, range: all) == nil,
              says.firstMatch(in: text, range: all) != nil, saysOther.firstMatch(in: text, range: all) == nil, leans.firstMatch(in: text, range: all) == nil,
              !FeedLine.isNotAChange(text), !NoteItem.isGreeting(text), !NoteItem.isSpoilerWarning(text) else { return nil }
        return i.category == "new" ? 0 : i.category == "balance" ? 1 : 2
    }

    /// bug-313: one update's lines for a bug break, strongest first, without those already `above`. The feed picks its three key changes as
    /// new things, then balance, then fixes, so an update's fixes come from its notes, not from them. A balance change is never filler: a
    /// player who left over a crash was shown weapon speeds (Jun's Leah, Valhalla 1.8.0).
    private func bugBreakLines(_ r: Release, keyChanges: [String], above: Set<String>) -> [String] {
        let balance = Set(r.notes.flatMap(\.items).filter { $0.category == "balance" }.map { Self.lineKey(LinkedText.clean($0.text)) })
        let fixes = Self.urgentFirst(fixLines.filter { $0.releaseID == r.id && $0.text.count <= Self.longestLead }).map(\.text)
        let rest = Self.urgentFirst(keyChanges.filter { !balance.contains(Self.lineKey($0)) }.map { ComebackLine(text: $0, releaseID: r.id, caption: "") }).map(\.text)
        var seen = above
        return (fixes + rest).filter { seen.insert(Self.lineKey($0)).inserted }
    }

    /// Two lines are the same when their first 40 characters are: the feed shortens a long key change with "…".
    static func lineKey(_ t: String) -> String { String(FeedLine.key(t).prefix(40)) }
    /// The longest line that may fill a place: about five lines in Closed at the standard text size (Iris). A longer one is skipped, never cut.
    static let longestLead = 200

    /// The feed's count headline: digits first, then a kind word, nothing else (backend/src/digest.ts countLine).
    static func isCountLine(_ s: String) -> Bool {
        s.range(of: #"^\d+ (new things?|balance changes?|fix(es)?|other changes?|changes?)( |,|$)"#, options: .regularExpression) != nil
            && s.range(of: #"^[\d ,a-z]+$"#, options: .regularExpression) != nil
    }

    /// One update's own count line, over the same items as `changeCount`, in the feed's words and order: new things, balance changes,
    /// fixes, other changes; "changes" when other is the only kind. nil with no counted items.
    static func countHeadline(_ r: Release) -> String? {
        var n = ["new": 0, "balance": 0, "fixed": 0, "other": 0]
        for s in r.notes { for i in s.items where !i.isPCOnly && !i.note { n[["new", "balance", "fixed"].contains(i.category ?? "") ? i.category! : "other", default: 0] += 1 } }
        let kinds: [(String, String, String)] = [("new", "new thing", "new things"), ("balance", "balance change", "balance changes"),
                                                  ("fixed", "fix", "fixes"), ("other", "other change", "other changes")]
        let present = kinds.filter { (n[$0.0] ?? 0) > 0 }
        guard !present.isEmpty else { return nil }
        let parts = present.map { k -> String in
            let c = n[k.0] ?? 0
            let word = present.count == 1 && k.0 == "other" ? (c == 1 ? "change" : "changes") : (c == 1 ? k.1 : k.2)
            return "\(c) \(word)"
        }
        return parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
    }

    /// How far back "A year or more" counts.
    nonisolated static let yearOrMoreDays: TimeInterval = 365
    /// bug-316 (Nadia): "since your break" read as every update since they stopped (Jun's Aiko: 2, where the feed holds 9 releases).
    nonisolated static let lastYear = "in the last year"

    /// A finished game gets the page only when an update adds something (Nadia, 15 Dec).
    var addsSomething: Bool { newCount > 0 || !launches.isEmpty }

    /// The count under the name, with a subject (bug-229, Ezra): "The 10 PS5 updates since your break list 38 fixes." for several updates
    /// ("The 10 updates" when any is assumed, "since you finished" for a finished game), "Patch 2 lists 14 fixes." for one. The kind follows
    /// the reason: fixes for a bug break, balance changes for stuck (bug-214), and, for notes the feed never sorted, changes, never "no
    /// fixes" (bug-224). Any other break, or nothing of that kind listed, keeps the update count.
    func countLine(lead: ComebackLead) -> String {
        let counted: (Int, String, String)?
        // Jun's Leah, c689dd1a: one set of counts for the whole page. Every count is over the update's non-PC-only items (the same set
        // as `changeCount`), so "lists 161 changes", "20 new things, 15 balance changes and 126 other changes" and "Lists 20 new changes"
        // add up; the lines under a count are the first of those, with "and N more" naming the rest (bug-233).
        if lead == .balance, balanceCount > 0 { counted = (balanceCount, "balance change", "balance changes") }
        else if lead == .fixes, fixedCount > 0 { counted = (fixedCount, "fix", "fixes") }
        else if lead == .fixes, unsortedCount > 0 { counted = (changeCount, "change", "changes") }
        else { counted = nil }
        guard let (n, one, many) = counted else { return stageLine }
        let what = "\(n) \(n == 1 ? one : many)"
        if updates.count == 1, let r = updates.first { return "\(r.displayName) lists \(what)." }
        if since == PlayStatus.openEnded { return "The \(updates.count) \(likely == 0 ? "PS5 updates" : "updates") \(Self.lastYear) list \(what)." }
        let from = finished ? "you finished" : "your break"
        return "The \(updates.count) \(likely == 0 ? "PS5 updates" : "updates") since \(from) list \(what)."
    }

    /// The line under a stuck break's count that named a new difficulty setting or Story mode (bug-229). It shows nothing (bug-295): the rule
    /// matched the bare words, so it said "Update 1.2 lists a new difficulty setting." of a note about New Game+ that only mentions a
    /// difficulty option. A line comes back only with a rule proven on the real feed (s-082-break-page-names-a-new-difficulty-only-when-the-notes-say-so).
    func modeLine(lead: ComebackLead) -> String? { nil }

    /// The page's reason line under the stage. bug-296 (Nadia): it never says that updates list "no fixes" or "no balance changes". A fix can
    /// be filed under a "new" heading, left out as PC-only, or sit in notes we don't hold, so none counted is not none. It gives the count of
    /// changes instead, or says that there are no notes.
    func reasonLine(_ base: String?, lead: ComebackLead) -> String? {
        guard let base else { return nil }
        // Remy on #1156: a break whose only news is a content launch has no counted update, so nothing is said about updates.
        guard !updates.isEmpty, lead != .new else { return base }
        if (lead == .fixes ? fixedCount : balanceCount) > 0 { return base + moreAmongUnsorted(lead == .fixes ? "fixes" : "balance changes") }
        if lead == .balance, unsortedCount > 0 { return base + " " + unsortedLine(kind: "a balance change", lead: .balance) }
        if changeCount > 0 {
            let list = updates.count == 1 ? "This update lists" : "These updates list"
            // bug-224 (Ezra's count rule): unsorted notes say how many changes they list and that a fix may be among them.
            let lists = " \(list) \(changeCount) \(changeCount == 1 ? "change" : "changes")."
            guard lead == .fixes else { return base + lists + (unsortedCount > 0 ? " " + unsortedLine(kind: "a fix", lead: .fixes) : "") }
            // bug-319 (Nadia, Ezra's words): a bug break with no fix typed says so plainly, and how many are unsorted when only some are.
            if unsortedCount >= changeCount { return base + lists + " " + unsortedLine(kind: "a fix", lead: .fixes) }
            if unsortedCount == 0 { return base + lists + " None is marked as a fix." }
            return base + lists + (unsortedCount == 1 ? " None is marked as a fix, but 1 isn’t sorted, so it may be one."
                                                      : " None is marked as a fix, but \(unsortedCount) aren’t sorted, so a fix may be among those.")
        }
        return noNotesLine.map { base + " " + $0 } ?? base
    }

    /// The app's own words for updates with no patch notes, only when that is true of every counted update. Several updates with an assumed one
    /// among them get no line: the only words for several say "PS5 updates".
    private var noNotesLine: String? {
        guard noNotesUpdates == updates.count else { return nil }
        if notesUnreadable { return HonestMiss.pageUnreadable }
        // bug-344: notes we know of but don't hold are never "not found". Some held elsewhere and some not found: no sentence covers both.
        let notHeld = updates.filter(HonestMiss.notHeld).count
        if notHeld > 0 { return notHeld < updates.count ? nil : updates.count == 1 ? HonestMiss.pageNotHeld : HonestMiss.pagesNotHeld }
        if updates.count == 1 { return HonestMiss.pageNoNotes }
        return likely == 0 ? HonestMiss.noNotesRunWords(updates.count) : nil
    }

    /// bug-319 (Nadia, Jun's Valhalla): "The notes aren’t sorted" was said when only some were (20 new things and 15 balance changes sorted, 126
    /// not). It says so of all the notes only when every change is unsorted; otherwise it says how many.
    func unsortedLine(kind: String, lead: ComebackLead) -> String {
        if unsortedCount >= changeCount { return "The notes aren’t sorted, so \(kind) may be among them." }
        // Ezra: a bug break's sentence before this one names the changes, so "them" points at them; a stuck break's does not.
        if lead == .fixes {
            return unsortedCount == 1 ? "1 of them isn’t sorted, so it may be \(kind)." : "\(unsortedCount) of them aren’t sorted, so \(kind) may be among those."
        }
        return unsortedCount == 1 ? "1 of the \(changeCount) changes isn’t sorted, so it may be \(kind)."
                                  : "\(unsortedCount) of the \(changeCount) changes aren’t sorted, so \(kind) may be among those."
    }

    /// Mixed notes: what is counted is the sorted lines; the unsorted ones may hold more (Ezra, bug-319: how many, never "the notes").
    /// Empty when every line is sorted. `what` is "fixes" or "balance changes"; the singular names "another fix".
    private func moreAmongUnsorted(_ what: String) -> String {
        guard unsortedCount > 0 else { return "" }
        if unsortedCount == 1 { return " 1 of the \(changeCount) changes isn’t sorted, so it may be another \(what == "fixes" ? "fix" : "balance change")." }
        return " \(unsortedCount) of the \(changeCount) changes aren’t sorted, so more \(what) may be among those."
    }
    /// Content launches since the break, newest first; they lead "New since your break".
    var launches: [ContentLaunch] = []
    var isEmpty: Bool { updates.isEmpty && launches.isEmpty }

    /// One row per content launch, newest first (Ezra's words): the name, then "<Kind> 11 Dec 2026"; VoiceOver "Sea of Sorrow, free
    /// update, 11 December 2026". Nothing about PS5: the feed names the launch, not where the player can get it.
    var launchRows: [ComebackLaunchRow] {
        launches.compactMap { l in
            guard let d = l.day else { return nil }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_GB"); f.timeZone = .gmt; f.dateFormat = "d MMMM yyyy"
            return ComebackLaunchRow(id: l.id, name: l.name, line: "\(l.kind.label) \(Self.dayMonthYear(d))",
                                     spoken: "\(l.name), \(l.kind.label.lowercased()), \(f.string(from: d))")
        }
    }

    /// Updates in the window the page does not count because the game page files them under PC updates (30 days old, never confirmed on PS5).
    private(set) var pcOnlyLeftOut = 0

    /// bug-324: updates in the window that only press reports name. The game page lists them, this page does not count them (bug-178).
    private(set) var reportedLeftOut = 0

    /// "1 update seen on PC only isn’t in this count." The tile's own words ("Seen on PC only"), never a claim about the player's PS5. Then
    /// the same of updates known only from reports (bug-324); no source is named (V-3).
    var leftOutLine: String? {
        guard !updates.isEmpty else { return nil }
        func line(_ n: Int, _ what: String) -> String? {
            n == 0 ? nil : n == 1 ? "1 update \(what) isn’t in this count." : "\(n) updates \(what) aren’t in this count."
        }
        let lines = [line(pcOnlyLeftOut, "seen on PC only"), line(reportedLeftOut, "known only from reports")].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    init(releases: [Release], since: Date, finished: Bool = false, now: Date = .now, launches: [ContentLaunch] = []) {
        self.since = since
        // "A year or more" counts the last year here too (bug-214), never every launch the feed holds.
        let launchesFrom = since == PlayStatus.openEnded ? now.addingTimeInterval(-Self.yearOrMoreDays * 86_400) : since
        self.launches = launches
            .filter { l in l.day.map { Self.day($0) >= Self.day(launchesFrom) } ?? false }
            .sorted { ($0.day ?? .distantPast) > ($1.day ?? .distantPast) }
        self.finished = finished
        self.now = now
        // "A year or more" has no date, but it is not "ever": an update older than a year, or one the game's page files under PC updates, is
        // not something the player has had since they left (Marcus, Hogwarts Legacy, c689dd1a). It counts the last year.
        let sinceDay = Self.day(since == PlayStatus.openEnded ? now.addingTimeInterval(-Self.yearOrMoreDays * 86_400) : since)
        let live = releases.filter { r in
            r.ps4 != true && r.launch != true && Self.day(r.announcedAt) >= sinceDay
                && r.platforms.contains { $0.platform == .ps5 && $0.status == .live }
        }
        // bug-178 (Quinn on #1051): a press-only row shows quietly on the game page, never as a reason to return or as "out on PS5". The page
        // says how many it left out (bug-324).
        let inWindow = live.filter { !$0.isPressOnlyPS5 }
        reportedLeftOut = live.count - inWindow.count
        // The same rule as the game page's two lists: a likely update 30 days old is a PC update there, never a PS5 one.
        updates = inWindow.filter { $0.staleLikely(now: now) == nil }.sorted { $0.announcedAt > $1.announcedAt }
        // Jun's Silksong, final candidate: "The 2 updates since your break" left out a third, 287 days old and only assumed. The page says
        // so rather than let the count read as the whole year.
        pcOnlyLeftOut = inWindow.count - updates.count
        var seen = Set<String>()
        for r in updates {
            if r.isLikelyOnPS5 { likely += 1 } else { confirmed += 1 }   // pending joins assumed (bug-152, Iris)
            var lines = 0
            var unsortedHere = 0
            var hard: [(rank: Int, text: String)] = []
            for s in r.notes {
                for i in s.items where !i.isPCOnly && !i.note {
                    lines += 1
                    changeCount += 1
                    let c = i.category ?? "other"
                    // api.md: `other` is "the section title says nothing" and a missing category reads as `other`; both are unsorted notes.
                    // (Quinn on 0454de88: Dawnwalker's real notes carry `other`, so counting only a missing category missed them.)
                    if c == "other" { unsortedCount += 1; unsortedHere += 1 }
                    if c == "new" { newCount += 1 } else if c == "fixed" { fixedCount += 1 } else if c == "balance" { balanceCount += 1 }
                    let words = LinkedText.clean(i.text).trimmingCharacters(in: .whitespacesAndNewlines)
                    if s.title != Self.creatorGroup, let rank = Self.difficultyRank(i, text: words) { hard.append((rank: rank, text: words)) }
                    guard c == "new" || c == "fixed" || c == "balance", i.spoiler != true, s.title != Self.creatorGroup else { continue }
                    let text = words
                    guard text.count >= 12, text.count <= 220, !FeedLine.isNotAChange(text), !NoteItem.isGreeting(text),
                          !NoteItem.isSpoilerWarning(text) else { continue }
                    let k = Self.lineKey(text)
                    guard seen.insert(k).inserted else { continue }
                    let line = ComebackLine(text: text, releaseID: r.id,
                                            caption: Self.caption(r, now: now))
                    switch c { case "new": newLines.append(line); case "balance": balanceLines.append(line); default: fixLines.append(line) }
                }
            }
            if !hard.isEmpty { difficultyLines[r.id] = (0...2).flatMap { n in hard.filter { $0.rank == n }.map { $0.text } } }
            if lines == 0 { withoutNotes += 1 }
            if HonestMiss.hasNoNotes(r) { noNotesUpdates += 1 }
            if unsortedHere > 0 { unsortedUpdates += 1 }
        }
    }

    // MARK: Words (spec part 2, "Words": never "since you last played", never claims what's on the player's PS5)

    var eyebrow: String { finished ? "Since you finished" : "Since your break" }

    /// The game page's row that opens this page: "Since your break: 3 PS5 updates"; "In the last year: 2 PS5 updates" for a break or a finish
    /// of a year or more, whose count covers that year only (bug-316, Ezra).
    var rowLine: String {
        guard !updates.isEmpty else { return "\(eyebrow): new content" }
        let n = updates.count
        return "\(since == PlayStatus.openEnded ? "In the last year" : eyebrow): \(n) \(likely == 0 ? "PS5 update" : "update")\(n == 1 ? "" : "s")"
    }

    /// "3 PS5 updates since 14 Aug 2026"; one update: "Patch 2 is out on PS5", or "Patch 2 is likely on PS5" when only assumed.
    var stageLine: String {
        // A break whose only news is a content launch: no update count to give (mf-01).
        if updates.isEmpty, !launches.isEmpty {
            let tail = finished ? "since you finished" : "since your break"
            return launches.count == 1 ? "1 piece of new content \(tail)" : "\(launches.count) pieces of new content \(tail)"
        }
        if updates.count == 1, let r = updates.first {
            // bug-167: once a likely update is 30 days old, say what we know without PS5.
            if let s = r.staleLikely(now: now) {
                if case .outOnPC = s { return "\(r.displayName) is a PC update, not confirmed on PS5" }
                return "\(r.displayName) was announced"
            }
            return likely == 1 ? "\(r.displayName) is likely on PS5" : "\(r.displayName) is out on PS5"
        }
        // Iris (15 Dec): an assumed update is not called a PS5 update; its caption carries the hedge instead.
        // bug-316: "A year or more" has no day to print, and only the last year is counted (bug-214), so the line names that year.
        let when = since == PlayStatus.openEnded ? Self.lastYear : "since \(Self.dayMonthYear(since))"
        return "\(updates.count) \(likely == 0 ? "PS5 updates" : "updates") \(when)"
    }

    /// The groups in page order. Fixes lead only for a bug break; crash, freeze and save fixes come first in that case.
    func groups(lead: ComebackLead) -> [ComebackGroup] {
        let tail = finished ? "since you finished" : "since your break"
        func group(_ heading: String, _ one: String, _ many: String, _ count: Int, _ all: [ComebackLine]) -> ComebackGroup {
            ComebackGroup(heading: heading, countLine: Self.lists(count, one, many), lines: Array(all.prefix(Self.shown)),
                          more: max(0, count - min(all.count, Self.shown)))
        }
        let fixes = group("Fixes \(tail)", "fix", "fixes", fixedCount, lead == .fixes ? Self.urgentFirst(fixLines) : fixLines)
        // For a bug break or a stuck break the lines "What these updates bring" shows are not shown again below it (bug-313, s-082, Iris).
        // The count still counts them.
        let shownAbove = lead == .new ? [] : Set(brings(lead: lead).flatMap(\.changes).map(Self.lineKey))
        let newLeft = newLines.filter { !shownAbove.contains(Self.lineKey($0.text)) }
        let new = group("New \(tail)", "new change", "new changes", newCount, newLeft)
        let balance = group("Balance \(tail)", "balance change", "balance changes", balanceCount, balanceLines)
        let fixesCountOnly = ComebackGroup(heading: fixes.heading, countLine: fixes.countLine, lines: [])
        switch lead {
        case .balance where balanceCount > 0:
            // Balance leads with its lines, New follows with its own, Fixed as a count line only.
            return [balance] + (newLeft.isEmpty ? [] : [new]) + (fixedCount > 0 ? [fixesCountOnly] : [])
        case .fixes:
            // Fixes lead with their lines, then New with its own. With no line left to list there is no New group (Iris, Quinn on #1229), for a stuck break too.
            return (fixedCount > 0 ? [fixes] : []) + (newLeft.isEmpty ? [] : [new])
        case .new, .balance:
            // New leads with its lines; Fixed follows as a count line only.
            var out: [ComebackGroup] = []
            if newCount > 0, lead == .new || !newLeft.isEmpty { out.append(new) }
            if fixedCount > 0 { out.append(fixesCountOnly) }
            return out
        }
    }

    static func lists(_ n: Int, _ one: String, _ many: String) -> String {
        n == 0 ? "" : "Lists \(n) \(n == 1 ? one : many)"
    }

    private static let urgent = try! NSRegularExpression(pattern: #"(?i)\b(crash\w*|freez\w*|hang\w*|save[sd]?|saving|corrupt\w*)\b"#)
    /// Crash, freeze and save fixes first, the rest in feed order (stable).
    static func urgentFirst(_ lines: [ComebackLine]) -> [ComebackLine] {
        let isUrgent: (ComebackLine) -> Bool = { l in urgent.firstMatch(in: l.text, range: NSRange(l.text.startIndex..., in: l.text)) != nil }
        return lines.filter(isUrgent) + lines.filter { !isUrgent($0) }
    }

    static func day(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
        let p = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// A line's caption: the update's name, then "likely on PS5" while that holds, or bug-167's "out on PC 14 Aug 2026" /
    /// "announced 14 Aug 2026" once it is 30 days old. Never a claim about the player's PS5.
    static func caption(_ r: Release, now: Date = .now) -> String {
        if let s = r.staleLikely(now: now) { return "\(r.displayName), \(s.lead) \(dayMonthYear(s.day))" }
        return r.isLikelyOnPS5 ? "\(r.displayName), likely on PS5" : r.displayName
    }

    static func dayMonthYear(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = .gmt; f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }
}
