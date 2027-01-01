import Foundation
import SwiftUI

/// 6b intro tour state changes (handoff/0.6.0-intro-tour.md). The views live in UI/IntroTour.swift.
extension AppModel {
    /// UI tests and stills launch with `-qaRoute`: the tour never offers itself there, only from a `tour/…` route.
    static var isQALaunch: Bool { ProcessInfo.processInfo.arguments.contains("-qaRoute") }

    /// A fresh install: nothing added, the old guided welcome not used, the tour neither taken nor skipped.
    var offersTourAtLaunch: Bool {
        !Self.isQALaunch && data.tourDone == nil && data.welcomeDone == nil && data.collection.isEmpty
    }

    /// "Take the tour", or Settings > Replay tour: back to the Library, then step 1. The empty Library then shows its
    /// Popular on PS5 row, which is step 1's anchor when there is no game yet.
    func startTour(picking: Bool = true) {
        tourWelcome = false
        if data.welcomeDone == nil { data.welcomeDone = true }
        nav.tab = .library
        nav.gameID = nil
        nav.detailReleaseID = nil
        nav.returnTab = nil
        // s-tour-b-01: the tour opens on "Which PS5 games do you play?"; its two buttons lead on to the first step.
        if picking { tourPicking = true; tourStep = nil } else { tourStep = .openGame }
    }

    /// s-tour-b-01, s-tour-b-02: "Add N games" (or "Skip for now" with none): the picks join the Library, then the first picked game
    /// whose newest PS5 update has notes opens on that update, read, with the tip under its status block. With none to open
    /// (nothing picked, or no notes anywhere) the Library shows and the tour goes on at its first step.
    func finishTourPicking(adding games: [CatalogGame]) {
        if !games.isEmpty { addGames(games, status: .owned) }
        tourPicking = false
        guard !games.isEmpty else { tourStep = .openGame; return }
        tourOpening = true
        Task { await openFirstTourUpdate(among: games) }
    }

    private func openFirstTourUpdate(among games: [CatalogGame]) async {
        defer { tourOpening = false }
        for g in games {
            // A game just added may still be loading its history; the first one with a notes-bearing newest update wins.
            await refreshHistories([g.id])
            // bug-228b: "newest" is only said of a history the feed served this session. A bundled or cached list can end at an older
            // update (Update 1.1 where the feed's newest is Hotfix 1.2.1), so a game whose history did not load is skipped, never named.
            guard tourOpening, historyStamps[g.id] != nil, let r = Self.firstTourRelease(releases(g.id)) else { continue }
            openRelease(gameID: g.id, releaseID: r.id)
            tourTipRelease = r.id
            tourResumeUpdates = true
            offerTourAlerts(r.id)
            return
        }
        if tourOpening { tourWithoutFirstUpdate(among: games) }
    }

    /// mf-02 (Jun as Aiko: Dome Keeper, a readable game with no PS5 update yet): the tour's two plain steps, never a dead end.
    struct TourNoUpdatePlan: Equatable {
        /// "Open a game" only where a picked game has a PS5 update to read; with none, its "Tap any game to read its latest update." is
        /// false, so the tour goes to "Everything new".
        var step: TourStep
        /// The Library's own alerts offer ("Know when your games update on PS5") when any picked game is one Playscribe can read; a
        /// game it can't get PS5 updates for would be promised alerts we can't send (bug-165).
        var offersAlerts: Bool
    }
    static func tourNoUpdatePlan(hasPS5Update: Bool, anyReadable: Bool) -> TourNoUpdatePlan {
        TourNoUpdatePlan(step: hasPS5Update ? .openGame : .updates, offersAlerts: anyReadable)
    }

    private func tourWithoutFirstUpdate(among games: [CatalogGame]) {
        let plan = Self.tourNoUpdatePlan(hasPS5Update: games.contains { g in releases(g.id).contains(where: \.isPS5Listed) },
                                         anyReadable: games.contains { !cantGetUpdates($0) })
        if plan.offersAlerts, showsNotificationCard { alertsOfferPending = true }
        tourDeadEnd = true
        tourStep = plan.step
    }

    /// After a dead-end tour ends in Done: the Closed Book prompt is owed, once per install. `BookPromptAfterTour` shows it 1 s after
    /// everything ahead of it has gone. Never after Skip tour, which declines the tour. QA launches hold back every prompt but their own.
    func offerBookPromptAfterDeadEnd() {
        guard !Self.isQALaunch || qaTourDeadEnd else { return }
        bookPromptAfterTour = true
    }

