import Foundation
import Testing
@testable import Playscribe

/// mf-02 (Jun as Aiko, Dome Keeper: a readable game, no PS5 update yet): "Add N games" with no first update to open is never a dead end.
struct TourDeadEndTests {
    /// Dome Keeper: no PS5 update at all, a game Playscribe can read. "Tap any game to read its latest update." would be false, so the tour
    /// goes to "Everything new", and the Library's alerts offer shows when it ends.
    @Test func aReadableGameWithNoPS5UpdateSkipsOpenAGameAndGetsTheAlertsOffer() {
        let plan = AppModel.tourNoUpdatePlan(hasPS5Update: false, anyReadable: true)
        #expect(plan.step == .updates)
        #expect(plan.offersAlerts)
    }

    /// An update without notes still reads (its page says so), so step 1 stays true.
    @Test func aPickWithAnUpdateButNoNotesKeepsOpenAGame() {
        let plan = AppModel.tourNoUpdatePlan(hasPS5Update: true, anyReadable: true)
        #expect(plan.step == .openGame)
        #expect(plan.offersAlerts)
    }

    /// Every pick one Playscribe cannot get PS5 updates for: no alerts offer (it would promise alerts we cannot send, bug-165); the tour
    /// still runs its steps to the Library, which carries its own "can't get PS5 updates" line.
    @Test func everyPickUnreadableGetsNoAlertsOfferButStillAnEnd() {
        let plan = AppModel.tourNoUpdatePlan(hasPS5Update: false, anyReadable: false)
        #expect(plan.step == .updates)
        #expect(!plan.offersAlerts)
    }

    /// One readable and one not: the offer still shows (it is true for the readable one).
    @Test func aMixedPickStillGetsTheOffer() {
        #expect(AppModel.tourNoUpdatePlan(hasPS5Update: false, anyReadable: true).offersAlerts)
    }

    // MARK: - The Closed Book prompt after Done

    /// A model whose dead-end tour was just finished with Done, on the Library in Closed, with no offer due.
    @MainActor private func finishedTour() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "deadend-\(UUID().uuidString).json"))
        m.data.collection = []
        m.lastPose = .closed
        m.tourDeadEnd = true
        m.tourStep = .updates
        m.advanceTour()
        m.outerNoticeOwed = false   // the tour's last step, where the simulator offers the outer display
        m.toast = nil
        return m
    }

    @Test @MainActor func thePromptFollowsDoneWhenNothingIsAheadOfIt() {
        let m = finishedTour()
        #expect(m.bookPromptReady)
        m.showBookPromptAfterTour()
        #expect(m.poseTip == .bookPrompt)
        #expect(!m.bookPromptReady, "its turn is used")
    }

    /// Iris on #1143: the offer was up for over a minute and the prompt never came. Nothing counts time now, only the answer.
    @Test @MainActor func thePromptWaitsForTheOffersAnswer() throws {
        let m = finishedTour()
        let g = try #require(m.game("dawnwalker"))
        m.addGames([g], status: .owned)
        m.toast = nil
        guard m.showsEarlyAlertsOffer else { return }   // authorization already decided on this machine
        #expect(!m.bookPromptReady)
        m.showBookPromptAfterTour()
        #expect(m.poseTip == nil && m.bookPromptAfterTour, "still owed while the offer is up")
        m.addSheetOpen = true
        #expect(!m.bookPromptReady, "Add hides the offer, it does not answer it")
        m.addSheetOpen = false
        m.snoozeNotificationCard()
        #expect(m.bookPromptReady)
        m.showBookPromptAfterTour()
        #expect(m.poseTip == .bookPrompt)
    }

    @Test @MainActor func thePromptWaitsForTheSystemPromptToastAndNotice() {
        let m = finishedTour()
        m.alertsPromptUp = true
        #expect(!m.bookPromptReady)
        m.alertsPromptUp = false
        m.toast = Toast(text: "Added")
        #expect(!m.bookPromptReady)
        m.toast = nil
        m.outerNotice = .tour
        #expect(!m.bookPromptReady)
        m.outerNotice = nil
        #expect(m.bookPromptReady)
    }

    /// Off the Library, or out of Closed, when its turn comes: dropped, and it does not come back with the Library.
    @Test @MainActor func thePromptIsDroppedAwayFromTheClosedLibrary() {
        let away: [(AppModel) -> Void] = [
            { $0.lastPose = .book }, { $0.nav.tab = .updates }, { $0.nav.gameID = "dawnwalker" }, { $0.addSheetOpen = true }, { $0.settingsOpen = true },
        ]
        for leave in away {
            let m = finishedTour()
            leave(m)
            m.showBookPromptAfterTour()
            #expect(m.poseTip == nil && !m.bookPromptAfterTour)
        }
    }

    @Test @MainActor func skipTourNeverOwesThePrompt() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "deadend-\(UUID().uuidString).json"))
        m.tourDeadEnd = true
        m.tourStep = .updates
        m.endTour()
        #expect(!m.bookPromptAfterTour && !m.bookPromptReady)
    }
}
