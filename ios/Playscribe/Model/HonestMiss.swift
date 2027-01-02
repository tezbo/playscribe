import Foundation

/// Honest-miss states (design/honest-miss/spec.md, Iris 30 Nov): when the latest PS5 notes can't be shown, the app says so in plain
/// words. Plain facts, no promises, no source names. Builds on GR-1, E-3, E-6 and V-2 (a PC patch is never shown as PS5).
enum HonestMiss {
    /// State 1: a PS5 patch is known (live, announced or reported) but no notes text was found for it.
    nonisolated static func hasNoNotes(_ r: Release) -> Bool {
        guard r.isPS5Listed else { return false }
        let summary = (r.ps5Summary ?? r.summary)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return r.noteCount == 0 && summary.isEmpty && r.ps5KeyChanges.isEmpty
    }

    /// The row's secondary line, where the summary would be (game page list, Library tile or row).
    static let rowNoNotes = "No notes"

    /// bug-143 (Jun's beta 4 players, Aiko and Marcus): the newest PS5 updates in a row that have no notes, newest first. Fortnite
    /// showed six rows each saying "No notes".
    static func noNotesRun(_ newestFirst: [Release]) -> [Release] { Array(newestFirst.prefix { hasNoNotes($0) }) }
    static let noNotesRunMinimum = 3

    /// One line above the list for a run of three or more, said once in place of "No notes" on each of those rows. The rows stay
    /// (state 1: never hidden), each still opens its update, and VoiceOver still says "No notes" on each row (Iris: a reader who
    /// swipes straight to a row may never hear this line). "Yet", as N-12: Playscribe keeps looking. Nil for a shorter run.
    static func noNotesRunLine(_ newestFirst: [Release]) -> String? {
        let n = noNotesRun(newestFirst).count
        // bug-344: "found yet" isn't true of an update whose notes we know of, so such a run keeps "No notes" on each row instead.
        guard n >= noNotesRunMinimum, !newestFirst.prefix(n).contains(where: notHeld) else { return nil }
        return noNotesRunWords(n)
    }
    nonisolated static func noNotesRunWords(_ n: Int) -> String { "No patch notes found yet for the last \(n) PS5 updates." }

    /// bug-169 (Ezra, approved by Nadia): a game whose notes no allowed source carries (notesReadable false). The run line says it
    /// from one update up, never "yet"; the update page says two plain lines in place of the "found yet" one.
    static func unreadableRunLine(_ newestFirst: [Release]) -> String? {
        let n = noNotesRun(newestFirst).count
        guard n > 0 else { return nil }
        return n == 1 ? "\(Brand.name) can’t show what changed in the latest PS5 update."
            : "\(Brand.name) can’t show what changed in the last \(n) PS5 updates."
    }
    nonisolated static let pageUnreadable = "Patch notes aren’t available for this game."
    static let pageUnreadableDetail = "\(Brand.name) shows that a new version is out, but not what changed."
    /// VoiceOver, after a Library tile's New update chip (Iris: no new visible text on the tile).
    static let spokenUnreadable = "patch notes not available"

    /// s-notes-link-row-in-app (card wording): the general link row under the no-notes lines, and its caption.
    static let notesLinkLabel = "Official news page"
    static let notesLinkCaption = "Opens the game’s own site. It may not list this update."

    /// The update page, where the notes would be.
    nonisolated static let pageNoNotes = "No patch notes found for this update yet."

    /// bug-344 (Nadia): the publisher's own page lists this PS5 update and we link it, but we don't hold its notes (Elden Ring 1.17.2), so
    /// "found yet" would be untrue. The feed marks each update confirmed by hand on such a page with this source (docs/ps5-patch-data.md,
    /// `ps5Confirmed`). A link alone isn't enough: Fortnite's go to a status page that has no notes either.
    nonisolated static func notHeld(_ r: Release) -> Bool {
        hasNoNotes(r) && r.links?.ps5Page != nil && r.sourceIDs.contains("ps5-confirmed")
    }
    nonisolated static let pageNotHeld = "\(Brand.name) doesn’t have the patch notes for this update."
    /// The second sentence, only where that link is on the same page below it (Ezra).
    nonisolated static let notHeldLink = "The link below goes to the publisher’s page."
    /// The break page, when every counted update is one of those.
    nonisolated static let pagesNotHeld = "\(Brand.name) doesn’t have the patch notes for these updates."

