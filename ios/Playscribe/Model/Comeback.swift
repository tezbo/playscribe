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

    /// bug-173: what each update in range brings, newest first: up to three updates, each with its PS5 headline and up to three
    /// key changes that are not the headline again. An update with neither is skipped (the groups below still count it).
    /// For a bug break, crash, freeze and save changes come first inside each update's list (Iris).
    func brings(lead: ComebackLead) -> [ComebackBrings] {
        Array(updates.lazy.compactMap { (r: Release) -> ComebackBrings? in
            let head = r.ps5Headline.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            let headKey = head.map(FeedLine.key)
            var rest = r.ps5KeyChanges.filter { FeedLine.key($0) != headKey }
            if lead == .fixes { rest = Self.urgentFirst(rest.map { ComebackLine(text: $0, releaseID: r.id, caption: "") }).map(\.text) }
            let changes = Array(rest.prefix(3))
            guard head != nil || !changes.isEmpty else { return nil }
            return ComebackBrings(releaseID: r.id, title: r.displayName, headline: head, changes: changes, caption: Self.caption(r, now: now),
                                  note: PS5StatusLines.unconfirmedNote(r, now: now))
        }.prefix(3))
    }

    /// A finished game gets the page only when an update adds something (Nadia, 15 Dec).
    var addsSomething: Bool { newCount > 0 }

    /// The count under the name, with a subject (bug-229, Ezra): "The 10 PS5 updates since your break list 38 fixes." for several updates
    /// ("The 10 updates" when any is assumed, "since you finished" for a finished game), "Patch 2 lists 14 fixes." for one. The kind follows
    /// the reason: fixes for a bug break, balance changes for stuck (bug-214), and, for notes the feed never sorted, changes, never "no
    /// fixes" (bug-224). Any other break, or nothing of that kind listed, keeps the update count.
    func countLine(lead: ComebackLead) -> String {
        let counted: (Int, String, String)?
        // bug-233: the count is of the lines the page can show (spoiler, creator, too short or too long, greeting and repeated lines
        // are not), so the lines under it are the lines counted.
        if lead == .balance, balanceLines.count > 0 { counted = (balanceLines.count, "balance change", "balance changes") }
        else if lead == .fixes, fixLines.count > 0 { counted = (fixLines.count, "fix", "fixes") }
        else if lead == .fixes, unsortedCount > 0 { counted = (changeCount, "change", "changes") }
        else { counted = nil }
        guard let (n, one, many) = counted else { return stageLine }
        let what = "\(n) \(n == 1 ? one : many)"
        if updates.count == 1, let r = updates.first { return "\(r.displayName) lists \(what)." }
        let from = finished ? "you finished" : "your break"
        return "The \(updates.count) \(likely == 0 ? "PS5 updates" : "updates") since \(from) list \(what)."
    }

    /// bug-229 (Ezra): for a stuck break, one line when the notes plainly name a difficulty or a mode: "Update 1.1 lists a Story mode." or
    /// "Update 1.1 lists a new difficulty setting." The verb is "lists", never "added", and nothing says "easier". When the notes name
    /// none there is no line. Spoiler lines and PC-only lines are never quoted.
    func modeLine(lead: ComebackLead) -> String? {
        guard lead == .balance else { return nil }
        for r in updates {
            for s in r.notes where s.title != Self.creatorGroup {
                for i in s.items where !i.isPCOnly && i.spoiler != true {
                    let text = i.text.lowercased()
                    if text.contains("story mode") { return "\(r.displayName) lists a Story mode." }
                    if text.contains("difficulty") { return "\(r.displayName) lists a new difficulty setting." }
                }
            }
        }
        return nil
    }

    /// The page's reason line under the stage. A bug break whose updates list no fixes says so (Iris), in the singular for one update.
    func reasonLine(_ base: String?, lead: ComebackLead) -> String? {
        guard let base else { return nil }
        guard lead == .fixes else { return base }
        let n = { (c: Int) in "\(c) \(c == 1 ? "change" : "changes")" }
        if fixedCount == 0 {
            // bug-224 (Ezra's count rule): "no fixes" only when every line is sorted and none is a fix. Unsorted notes say how many
            // changes they list and that a fix may be among them.
            if unsortedCount > 0 {
                let list = updates.count == 1 ? "This update lists" : "These updates list"
                return base + " \(list) \(n(changeCount)). The notes aren’t sorted, so a fix may be among them."
            }
            return base + (updates.count == 1 ? " This update lists no fixes." : " These updates list no fixes.")
        }
        // Mixed: the fixes counted are the sorted ones; the unsorted notes may hold more.
        if unsortedCount > 0 {
            return unsortedUpdates == 1
                ? base + " The notes for one update aren’t sorted, so more fixes may be among its \(n(unsortedCount))."
                : base + " The notes for \(unsortedUpdates) updates aren’t sorted, so more fixes may be among their \(n(unsortedCount))."
        }
        return base
    }
    var isEmpty: Bool { updates.isEmpty }

    init(releases: [Release], since: Date, finished: Bool = false, now: Date = .now) {
        self.since = since
        self.finished = finished
        self.now = now
        let sinceDay = Self.day(since)
        updates = releases
            .filter { r in
                // bug-178 (Quinn on #1051): a press-only row shows quietly on the game page, never as a reason to return or as "out on PS5".
                r.ps4 != true && r.launch != true && !r.isPressOnlyPS5 && Self.day(r.announcedAt) >= sinceDay
                    && r.platforms.contains { $0.platform == .ps5 && $0.status == .live }
            }
            .sorted { $0.announcedAt > $1.announcedAt }
        var seen = Set<String>()
        for r in updates {
            if r.isLikelyOnPS5 { likely += 1 } else { confirmed += 1 }   // pending joins assumed (bug-152, Iris)
            var lines = 0
            var unsortedHere = 0
            for s in r.notes {
                for i in s.items where !i.isPCOnly {
                    lines += 1
                    changeCount += 1
                    let c = i.category ?? "other"
                    // api.md: `other` is "the section title says nothing" and a missing category reads as `other`; both are unsorted notes.
                    // (Quinn on 0454de88: Dawnwalker's real notes carry `other`, so counting only a missing category missed them.)
                    if c == "other" { unsortedCount += 1; unsortedHere += 1 }
                    if c == "new" { newCount += 1 } else if c == "fixed" { fixedCount += 1 } else if c == "balance" { balanceCount += 1 }
                    guard c == "new" || c == "fixed" || c == "balance", i.spoiler != true, s.title != Self.creatorGroup else { continue }
                    let text = LinkedText.clean(i.text).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard text.count >= 12, text.count <= 220, !FeedLine.isNotAChange(text), !NoteItem.isGreeting(text),
                          !NoteItem.isSpoilerWarning(text) else { continue }
                    let k = String(FeedLine.key(text).prefix(40))
                    guard seen.insert(k).inserted else { continue }
                    let line = ComebackLine(text: text, releaseID: r.id,
                                            caption: Self.caption(r, now: now))
                    switch c { case "new": newLines.append(line); case "balance": balanceLines.append(line); default: fixLines.append(line) }
                }
            }
            if lines == 0 { withoutNotes += 1 }
            if unsortedHere > 0 { unsortedUpdates += 1 }
        }
    }

    // MARK: Words (spec part 2, "Words": never "since you last played", never claims what's on the player's PS5)

    var eyebrow: String { finished ? "Since you finished" : "Since your break" }

    /// "3 PS5 updates since 14 Aug 2026"; one update: "Patch 2 is out on PS5", or "Patch 2 is likely on PS5" when only assumed.
    var stageLine: String {
        if updates.count == 1, let r = updates.first {
            // bug-167: once a likely update is 30 days old, say what we know without PS5.
            if let s = r.staleLikely(now: now) {
                if case .outOnPC = s { return "\(r.displayName) is out on PC" }
                return "\(r.displayName) was announced"
            }
            return likely == 1 ? "\(r.displayName) is likely on PS5" : "\(r.displayName) is out on PS5"
        }
        // Iris (15 Dec): an assumed update is not called a PS5 update; its caption carries the hedge instead.
        // bug-214: "A year or more" has no day to print; it counts every update held.
        let from = since == PlayStatus.openEnded ? (finished ? "you finished" : "your break") : Self.dayMonthYear(since)
        return "\(updates.count) \(likely == 0 ? "PS5 updates" : "updates") since \(from)"
    }

    /// The groups in page order. Fixes lead only for a bug break; crash, freeze and save fixes come first in that case.
    func groups(lead: ComebackLead) -> [ComebackGroup] {
        let tail = finished ? "since you finished" : "since your break"
        func group(_ heading: String, _ one: String, _ many: String, _ all: [ComebackLine]) -> ComebackGroup {
            ComebackGroup(heading: heading, countLine: Self.lists(all.count, one, many), lines: Array(all.prefix(Self.shown)),
                          more: max(0, all.count - Self.shown))
        }
        let fixes = group("Fixes \(tail)", "fix", "fixes", lead == .fixes ? Self.urgentFirst(fixLines) : fixLines)
        let new = group("New \(tail)", "new change", "new changes", newLines)
        let balance = group("Balance \(tail)", "balance change", "balance changes", balanceLines)
        let fixesCountOnly = ComebackGroup(heading: fixes.heading, countLine: fixes.countLine, lines: [])
        switch lead {
        case .balance where !balanceLines.isEmpty:
            // Balance leads with its lines, New follows with its own, Fixed as a count line only.
            return [balance] + (!newLines.isEmpty ? [new] : []) + (!fixLines.isEmpty ? [fixesCountOnly] : [])
        case .fixes:
            // Fixes lead with their lines, then New with its own.
            return (!fixLines.isEmpty ? [fixes] : []) + (!newLines.isEmpty ? [new] : [])
        case .new, .balance:
            // New leads with its lines; Fixed follows as a count line only.
            var out: [ComebackGroup] = []
            if !newLines.isEmpty { out.append(new) }
            if !fixLines.isEmpty { out.append(fixesCountOnly) }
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
        // Only the first letter drops to lower case: "out on PC", never "out on pc".
        if let s = r.staleLikely(now: now) { return "\(r.displayName), \(s.lead.prefix(1).lowercased() + s.lead.dropFirst()) \(dayMonthYear(s.day))" }
        return r.isLikelyOnPS5 ? "\(r.displayName), likely on PS5" : r.displayName
    }

    static func dayMonthYear(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = .gmt; f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }
}
