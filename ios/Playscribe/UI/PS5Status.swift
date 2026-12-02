import Foundation

/// Card B: the update page's PS5 status block (docs/ps5-patch-data.md, spec "PS5 line"). It comes from the PS5 row's state
/// only. We never know what is installed on the player's console, so the version line names the update's number on PS5.
struct PS5StatusLines: Equatable {
    var primary: String
    /// Only for a live update, only when the PS5 row carries the console's own number. Never a PC number.
    var version: String?
    /// "Reported on PS5" explained in place (Ezra, copy-update-list-year-and-reported): one plain line, no source names, no promise.
    var note: String?

    static let reportedNote = "Not confirmed by the publisher yet."

    /// The note under a "Reported on PS5" status alone (the update list row, the Details status): "Out on PS5" gets none there.
    static func statusNote(_ r: Release) -> String? { r.ps5State == .reported && !r.isPS4PlayingOnPS5 ? reportedNote : nil }

    /// The note wherever "Reported" shows: a reported update (the list hides those today, except PS4 patches, which already say
    /// what they are), and an update out on PS5 whose number came from the PS5 build list ("Reported as 01.006.000 on PS5").
    static func note(_ r: Release) -> String? {
        if let n = statusNote(r) { return n }
        if r.ps5State == .onPS5, isReportedBuild(r), r.ps5Version?.trimmingCharacters(in: .whitespaces).isEmpty == false { return reportedNote }
        return nil
    }

    /// Both lines in one VoiceOver element.
    /// The backend's source id for a build number read from the PS5 build list (backend/src/store.ts).
    static let buildListSource = "ps5-builds"

    var spoken: String { [primary, version, note].compactMap { $0 }.joined(separator: ". ").replacingOccurrences(of: "\u{2060}", with: "") }

    init(_ r: Release) {
        switch r.ps5State {
        case .onPS5:
            primary = "Out on PS5"
            // A build number the backend read from the PS5 build list (source ps5-builds) is reported, not official: it says so
            // (Iris on #617). VoiceOver reads the same words.
            let reported = Self.isReportedBuild(r)
            version = r.ps5Version.flatMap { v in
                let n = v.trimmingCharacters(in: .whitespaces)
                // A word joiner after each dot: a version number never breaks at its dots (Redesign rule). Stripped for VoiceOver.
                let shown = n.replacingOccurrences(of: ".", with: ".\u{2060}")
                return n.isEmpty ? nil : reported ? "Reported as \(shown) on PS5" : "This update is \(shown) on PS5"
            }
        case .announced: primary = "Announced for PS5"
        case .reported: primary = r.isPS4PlayingOnPS5 ? Release.ps4PlaysOnPS5 : "Reported on PS5"
        case .notPlanned: primary = "Not planned for PS5"
        // Not live and not announced: the page still says so in plain words (the list rows show nothing for it).
        case .pending: primary = "Not on PS5 yet"
        }
        note = Self.note(r)
    }

    /// True when the PS5 number came from the PS5 build list (reported, not official).
    static func isReportedBuild(_ r: Release) -> Bool { r.ps5?.version?.sourceID == buildListSource }

    /// The short PS5 number for a chip or a one-line status: the bare number when official, "Reported as <n>" when it came from
    /// the build list (Iris on #619: the Tabletop plate and the cover chip match the update page line). VoiceOver reads the same
    /// words. Nil without a PS5 number; never a PC number.
    static func buildChip(_ r: Release) -> String? {
        guard let n = r.ps5Version?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
        return isReportedBuild(r) ? "Reported as \(n)" : n
    }
}
