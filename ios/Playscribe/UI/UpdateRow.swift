import SwiftUI

/// s-06 (0.5.6, spec.md "Game page", s3.png): what one row of a game's update list says, patch first. Line one is the patch
/// name (the studio's display name, "Patch 1.7.3"), line two the headline (the feed's own words, never a filler), line three the date and the
/// PS5 line ("Out on PS5"). A release with no patch name leads with its headline alone, so a row is never blank. No version
/// number appears here (a PC number is never shown as a PS5 one), and nothing is joined with a dot.
struct UpdateRowText: Equatable {
    var title: String
    var headline: String?
    var date: String
    /// What VoiceOver reads for the date: the year always, the month in full ("22 October 2026").
    var spokenDate: String
    var status: String?
    /// bug-167: "Out on PC" or "Announced" before the date, in place of the PS5 line, once a likely update is 30 days old.
    var lead: String?
    /// Honest-miss state 1: a PS5 patch with no notes found says "No notes", where the summary would be, and is never hidden.
    var noNotes = false

    init(_ r: Release, now: Date = .now) {
        let name = r.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        // A PS5 row reads the PS5 headline, which drops a PC-only headline (docs/ps5-patch-data.md).
        let raw = (r.isPS5Listed ? r.ps5Headline : r.headline)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = raw.flatMap { $0.isEmpty ? nil : $0 }
        if name.isEmpty {
            title = head ?? "Update"
            headline = nil
        } else {
            title = name
            headline = head.flatMap { $0.caseInsensitiveCompare(name) == .orderedSame ? nil : $0 }
        }
        // The year on every row, "22 Oct 2026" (UTC day): a list that shows it on some rows only reads as inconsistent (Jun, Ezra 27 Nov).
        let day = r.isPS5Listed ? r.ps5Date : r.latestDate
        date = day.shortDay
        spokenDate = day.spokenDay
        status = Self.status(r, now: now)
        if r.ps5State == .onPS5, let stale = r.staleLikely(now: now) {
            lead = stale.lead
            date = stale.day.shortDay
            spokenDate = stale.spoken(day: stale.day.spokenDay)
            status = Release.StaleLikely.notConfirmed
        }
        // bug-217 (Ezra): an update seen only on PC says what we hold, as the update page and the stale rows do: "Out on PC <date>",
        // or "Announced <date>" with no PC sighting. Never a PS5 negative.
        if !r.isPS5Listed, r.ps5State == .pending {
            let onPC = r.platforms.contains { $0.platform == .pc && $0.status == .live }
            lead = onPC ? "PC update" : "Update announced"
            status = Release.StaleLikely.notConfirmed
            spokenDate = "\(lead ?? ""), \(day.spokenDay), not confirmed on PS5"
        }
        noNotes = HonestMiss.hasNoNotes(r)
    }

    /// The PS5 line, from the PS5 row's state only (spec acceptance 3). Pending is never shown to the player.
    static func status(_ r: Release, now: Date = .now) -> String? {
        switch r.ps5State {
        case .onPS5: PS5StatusLines.liveWords(r, now: now)   // "Likely on PS5" when assumed (bug-152)
        case .announced: "Announced for PS5"
        case .reported: r.isPS4PlayingOnPS5 ? Release.ps4PlaysOnPS5 : "Reported on PS5"
        case .notPlanned: "Not planned for PS5"
        case .pending: nil
        }
    }

}

/// One row of a game's update list (s3.png). "New" in accent text, not colour alone, at the end of the patch name's line
/// while unread; a hairline between rows. At accessibility sizes the date and PS5 line stack when they do not share a
/// line, and every line ends on a whole word.
struct UpdateRowLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var release: Release
    var unread: Bool
    var selected: Bool
    /// A hairline above this row, set on every row but the first.
    var divided = false
    /// bug-143: the list already says "No patch notes found yet for the last N PS5 updates" above, so this row leaves out its "No
    /// notes" on screen (VoiceOver still reads it).
    var noNotesSaid = false

    static let nameFont = Font.custom("InstrumentSans-Bold", size: 17, relativeTo: .headline)
    static let newFont = Font.custom("InstrumentSans-Bold", size: 13, relativeTo: .footnote)

    var body: some View {
        let t = UpdateRowText(release)
        let ax = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                WholeWordText(text: t.title, font: Self.nameFont, lines: ax ? 3 : 2, color: PlayscribeRole.textPrimary)
                    .tourSpot(.rowName, update: release.id)
                Spacer(minLength: 0)
                if unread {
                    Text("New").font(Self.newFont).foregroundStyle(PlayscribeRole.newText)
                        .fixedSize()
                }
            }
            if let h = t.headline {
                WholeWordText(text: h, font: PlayscribeFont.subheadline, lines: ax ? 3 : 2, color: PlayscribeRole.textPrimary)
            }
            if t.noNotes && !noNotesSaid {
                Text(HonestMiss.rowNoNotes).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(t.lead.map { "\($0) \(t.date)" } ?? t.date).fixedSize()
                    Spacer(minLength: 0)
                    if let s = t.status { Text(s).fixedSize() }
                }
                VStack(alignment: .leading, spacing: 2) {
                    // Never split inside the date at accessibility sizes: non-breaking spaces keep "16 Sep 2026" whole (Iris, #678).
                    Text((t.lead.map { $0 + " " } ?? "") + t.date.replacingOccurrences(of: " ", with: "\u{00A0}"))
                        .fixedSize(horizontal: false, vertical: true)
                    if let s = t.status { Text(s).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
            // The chips that are not the PS5 line stay with the row (never drop chips): PS4 update, Simulated.
            // A PS4 patch that plays on PS5 says so in its PS5 line; the chip would only repeat it.
            if (release.ps4Label != nil && !release.isPS4PlayingOnPS5) || (release.simulated == true && release.ps5State == .onPS5) {
                FlowLayout(spacing: 6) {
                    if let l = release.ps4Label, !release.isPS4PlayingOnPS5 { Tag(text: l, role: PlayscribeRole.textSecondarySpec) }
                    if release.simulated == true, release.ps5State == .onPS5 { Tag(text: "Simulated", role: PlayscribeRole.tagSimulatedSpec) }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(selected ? PlayscribeRole.chipFill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .top) {
            // Between rows only: the list's first row has none, and the Divider before About marks the end (design, #526).
            if divided { Rectangle().fill(PlayscribeRole.hairline).frame(height: 1).padding(.horizontal, 10).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        // VoiceOver keeps "No notes" inside a run too (Iris): a reader may reach this row without hearing the line above.
        .accessibilityLabel(Self.spoken(t, unread: unread, release: release))
    }

    /// VoiceOver reads the row in its visual order: patch, New, headline, date, PS5 line.
    static func spoken(_ t: UpdateRowText, unread: Bool, release: Release) -> String {
        var parts = [t.title]
        if unread { parts.append("New") }
        if let h = t.headline { parts.append(h) }
        if t.noNotes { parts.append(HonestMiss.rowNoNotes) }
        parts.append(t.spokenDate)
        if let s = t.status { parts.append(s) }
        if let l = release.ps4Label, !release.isPS4PlayingOnPS5 { parts.append(l) }
        return parts.joined(separator: ", ")
    }
}
