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
        guard picking else { tourStep = .openGame; return }
        tourStep = nil
        if data.collection.isEmpty { tourPicking = true } else { replayTour() }
    }

    /// bug-338 (Terry, Iris's tour-082 spec): with games in the Library the tour asks for none and adds none. It starts at step 1 on the
    /// player's own game with the newest PS5 update that has notes, and leaves that update unread if it was.
    private func replayTour() {
        let own = data.collection.compactMap { game($0.gameID) }
        let ready = own.compactMap { g in Self.firstTourRelease(tourReleases(g.id)).map { (game: g, day: $0.ps5Date) } }.sorted { $0.day > $1.day }.map(\.game)
        // Each is checked against the feed before it is called the newest (bug-228b), so only a few are tried.
        let tries = Array((ready.isEmpty ? own : ready).prefix(5))
        tourOpening = true
        Task { await openFirstTourUpdate(among: tries, replay: true) }
    }

    /// s-tour-b-01, s-tour-b-02: "Add N games" (or "Skip for now" with none): the picks join the Library, then the first picked game
    /// whose newest PS5 update has notes opens on that update, read, with the tip under its status block. With none to open
    /// (nothing picked, or no notes anywhere) the Library shows and the tour goes on at its first step.
    func finishTourPicking(adding games: [CatalogGame]) {
        // bug-338: a pick the library already holds is that game, not a second copy of it.
        let games = games.map(libraryGame)
        if !games.isEmpty { addGames(games, status: .owned) }
        tourPicking = false
        guard !games.isEmpty else { tourStep = .openGame; return }
        tourOpening = true
        Task { await openFirstTourUpdate(among: games) }
    }

    private func openFirstTourUpdate(among games: [CatalogGame], replay: Bool = false) async {
        defer { tourOpening = false }
        for g in games {
            // A game just added may still be loading its history; the first one with a notes-bearing newest update wins.
            await refreshHistories([g.id])
            // bug-228b: "newest" is only said of a history the feed served this session. A bundled or cached list can end at an older
            // update (Update 1.1 where the feed's newest is Hotfix 1.2.1), so a game whose history did not load is skipped, never named.
            guard tourOpening, historyStamps[g.id] != nil, let r = Self.firstTourRelease(tourReleases(g.id)) else { continue }
            tourKeepsUnread = replay && isUnread(r) ? r.id : nil
            openRelease(gameID: g.id, releaseID: r.id)
            tourTipRelease = r.id
            tourResumeUpdates = true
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
        let plan = Self.tourNoUpdatePlan(hasPS5Update: games.contains { g in !Self.tourListed(tourReleases(g.id)).isEmpty },
                                         anyReadable: games.contains { !cantGetUpdates($0) })
        if plan.offersAlerts, showsNotificationCard { alertsOfferPending = true }
        tourDeadEnd = true
        if plan.step == .updates { showTourStepTwo() } else { tourStep = plan.step }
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
        return bookPromptAfterTour && !offerUnanswered && !alertsPromptUp && toast == nil && !outerNoticeOwed && outerNotice == nil && !tourActive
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
        return Self.firstTourRelease(tourReleases(gid))?.id == releaseID
    }

    /// bug-340: the PS5 rows of the game's list, newest first, as `timelineSplit` has them. Never one the list puts under "PC updates"
    /// (Elden Ring's Patch 1.17: PS5 only assumed, more than 30 days ago), and never a launch marker.
    static func tourListed(_ releases: [Release]) -> [Release] {
        releases.filter { $0.isPS5Listed && $0.staleLikely() == nil && $0.launch != true }.sorted { newer($0, $1, by: \.ps5Date) }
    }

    /// A game's newest PS5 update when it has a notes body; nil otherwise (a game with no notes is never the first one opened, bug-077).
    static func firstTourRelease(_ releases: [Release]) -> Release? {
        guard newestPS5HasNotes(releases) else { return nil }
        return tourListed(releases).first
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

    /// Step 1's "Next" (bug-339, Terry: "Got it" left the page with nothing on it, so the tour seemed over): straight on to step 2.
    func tourTipNext() { showTourStepTwo() }

    /// Step 2, on the Updates tab it is about, from Next, from Back on step 1, and from a tour with no update to open.
    func showTourStepTwo() {
        tourTipRelease = nil
        endTourAlerts()
        tourResumeUpdates = false
        if let id = tourKeepsUnread { markRead(id, false); tourKeepsUnread = nil }
        closeForTour()
        nav.tab = .updates
        tourStep = .updates
    }

    /// No game and no update open, in any tab.
    private func closeForTour() {
        // bug-082: closeGame() went back one game along the trail, onto the one step 1 had opened.
        nav.detailReleaseID = nil
        nav.updatesRelease = nil
        nav.gameID = nil
        nav.gameTrail = nil
        nav.trailChapters = nil
        nav.returnTab = nil
    }

    /// A late history can move the game's newest update while step 1 is up: the step follows it, or goes on where nothing is left to show.
    func tourFollowsNewest() {
        guard let id = tourTipRelease, let gid = nav.gameID, !tourTipStillNewest(id) else { return }
        guard let r = Self.firstTourRelease(tourReleases(gid)) else { showTourStepTwo(); return }
        openRelease(gameID: gid, releaseID: r.id)
        tourTipRelease = r.id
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
    func endTourAlerts() { tourAlertsRelease = nil; tourAlertsOn = false }

    /// "Turn on alerts": the system prompt. Allowed shows the confirmation for 3 s; denied keeps the card with the Settings link.
    func turnOnTourAlerts() async {
        alertsAnsweredThisSession = true
        if await NotificationService.shared.requestAuthorization() {
            tourAlertsOn = true
            try? await Task.sleep(for: .seconds(3))
            endTourAlerts()
        }
    }

    /// Back from step 1 by any other way (a swipe, Back): the tour goes on at step 2 (bug-339).
    func tourBackInLibrary() {
        tourTipRelease = nil
        endTourAlerts()
        guard tourResumeUpdates else { return }
        tourResumeUpdates = false
        if tourStep == nil && !tourPicking && !tourWelcome { showTourStepTwo() }
    }

    /// The picker's tiles: up to `tourPickLimit` games whose newest PS5 update has notes, else plain Popular (never an empty grid).
    func tourPickGames() -> [CatalogGame] { tourPopular(limit: Self.tourPickLimit, skippingLibrary: true) }
    static let tourPickLimit = 12

    /// The primary button's words; nil with nothing picked, when "Skip for now" stays alone.
    static func tourPickButton(count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "Add 1 game" : "Add \(count) games"
    }

    /// Next, or the person did what the step points at.
    func advanceTour() {
        guard let step = tourStep else { return }
        guard step.next != nil else {
            finishTour()
            // The ending is one for every route (bug-339), one thing at a time: "That’s the tour." first, where the
            // player lands, then the outer cover notice, where the system offers the outer display (s-tour-b-05), then the Library's own
            // alerts offer, then the Closed Book prompt.
            offerBookPromptAfterDeadEnd()
            if showsNotificationCard, data.collection.contains(where: { c in game(c.gameID).map { !cantGetUpdates($0) } ?? false }) { alertsOfferPending = true }
            outerNoticeOwed = offersOuterCoverStep
            show(Toast(text: TourCopy.done, seconds: 4))
            return
        }
        showTourStepTwo()
    }

    /// The owed notice's turn: the message gone, and the player on the Library with nothing open over it. Moved on, it waits for them there.
    var outerNoticeReady: Bool {
        outerNoticeOwed && outerNotice == nil && toast == nil && !tourActive && !alertsPromptUp
            && nav.tab == .library && nav.gameID == nil && !addSheetOpen && !settingsOpen && !linksSheetOpen && tagExplainer == nil
            && !keepCurrentDetailsOpen && player == nil && trailer == nil && shareReleaseID == nil
    }

    func showOwedOuterNotice() {
        guard outerNoticeReady else { return }
        outerNoticeOwed = false
        outerNotice = .tour
    }

    /// "Skip tour" on a step: the player stays on the page they are on, and is told where the tour is.
    func skipTour() {
        endTour()
        show(Toast(text: TourCopy.skipped, seconds: 4))
    }

    /// Skip (welcome) or Skip tour (any step): ends it for good, where the person is.
    func endTour() {
        tourWelcome = false
        tourPicking = false
        tourOpening = false
        tourTipRelease = nil
        tourKeepsUnread = nil
        outerNoticeOwed = false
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
        closeForTour()
        nav.tab = .library
    }

    /// bug-077: while the tour runs (its welcome card or any step), the empty Library's game row offers only games whose newest
    /// PS5 update has notes, so the first game a new player opens reads well (Jun's blind playtest: GTA V opened on an update
    /// with no notes). Outside the tour the Popular strip is unfiltered: any game can still be found and added (Nadia).
    var tourActive: Bool { tourWelcome || tourStep != nil || tourPicking || tourOpening || tourTipRelease != nil || tourAlertsRelease != nil }

    /// The tour's row: Popular on PS5 in its own order, keeping the games whose newest PS5 update the app has, from the feed or
    /// the bundled data, has a notes body. A game with no update the app knows of is skipped, as is one only listed by IGDB.
    /// `skippingLibrary`: on a replay the picker does not offer games the library already holds, as Add's Popular doesn't (A-2, bug-338).
    func tourPopular(limit: Int, skippingLibrary: Bool = false) -> [CatalogGame] {
        let known = Set((data.simulated + allReleasesMerged).map(\.gameID))
        var byIGDB: [Int: String] = [:]
        for g in feedIndexGames ?? [] { if let i = g.igdbId, byIGDB[i] == nil { byIGDB[i] = g.id } }
        for g in games.values { if let i = g.igdbID { byIGDB[i] = g.id } }   // the catalogue's own id wins
        let held = skippingLibrary ? Set(data.collection.compactMap { game($0.gameID)?.igdbID }) : []
        let offered = PS5Index.shared.popular(limit: Self.tourSearchDepth).filter { g in g.igdbID.map { !held.contains($0) } ?? true }
        return Self.tourGames(offered, limit: limit) { g in
            guard let i = g.igdbID, let id = byIGDB[i], known.contains(id) else { return false }
            return Self.newestPS5HasNotes(tourReleases(id))
        }
    }

    /// "Open a game" points at, and speaks of, only a game whose newest PS5 update has notes (Iris, 2 Jan).
    func tourOpens(_ g: CatalogGame) -> Bool { Self.newestPS5HasNotes(tourReleases(of: g)) }
    /// A game's updates, under its own id or, for a Popular tile outside the catalogue ("igdb-N", nothing held under it until it is opened),
    /// under the feed's id, which is where `tourPopular` read them to offer it. Writes nothing: it runs while a view draws.
    private func tourReleases(of g: CatalogGame) -> [Release] {
        let own = tourReleases(g.id)
        guard own.isEmpty, let i = g.igdbID,
              let id = games.values.first(where: { $0.igdbID == i })?.id ?? feedIndexGames?.first(where: { $0.igdbId == i })?.id else { return own }
        return tourReleases(id)
    }
    /// "Open a game" with a game open whose history came after it: step 1 can go on to its newest update (the player has opened nothing else).
    var tourOpenedGameReady: Bool {
        guard tourStep == .openGame, let id = nav.gameID, nav.detailReleaseID == nil else { return false }
        return Self.firstTourRelease(tourReleases(id)) != nil
    }
    /// Whether the Library on screen has one: its own games, or its Popular row while it is empty. Never on a game's own page, where the
    /// step stays when that game has no notes or its history is still on its way: there is no game there to tap.
    var tourHasGameToOpen: Bool {
        guard nav.gameID == nil else { return false }
        return data.collection.isEmpty ? tourPopular(limit: 18).contains(where: tourOpens) : data.collection.contains { game($0.gameID).map(tourOpens) ?? false }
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
        guard let newest = tourListed(releases).first else { return false }
        return newest.notes.contains { !$0.items.isEmpty }
    }

    /// A step also advances when the person does the thing it points at (opens a game, opens Updates).
    func tourNoticed(openedGame: Bool = false, tab: AppTab? = nil) {
        switch tourStep {
        case .openGame where openedGame:
            // The player opened the game themselves: its newest update is the same step 1, and step 2 waits for Next (bug-339).
            if let r = nav.gameID.flatMap({ Self.firstTourRelease(tourReleases($0)) }) {
                tourStep = nil
                openRelease(gameID: r.gameID, releaseID: r.id)
                tourTipRelease = r.id
                tourResumeUpdates = true
            }
            // No notes to read: the player stays on the page they opened, still on step 1 with Next showing (Iris, 2 Jan).
        // Step 2 is on the Updates tab, so opening that tab never ends the tour.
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
