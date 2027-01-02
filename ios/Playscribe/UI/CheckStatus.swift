import SwiftUI

/// Offline, empty and error states 2 and 3 (r050-offline-states): the Checked line says only what
/// happened, and a stale game page says so.
enum CheckState: Equatable {
    case checked(Date)
    case failed(offline: Bool)
    case notChecked
}

extension AppModel {
    var checkState: CheckState {
        switch feedStatus {
        case .updated(let d): .checked(d)
        case .offline: .failed(offline: true)
        case .failed: .failed(offline: false)
        case .idle, .refreshing:
            FeedClient.loadCachedChecked().map { .checked($0) } ?? .notChecked
        }
    }

    /// "3 Nov, 14:20"
    static func checkedStamp(_ d: Date) -> String { "\(d.localDayMonth), \(d.formatted(date: .omitted, time: .shortened))" }

    /// bug-104 (Ezra): one Checked format everywhere. "just now", "12 min ago", "3 hours ago" under 24 h, else the date with its year
    /// ("5 Dec 2026"), never a clock time. Local time. Plain facts, no promises.
    static func checkedAgo(_ d: Date, now: Date = .now) -> String {
        let s = max(0, now.timeIntervalSince(d))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86_400 { let h = Int(s / 3600); return "\(h) hour\(h == 1 ? "" : "s") ago" }
        return d.localShortDay   // "22 Oct 2026": the list's own form, so no screen mixes two (Iris)
    }

    /// What VoiceOver reads: "12 minutes ago", "3 hours ago", "22 October 2026".
    static func checkedAgoSpoken(_ d: Date, now: Date = .now) -> String {
        let s = max(0, now.timeIntervalSince(d))
        func n(_ v: Int, _ unit: String) -> String { "\(v) \(unit)\(v == 1 ? "" : "s") ago" }
        if s < 60 { return "just now" }
        if s < 3600 { return n(Int(s / 60), "minute") }
        if s < 86_400 { return n(Int(s / 3600), "hour") }
        return d.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.wide).year())
    }

    /// The Checked line as one phrase, no full stop: "Checked 27 min ago", "Checked 5 Dec 2026" (the game page, the Library's bar and the toast).
    static func checkedLabel(_ d: Date, now: Date = .now) -> String { "Checked \(checkedAgo(d, now: now))" }
    static func checkedLabelSpoken(_ d: Date, now: Date = .now) -> String { "Checked \(checkedAgoSpoken(d, now: now))" }

    static func checkedSentenceSpoken(_ d: Date, now: Date = .now) -> String { "Checked \(checkedAgoSpoken(d, now: now))." }

    /// "Checked 12 min ago." or "Checked 28 Nov." (spec: every game page and update page shows it, always).
    static func checkedSentence(_ d: Date, now: Date = .now) -> String { "Checked \(checkedAgo(d, now: now))." }

    /// Retry: check again and say the result aloud, since the line changes silently (a11y pass).
    func retryCheck() async {
        await refreshFeed()
        let text: String
        switch checkState {
        case .checked(let d): text = Self.checkedLabelSpoken(d)
        case .failed(let offline): text = offline ? "Couldn’t check. Offline" : "Couldn’t check"
        case .notChecked: text = "Not checked yet"
        }
        AccessibilityNotification.Announcement(text).post()
    }

    /// More > Check for updates (Terry, 21 Nov: it gave no feedback). A toast says it is checking, then what happened:
    /// new PS5 updates for this game ("Up to date" would read as the player's PS5 being current; Iris), no new updates with the Checked time, or why it couldn't check. Toasts are announced.
    func checkForUpdates(_ gameID: String) async {
        show(Toast(text: "Checking for updates…", seconds: 30))
        let before = Set(releases(gameID).filter(\.isPS5Listed).map(\.id))
        await refreshFeed()
        await refreshHistories([gameID])
        let added = releases(gameID).filter { $0.isPS5Listed && !before.contains($0.id) }.count
        // About 4 s, longer at accessibility sizes (Iris).
        let seconds: Double = UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory ? 7 : 4
        show(Toast(text: Self.checkResult(checkState, newUpdates: added, at: .now), seconds: seconds))
        // Tabletop's News page is view only, so this is also its retry.
        await NewsStore.shared.load(gameID: gameID, igdbID: game(gameID)?.igdbID)
    }

    /// "2 new updates", "No new updates. Checked 21 Nov, 6:51 am", "Couldn’t check. You’re offline" or "Couldn’t check. Try again later".
    /// "22 Nov, 4:32 am" never splits across lines; the toast breaks after "No new updates." or "Checked" (Iris, AX5).
    static func boundStamp(_ d: Date) -> String { checkedStamp(d).replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// The stamp is when the player checked (`at`), not when the feed was last built: a 4:32 am feed time read as stale
    /// after a 7:15 am check (Mac, a1f48b94).
    static func checkResult(_ state: CheckState, newUpdates: Int, at now: Date) -> String {
        switch state {
        case .checked:
            newUpdates > 0 ? "\(newUpdates) new update\(newUpdates == 1 ? "" : "s")" : "No new updates. \(checkedLabel(now, now: now))"
        case .failed(let offline): offline ? "Couldn’t check. You’re offline" : "Couldn’t check. Try again later"
        case .notChecked: "Couldn’t check. Try again later"
        }
    }

    var feedIsStale: Bool {
        if case .failed = checkState { return true }
        return false
    }
}