    /// s-notes-alert-app-copy: the first 72 hours after a PS5 update goes live (the window the "patch notes added" alert uses), the
    /// page says what the app does, present tense, no promise (Ezra). After that it is `pageNoNotes`.
    static let pageNotesOnTheWay = "No patch notes found yet. \(Brand.name) looks for them every time it checks for updates."
    static let notesWindow: TimeInterval = 72 * 3600

    /// True while a live, official PS5 update with no notes is inside the window.
    static func notesOnTheWay(_ r: Release, now: Date = .now) -> Bool {
        hasNoNotes(r) && r.ps5State == .onPS5 && now.timeIntervalSince(r.ps5Date) < notesWindow
    }

    /// The line the update page shows where the notes would be.
    static func pageLine(_ r: Release, now: Date = .now) -> String {
        notHeld(r) ? pageNotHeld : notesOnTheWay(r, now: now) ? pageNotesOnTheWay : pageNoNotes
    }

    /// State 2, game page, above the update list. `releases` are one game's, newest first by any platform's date.
    /// Nil when the newest patch is on PS5 (or there are no patches at all).
    static func pcOnlyLine(_ releases: [Release], spoken: Bool = false) -> String? {
        func day(_ d: Date) -> String { spoken ? d.spokenDay : d.shortDay }
        guard let newest = releases.first, !newest.isPS5Listed else { return nil }
        let ps5 = releases.filter(\.isPS5Listed).sorted { AppModel.newer($0, $1, by: \.ps5Date) }
        guard let latest = ps5.first else { return "Updates so far are PC only. None found on PS5 yet." }
        let name = latest.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let on = name.isEmpty ? "Latest on PS5: \(day(latest.ps5Date))." : "Latest on PS5: \(name), \(day(latest.ps5Date))."
        return "The latest update (\(day(newest.latestDate))) is PC only. \(on)"
    }

    /// State 2, update page for a PC-only patch: the band under the header.
    static let pcOnlyBand = "PC only. This update isn’t on PS5."

    /// When the status line above already says "Not planned for PS5", the band says only "PC only." (Ezra and Iris, #718).
    static func pcOnlyBand(for r: Release) -> String {
        PS5StatusLines(r).primary == "Not planned for PS5" ? "PC only." : pcOnlyBand
    }

    // MARK: A missing update page is never blank (spec: "An update page is never left blank", bug-085)

    /// What an update page shows while its release is not there: nothing for the first 0.5 s, a spinner labelled "Loading update"
    /// until 10 s, then E-3.
    enum MissingPhase: Equatable { case quiet, loading, failed }
    static let spinnerAfter: TimeInterval = 0.5
    static let failsAfter: TimeInterval = 10
    static func missingPhase(elapsed: TimeInterval) -> MissingPhase {
        elapsed >= failsAfter ? .failed : elapsed >= spinnerAfter ? .loading : .quiet
    }
    static let loadingLabel = "Loading update"
    static let cantLoad = "Can’t load updates"

    /// What a game's page leads with. Exactly one case per game: a game never shows a blank page (spec acceptance).
    enum Lead: Hashable {
        /// The newest PS5 patch, with notes to read.
        case notes
        /// State 1: the newest PS5 patch is known, no notes text found.
        case noNotes
        /// State 2: the newest patch overall is PC only; a PS5 patch (with or without notes) is named above the list, or none exists.
        case pcOnlyLatest
        /// GR-1: no PS5 release known at all ("Out on PS5 since …", "Watching for PS5 notes").
        case noRelease
    }

    /// `releases` are one game's, newest first by any platform's date (AppModel.releases).
    static func lead(_ releases: [Release]) -> Lead {
        if pcOnlyLine(releases) != nil { return .pcOnlyLatest }
        guard let newest = releases.filter(\.isPS5Listed).sorted(by: { AppModel.newer($0, $1, by: \.ps5Date) }).first else { return .noRelease }
        return hasNoNotes(newest) ? .noNotes : .notes
    }

    /// State 3: "Couldn’t check for new PS5 updates since 28 Nov 2026." It replaces the Checked line; no Retry (a player can't fix a
    /// source). With no known good read: "Couldn’t check for new PS5 updates." (no "yet": after a failure it reads like a promise; Iris, Ezra) Plain facts, secondary text.
    static func unreachableLine(since: Date?, spoken: Bool = false) -> String {
        guard let since else { return "Couldn’t check for new PS5 updates." }
        let d = spoken ? since.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.wide).year()) : since.localShortDay
        return "Couldn’t check for new PS5 updates since \(d)."
    }
}
