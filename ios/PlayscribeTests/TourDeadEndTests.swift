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
}