    /// The owed prompt's turn: the alerts offer answered (however long it was up), iPhone's own alerts prompt closed, and no toast or
    /// outer cover notice left (one at a time, as bug-240). The Add sheet hides the offer without answering it, so it does not count.
    var bookPromptReady: Bool {
        let offerUnanswered = alertsOfferPending && showsNotificationCard && !alertsAnsweredThisSession
        return bookPromptAfterTour && !offerUnanswered && !alertsPromptUp && toast == nil && outerNotice == nil && !tourActive
    }

    /// 1 s after its turn came (Iris on #1143): shown only on the Library in Closed; anywhere else it is dropped, not kept for later.
    func showBookPromptAfterTour() {
        guard bookPromptReady else { return }
        bookPromptAfterTour = false
        guard lastPose == .closed, nav.tab == .library, nav.gameID == nil, !addSheetOpen, !settingsOpen else { return }
        showPoseTip(.bookPrompt, seconds: 20)
    }

    /// bug-228b: the tip says "newest" only while this release is still the newest of the game's history (a late history can move it).
    /// The QA route holds the tip for its stills, so it is not asked.
    func tourTipStillNewest(_ releaseID: String) -> Bool {
        if qaHoldTourTip { return true }
        guard let gid = nav.gameID else { return false }
        return Self.firstTourRelease(releases(gid))?.id == releaseID
    }

    /// A game's newest PS5 update when it has a notes body; nil otherwise (a game with no notes is never the first one opened, bug-077).
    static func firstTourRelease(_ releases: [Release]) -> Release? {
        guard newestPS5HasNotes(releases) else { return nil }
        return releases.filter(\.isPS5Listed).sorted { newer($0, $1, by: \.ps5Date) }.first
    }

    // MARK: - Pose prompts (s-tour-b-04)

    /// A game with a PS5 update is open, so a Book tip may speak of its update.
    var poseTipOnUpdate: Bool { nav.gameID.map { !ps5Releases($0).isEmpty } ?? false }

    private func poseTipSeen(_ tip: PoseTip) -> Bool { (data.poseTipsSeen ?? []).contains(tip.rawValue) }