/// "Checked 3 Nov, 14:20", "Couldn't check. Offline" or "Not checked yet", with Retry when it failed.
struct CheckedLine: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            switch model.checkState {
            case .checked(let d):
                DateText(AppModel.checkedLabel(d)).accessibilityLabel(AppModel.checkedLabelSpoken(d))
            case .failed(let offline):
                Text(offline ? "Couldn’t check. Offline" : "Couldn’t check")
                RetryButton()
            case .notChecked:
                Text("Not checked yet")
                RetryButton()
            }
        }
        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
    }
}

struct RetryButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { Task { await model.retryCheck() } } label: { Text("Retry").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
            .font(PlayscribeFont.subheadline.weight(.semibold))
            .foregroundStyle(PlayscribeRole.action)
            .tappableFrame()
    }
}

/// A game with no notes never claims "No updates yet" when the check itself failed, nor when the feed does not follow the game
/// at all (it is outside the tracked set): then it says so, and shows no Checked line, since nothing was checked for it.
struct NoUpdatesLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String
    /// Source on add: the state shows here (game page, Book and Open's reading pane). Off where another place owns it (Tabletop's
    /// lower half leads with it, and its stage above the fold shows art and title only).
    var showsSource = true
    @Environment(\.viewOnlyStage) private var viewOnly
    /// The "checked, nothing yet" line. Only a game in the library promises to tell the reader (Tabletop's lower half, Iris): a game
    /// that is only being browsed has no alert to promise, so it says the plain fact.
    /// bug-148 (Iris): a game the player added by hand has no update source, and nothing looks for one; say so plainly. "Added by you"
    /// is its date line just above (the page and hero show both), so it is not repeated here.
    static let addedByYouLine = "\(Brand.name) can’t get PS5 updates for this game, so none show here."
    static func checkedCopy(tabletop: Bool, inLibrary: Bool) -> String {
        "No PS5 updates found yet."   // bug-104 (Ezra): about what Playscribe has found, not a claim about the game
    }
    var body: some View {
        if model.sourceSearchShown(gameID) {
            if showsSource && !viewOnly { SourceSearchLine(gameID: gameID) }
        } else if model.feedTracksGame(gameID) {
            VStack(alignment: .leading, spacing: 2) {
                switch model.checkState {
                // Tabletop's lower half is the only place a reader looks for why there is nothing (Iris, bug-tabletop-game-details-missing).
                case .checked: Text(Self.checkedCopy(tabletop: duo.pose == .tabletop, inLibrary: model.entry(gameID) != nil))
                case .failed, .notChecked: Text("Couldn’t check yet.")
                }
                CheckedLine()
            }
            .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
        } else {
            if model.hasNoPatchSource(gameID) {
                // mf-07 (Ezra): the same label as search, tile and card, then the explanation under it.
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppModel.cantGetCaption).fontWeight(.semibold)
                    Text(Self.addedByYouLine)
                }
                .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .accessibilityElement(children: .combine)
            } else {
                Text("\(Brand.name) isn’t tracking this game’s updates yet.")
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            }
        }
    }
}

/// One line under the header: "Showing saved updates, you're offline", gone on success.
struct StaleHint: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if case .failed(let offline) = model.checkState {
            HStack(spacing: 8) {
                Image(systemName: offline ? "wifi.slash" : "exclamationmark.circle")
                Text(offline ? "Showing saved updates, you’re offline" : "Showing saved updates")
                Spacer(minLength: 0)
                RetryButton()
            }
            .font(PlayscribeFont.footnote)
            .foregroundStyle(PlayscribeRole.textSecondary)
            .padding(.horizontal, 20)
            .accessibilityElement(children: .contain)
        }
    }
}

/// Offline states 5 and 6: nothing released lately. One calm card in the hero slot, never a gap.
struct CaughtUpCard: View {
    @Environment(AppModel.self) private var model

    private var lastUpdate: Date? {
        model.data.collection.flatMap { model.ps5Releases($0.gameID) }
            .filter { $0.ps5State == .onPS5 }.map(\.ps5Date).max()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("You’re all caught up").font(PlayscribeFont.headline)
            DateText(lastUpdate.map { "Last update \(AppModel.tileDay($0))" } ?? "Nothing new in 90 days")
                .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
