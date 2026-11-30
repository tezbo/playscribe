import Foundation

/// Honest-miss states (design/honest-miss/spec.md, Iris 30 Nov): when the latest PS5 notes can't be shown, the app says so in plain
/// words. Plain facts, no promises, no source names. Builds on GR-1, E-3, E-6 and V-2 (a PC patch is never shown as PS5).
enum HonestMiss {
    /// State 1: a PS5 patch is known (live, announced or reported) but no notes text was found for it.
    static func hasNoNotes(_ r: Release) -> Bool {
        guard r.isPS5Listed else { return false }
        let summary = (r.ps5Summary ?? r.summary)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return r.noteCount == 0 && summary.isEmpty && r.ps5KeyChanges.isEmpty
    }

    /// The row's secondary line, where the summary would be (game page list, Library tile or row).
    static let rowNoNotes = "No notes"

    /// The update page, where the notes would be.
    static let pageNoNotes = "No patch notes found for this update yet."

    /// State 2, game page, above the update list. `releases` are one game's, newest first by any platform's date.
    /// Nil when the newest patch is on PS5 (or there are no patches at all).
    static func pcOnlyLine(_ releases: [Release]) -> String? {
        guard let newest = releases.first, !newest.isPS5Listed else { return nil }
        let ps5 = releases.filter(\.isPS5Listed).sorted { AppModel.newer($0, $1, by: \.ps5Date) }
        guard let latest = ps5.first else { return "Updates so far are PC only. None found on PS5 yet." }
        let name = latest.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let on = name.isEmpty ? "Latest on PS5: \(latest.ps5Date.shortDay)." : "Latest on PS5: \(name), \(latest.ps5Date.shortDay)."
        return "The latest update (\(newest.latestDate.shortDay)) is PC only. \(on)"
    }

    /// State 2, update page for a PC-only patch: the band under the header.
    static let pcOnlyBand = "PC only. This update isn’t on PS5."
}