    /// Shows a tip once per install: it is marked seen when it appears, so it never returns by itself.
    fileprivate func showPoseTip(_ tip: PoseTip, seconds: Double?) {
        guard !poseTipSeen(tip) else { return }
        data.poseTipsSeen = (data.poseTipsSeen ?? []) + [tip.rawValue]
        poseTip = tip
        AccessibilityNotification.Announcement(tip.announcement(onUpdate: poseTipOnUpdate)).post()
        guard let seconds else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.poseTip == tip { self?.collapsePoseTip() }
        }
    }

    /// The pose changed (DuoReader, never a screen check). Book and Tabletop each get one tip, the first time, in the tour or out of
    /// it; leaving the pose takes its tip away. Not over the welcome or the picker, and not in QA launches, whose stills show the screens.
    func poseChanged(to pose: Pose) {
        lastPose = pose
        if let tip = poseTip {
            switch (tip, pose) {
            case (.bookPrompt, .closed), (.book, .book), (.tabletop, .tabletop): break
            default: poseTip = nil
            }
        }
        if let want = qaPoseTipWanted, want == .book && pose == .book || want == .tabletop && pose == .tabletop { poseTip = want; return }
        guard !Self.isQALaunch, !tourWelcome, !tourPicking else { return }
        switch pose {
        case .book: showPoseTip(.book, seconds: 10)
        case .tabletop: showPoseTip(.tabletop, seconds: nil)
        default: break
        }
    }

    /// 3 s into the first update, in Closed: "Open your Duo like a book". It goes after 20 s, on Not now, or on any tap or scroll elsewhere.
    func offerBookPrompt(pose: Pose) {
        guard pose == .closed, tourResumeUpdates, !Self.isQALaunch else { return }
        showPoseTip(.bookPrompt, seconds: 20)
    }

    func endPoseTip() { collapsePoseTip() }

    /// The in-flow tips collapse and the content moves back up: the standard ease, a fade under Reduce Motion (its transition is `.opacity`).
    private func collapsePoseTip() { withAnimation(.easeOut(duration: 0.25)) { poseTip = nil } }

    /// The tip ends: on Got it, on Skip tour, or when the person leaves the page. Scrolling never ends it (mf-05, Nadia), and it never closes by itself.
    func endTourTip() { tourTipRelease = nil }

    /// "Next" on the first update's tip (bug-339, Terry: "Got it" left the page with nothing on it, so the tour seemed over). The tour goes on
    /// by itself: the alerts card first, where it is due, and as soon as that is answered the Library with "Everything new", 2 of 2.
    func tourTipNext() {
        endTourTip()
        guard tourResumeUpdates else { return }
        tourMovesOn = true
        moveTourOn()
    }

    private func moveTourOn() {
        guard tourMovesOn, tourAlertsRelease == nil else { return }
        tourMovesOn = false
        // The Closed Book prompt had no quiet moment on the update's page, so it is owed once the tour is done, as after a dead end.
        tourOwesBookPrompt = true
        nav.detailReleaseID = nil
        nav.gameTrail = nil
        nav.returnTab = nil
        nav.gameID = nil
        nav.tab = .library
        tourBackInLibrary()
    }

    /// The tip is on its page now: this is the newest update and the player has not acted on the tip yet.
    func tourTipShowing(for releaseID: String) -> Bool { tourTipRelease == releaseID && tourTipStillNewest(releaseID) }

    /// mf-05, Nadia's call after Quinn's stills: one at a time at every text size. The tip stays until the player acts on it, and the alerts
    /// offer comes in the moment the tip is gone, never while it is up, so neither covers the other nor the update's name.
    func tourAlertsOfferVisible(for releaseID: String) -> Bool { tourAlertsRelease == releaseID && !tourTipShowing(for: releaseID) }

    /// s-tour-b-03: the alerts card goes with the tip, only while the system has not been asked yet; already on or denied, no card.
    func offerTourAlerts(_ releaseID: String) {
        tourAlertsOn = false
        tourAlertsRelease = NotificationService.shared.authorization == .notDetermined ? releaseID : nil
    }

    /// "Not now", or the card's end: the tour never asks again.
    func endTourAlerts() { tourAlertsRelease = nil; tourAlertsOn = false; moveTourOn() }

    /// "Turn on alerts": the system prompt. Allowed shows the confirmation for 3 s; denied keeps the card with the Settings link.
    func turnOnTourAlerts() async {
        alertsAnsweredThisSession = true
        if await NotificationService.shared.requestAuthorization() {
            tourAlertsOn = true
            try? await Task.sleep(for: .seconds(3))
            endTourAlerts()
        }
    }

    /// Back in the Library after the first update: the tour goes on at the step that follows.
    func tourBackInLibrary() {
        tourTipRelease = nil
        tourMovesOn = false   // Back was the player's own way on
        endTourAlerts()
        guard tourResumeUpdates else { return }
        tourResumeUpdates = false
        if tourStep == nil && !tourPicking && !tourWelcome { tourStep = .updates }
    }

    /// The picker's tiles: up to `tourPickLimit` games whose newest PS5 update has notes, else plain Popular (never an empty grid).
    func tourPickGames() -> [CatalogGame] { tourPopular(limit: Self.tourPickLimit) }
    static let tourPickLimit = 12

    /// The primary button's words; nil with nothing picked, when "Skip for now" stays alone.
    static func tourPickButton(count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "Add 1 game" : "Add \(count) games"
    }

    /// Next, or the person did what the step points at.
    func advanceTour() {
        guard let step = tourStep else { return }
        guard let next = step.next else {
            let deadEnd = tourDeadEnd || tourOwesBookPrompt
            finishTour()
            if deadEnd { offerBookPromptAfterDeadEnd() }
            // s-tour-b-05: the last step, only where the system offers the outer display; skipped silently elsewhere.
            if offersOuterCoverStep { outerNotice = .tour }
            return
        }
        tourStep = next
    }

    /// Skip (welcome) or Skip tour (any step): ends it for good, where the person is.
    func endTour() {
        tourWelcome = false
        tourPicking = false
        tourOpening = false
        tourTipRelease = nil
        tourMovesOn = false
        tourOwesBookPrompt = false
        endTourAlerts()
        tourResumeUpdates = false
        tourDeadEnd = false
        bookPromptAfterTour = false
        if poseTip == .bookPrompt { poseTip = nil }
        tourStep = nil
        data.tourDone = true
    }

    /// Done: back to the Library, where the alerts soft-ask (N-1) shows by its own rule. No extra popover.
    func finishTour() {
        endTour()
        // bug-082: the Library, with no game open. closeGame() went back one game along the trail, onto the one step 1 had opened.
        nav.detailReleaseID = nil
        nav.updatesRelease = nil
        nav.gameID = nil
        nav.gameTrail = nil
        nav.trailChapters = nil
        nav.returnTab = nil
        nav.tab = .library
    }

    /// bug-077: while the tour runs (its welcome card or any step), the empty Library's game row offers only games whose newest
    /// PS5 update has notes, so the first game a new player opens reads well (Jun's blind playtest: GTA V opened on an update
    /// with no notes). Outside the tour the Popular strip is unfiltered: any game can still be found and added (Nadia).
    var tourActive: Bool { tourWelcome || tourStep != nil || tourPicking || tourOpening || tourTipRelease != nil || tourAlertsRelease != nil }

    /// The tour's row: Popular on PS5 in its own order, keeping the games whose newest PS5 update the app has, from the feed or
    /// the bundled data, has a notes body. A game with no update the app knows of is skipped, as is one only listed by IGDB.
    func tourPopular(limit: Int) -> [CatalogGame] {
        let known = Set((data.simulated + allReleasesMerged).map(\.gameID))
        var byIGDB: [Int: String] = [:]
        for g in feedIndexGames ?? [] { if let i = g.igdbId, byIGDB[i] == nil { byIGDB[i] = g.id } }
        for g in games.values { if let i = g.igdbID { byIGDB[i] = g.id } }   // the catalogue's own id wins
        return Self.tourGames(PS5Index.shared.popular(limit: Self.tourSearchDepth), limit: limit) { g in
            guard let i = g.igdbID, let id = byIGDB[i], known.contains(id) else { return false }
            return Self.newestPS5HasNotes(releases(id))
        }
    }

    /// How far down Popular the tour looks for games with notes.
    static let tourSearchDepth = 400

    /// The fewest games the tour's row may offer; below it the row falls back to plain Popular (Quinn on #677).
    static let tourMinimum = 3

    /// The first `limit` games of `popular`, in order, that qualify. When fewer than `tourMinimum` qualify (a first launch
    /// before the feed has synced, or offline), the first `limit` of Popular unfiltered, so the tour never comes up empty.
    static func tourGames(_ popular: [CatalogGame], limit: Int, qualifies: (CatalogGame) -> Bool) -> [CatalogGame] {
        var out: [CatalogGame] = []
        for g in popular where out.count < limit && qualifies(g) { out.append(g) }
        return out.count < min(tourMinimum, limit) ? Array(popular.prefix(limit)) : out
    }

    /// Whether the newest PS5 update among `releases` (newest by its PS5 date, any order in) has a notes body.
    static func newestPS5HasNotes(_ releases: [Release]) -> Bool {
        guard let newest = releases.filter(\.isPS5Listed).sorted(by: { newer($0, $1, by: \.ps5Date) }).first else { return false }
        return newest.notes.contains { !$0.items.isEmpty }
    }

    /// A step also advances when the person does the thing it points at (opens a game, opens Updates).
    func tourNoticed(openedGame: Bool = false, tab: AppTab? = nil) {
        switch tourStep {
        case .openGame where openedGame: advanceTour()
        case .updates where tab == .updates: advanceTour()
        default: break
        }
    }
}

/// s-tour-b-04: the three pose prompts. Words are Ezra's finals (24 Dec).
enum PoseTip: String {
    case bookPrompt, book, tabletop

    var title: String {
        switch self {
        case .bookPrompt: "Open your Duo like a book"
        case .book: "You’re in Book"
        case .tabletop: "You’re in Tabletop"
        }
    }
    /// `onUpdate`: a game with a PS5 update is open. Without one (the Library, or a game with no update yet: Dome Keeper, bug-319) the Book
    /// words speak of the two pages, never of an update that isn't there.
    func line(onUpdate: Bool) -> String {
        switch self {
        case .bookPrompt where !onUpdate, .book where !onUpdate: "Your Library and games spread across two pages."
        case .bookPrompt: "The game stays on one page and its update opens on the other."
        case .book: "The game stays on this page and its update opens on the other page."
        case .tabletop: "The game art stays on top and what you read is below."
        }
    }
    var button: String { self == .bookPrompt ? "Not now" : "Got it" }
    func announcement(onUpdate: Bool) -> String { "\(title). \(line(onUpdate: onUpdate))" }
}
