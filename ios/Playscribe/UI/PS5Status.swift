import Foundation

/// Card B: the update page's PS5 status block (docs/ps5-patch-data.md, spec "PS5 line"). It comes from the PS5 row's state
/// only. We never know what is installed on the player's console, so the version line names the update's number on PS5.
struct PS5StatusLines: Equatable {
    var primary: String
    /// Only for a live update, only when the PS5 row carries the console's own number. Never a PC number.
    var version: String?
    /// A build-list number explained in place (Ezra, copy-update-list-year-and-reported): the update is out on PS5, only its
    /// number is unconfirmed. One plain line, no source names, no promise.
    var note: String?

    static let reportedVersionNote = "Version number not confirmed by the publisher."

    /// The version line is a sentence that must wrap, not a bare number to keep on one line (a press-only number with its hedge).
    var versionIsSentence: Bool { version?.hasSuffix(Self.pressVersionSuffix) == true }
    static let pressVersionSuffix = ", not confirmed by the publisher."

    /// A press-only update's number line (copy-reported-update-version-line, Ezra).
    static func pressVersionLine(_ number: String) -> String { "Version \(number)" + pressVersionSuffix }

    /// bug-206 (Terry's Minecraft, Nadia's decision 19 Dec): a row still "Likely on PS5" a week on keeps those words and adds one line,
    /// in the words the reported-version note already uses. The 30-day "Out on PC" rule is unchanged.
    nonisolated static let unconfirmedNote = "Not confirmed by the publisher."
    nonisolated static let unconfirmedDays = 7

    /// The line under a likely status from day 7 up to the 30-day flip; nil before, after, and for any row the publisher confirms.
    nonisolated static func unconfirmedNote(_ r: Release, now: Date = .now) -> String? {
        guard r.ps5State == .onPS5, r.isLikelyOnPS5, r.staleLikely(now: now) == nil,
              now.timeIntervalSince(r.ps5Date) >= Double(unconfirmedDays) * 86_400 else { return nil }
        return unconfirmedNote
    }

    /// The note under "Reported as 01.006.000"; nil for every other status, an official number, or no number.
    static func note(_ r: Release) -> String? {
        r.ps5State == .onPS5 && isReportedBuild(r) && r.ps5Version?.trimmingCharacters(in: .whitespaces).isEmpty == false ? reportedVersionNote : nil
    }

    /// Both lines in one VoiceOver element.
    /// The backend's source id for a build number read from the PS5 build list (backend/src/store.ts).
    static let buildListSource = "ps5-builds"

    var spoken: String { [primary, version, note].compactMap { $0 }.joined(separator: ". ").replacingOccurrences(of: "\u{2060}", with: "") }

    init(_ r: Release, now: Date = .now) {
        switch r.ps5State {
        case .onPS5 where r.staleLikely(now: now) != nil:
            // bug-167: "Out on PC 14 Aug 2026" or "Announced 14 Aug 2026", and no PS5 number beside a line that makes no PS5 claim.
            primary = Self.staleLine(r, now: now) ?? Self.liveWords(r, now: now)
        case .onPS5:
            primary = Self.liveWords(r, now: now)
            // A build number the backend read from the PS5 build list (source ps5-builds) is reported, not official: it says so
            // (Iris on #617). VoiceOver reads the same words.
            let reported = Self.isReportedBuild(r)
            version = r.ps5Version.flatMap { v in
                let n = v.trimmingCharacters(in: .whitespaces)
                // A word joiner after each dot: a version number never breaks at its dots (Redesign rule). Stripped for VoiceOver.
                let shown = n.replacingOccurrences(of: ".", with: ".\u{2060}")
                // Reported: the chip's words, "Reported as 01.006.000", with no "on PS5": it sits right under "Out on PS5" (bug-127, Iris 9 Dec).
                return n.isEmpty ? nil : reported ? "Reported as \(shown)" : "This update is \(shown) on PS5"
            }
        case .announced: primary = "Announced for PS5"
        case .reported:
            primary = r.isPS4PlayingOnPS5 ? Release.ps4PlaysOnPS5 : "Reported on PS5"
            // bug-178: a press-only PS5 update gives its number only when the press gave one. Under "Reported on PS5" it reads
            // "Version 01.019.000, not confirmed by the publisher." (Ezra, copy-reported-update-version-line): one "Reported", hedge kept.
            if !r.isPS4PlayingOnPS5, let n = r.ps5Version?.trimmingCharacters(in: .whitespaces), !n.isEmpty {
                version = Self.pressVersionLine(n.replacingOccurrences(of: ".", with: ".\u{2060}"))
            }
        case .notPlanned: primary = "Not planned for PS5"
        // Not live and not announced: the page still says so in plain words (the list rows show nothing for it).
        // bug-320: a PC patch with no PS5 row reads as its list row does, never "yet", which would promise it.
        case .pending where r.isPCPatch:
            let seen = Release.StaleLikely.outOnPC(r.latestDate)
            primary = "\(seen.lead) \(seen.day.shortDay)"
            note = seen.pageNote
            return
        case .pending: primary = "Not on PS5 yet"
        }
        note = r.staleLikely(now: now) == nil ? (Self.note(r) ?? Self.unconfirmedNote(r, now: now)) : nil
    }

