import Foundation
import Testing
@testable import Playscribe

/// s-notes-offer-alerts-early (Iris, 5 Dec; N-1, F-5): the first alerts offer rides a bottom inset after games are added.
@MainActor
struct EarlyAlertsOfferTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "early-\(UUID().uuidString).json"))
    }

    @Test func addingAGameWithTheCardDueArmsTheOffer() throws {
        let m = model()
        #expect(!m.alertsOfferPending)
        let g = try #require(m.game("dawnwalker"))
        m.addGames([g], status: .owned)
        #expect(m.alertsOfferPending == m.showsNotificationCard, "armed exactly when the alerts card is due")
        if m.showsNotificationCard {
            #expect(m.earlyAlertsOfferDue)
            m.toast = nil
            #expect(m.showsEarlyAlertsOffer)
        }
    }

    /// Iris on #816: the "Added … Undo" toast sat on the card's buttons, so the offer waits for it and the list card stays away meanwhile.
    @Test func itWaitsForTheUndoToastToGo() throws {
        let m = model()
        let g = try #require(m.game("dawnwalker"))
        m.addGames([g], status: .owned)
        guard m.showsNotificationCard else { return }
        m.toast = Toast(text: "Added")
        #expect(m.earlyAlertsOfferDue && !m.showsEarlyAlertsOffer)
        m.toast = nil
        #expect(m.showsEarlyAlertsOffer)
    }

    @Test func itNeverShowsDuringTheTourOrWithTheSheetOpenOrAfterAnAnswer() throws {
        let m = model()
        m.alertsOfferPending = true
        m.data.collection = []
        let g = try #require(m.game("dawnwalker"))
        m.addGames([g], status: .owned)
        m.toast = nil
        guard m.showsEarlyAlertsOffer else { return }   // authorization already decided on this machine
        m.addSheetOpen = true
        #expect(!m.showsEarlyAlertsOffer)
        m.addSheetOpen = false
        m.tourStep = .openGame
        #expect(!m.showsEarlyAlertsOffer)
        m.tourStep = nil
        m.snoozeNotificationCard()
        #expect(!m.showsEarlyAlertsOffer, "Not now rests it; the list card takes over on its return")
    }
}