    /// The lines as the in-place update on the game page shows them (bug-127, Iris 9 Dec): a reported number and its note are left to
    /// the update page and the Tabletop stage, so they never sit in the middle of the notes on the game page (Jun, beta 2). An
    /// official number stays.
    /// The update page's status line, which sits right under the page's date line (the PS5 day). bug-167 (Iris on #1039): a stale
    /// line on that same UTC day reads only its lead ("Out on PC"), so the day is not said twice; a different day keeps its date.
    static func page(_ r: Release, inPlace: Bool, now: Date = .now) -> PS5StatusLines {
        var s = inPlace ? Self.inPlace(r, now: now) : PS5StatusLines(r, now: now)
        if r.ps5State == .onPS5, let stale = r.staleLikely(now: now) { s.note = stale.pageNote }
        return s
    }

    static func inPlace(_ r: Release, now: Date = .now) -> PS5StatusLines {
        var s = PS5StatusLines(r, now: now)
        if isReportedBuild(r) { s.version = nil; s.note = nil }
        return s
    }

    /// bug-152 (Jun, Takashi, beta 4): the words for an update live on PS5 say how we know. A row the publisher hasn't confirmed
    /// (`Release.isLikelyOnPS5`: assumed, pending, or live only because another platform has it) is "Likely on PS5", the wording
    /// the comeback page uses (bug-141, Iris); official and reported rows are "Out on PS5". The update still counts as released
    /// either way (docs/ps5-patch-data.md).
    static let outWords = "Out on PS5"
    static let likelyWords = "Likely on PS5"

    static func liveWords(_ r: Release, now: Date = .now) -> String {
        if let s = r.staleLikely(now: now) { return s.lead }   // bug-167: the date sits beside it (row, eyebrow)
        return r.isLikelyOnPS5 ? likelyWords : outWords
    }

    /// bug-167: "Out on PC 14 Aug 2026" or "Announced 14 Aug 2026" for a likely update 30 days old or more; never a bare date.
    static func staleLine(_ r: Release, now: Date = .now) -> String? {
        r.staleLikely(now: now).map { "\($0.lead) \($0.day.shortDay)" }
    }

    /// The Details "Status" row (bug-152, words by Iris 15 Dec): the same words, then one plain sentence on how we know. "Hasn't",
    /// not "didn't": it can still change, and the line changes when the row turns official. No source names (V-3).
    static func detailsStatus(_ r: Release, now: Date = .now) -> String? {
        guard r.ps5State == .onPS5 else { return nil }
        if let line = staleLine(r, now: now) { return line }
        if r.isLikelyOnPS5 {
            return r.ps5?.verification == .pending && r.ps5?.status == .live
                ? "Likely on PS5. The publisher’s post doesn’t name PS5 yet."
                : "Likely on PS5. The publisher posted this update for PC and hasn’t mentioned PS5."
        }
        // Reported keeps the bare words: its number already says "Reported as …" beside it.
        return r.ps5?.verification == .official ? "Out on PS5. The publisher confirms it." : outWords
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
