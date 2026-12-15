import Testing
import Foundation
@testable import Playscribe

@MainActor
struct PillTimerTests {
    @Test func pillDismissesItself() async throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pill-\(UUID().uuidString).json"))
        m.showPill(gameID: "g", releaseID: "r1", after: 0.1)
        #expect(m.pill?.releaseID == "r1")
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.pill == nil)
    }

    @Test func newerPillSurvivesOlderTimer() async throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pill-\(UUID().uuidString).json"))
        m.showPill(gameID: "g", releaseID: "r1", after: 0.1)
        m.showPill(gameID: "g", releaseID: "r2", after: 5)
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.pill?.releaseID == "r2")
    }

    /// bug-146 (Iris, 15 Dec): 8 s, and the clock waits while a finger is on the pill.
    @Test func pillWaitsWhileTouched() async throws {
        #expect(AppModel.pillSeconds == 8)
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pill-\(UUID().uuidString).json"))
        m.showPill(gameID: "g", releaseID: "r1", after: 0.1)
        m.pillTouched = true
        try await Task.sleep(for: .milliseconds(600))
        #expect(m.pill?.releaseID == "r1", "held while touched")
        m.pillTouched = false
        try await Task.sleep(for: .milliseconds(600))
        #expect(m.pill == nil, "goes once the finger lifts and its time runs out")
    }

    /// bug-146 (Aiko, defect 10): a pushed update's Back names the screen it returns to.
    @Test func pushedUpdateBackNamesWhereItGoes() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pill-\(UUID().uuidString).json"))
        m.nav.tab = .updates
        #expect(m.releaseDetailBackName("no-such-game") == "Updates")
        m.nav.tab = .library
        #expect(m.releaseDetailBackName("no-such-game") == "Library")
        if let g = m.data.collection.first?.gameID, let name = m.game(g)?.name {
            #expect(m.releaseDetailBackName(g) == name)
        }
    }

    /// bug-146 (Aiko, defect 11): reading an update takes its alerts (out, notes added) out of Notification Centre, and only those.
    @Test func readUpdateClearsOnlyItsAlerts() {
        let delivered: [(identifier: String, releaseID: String?)] = [
            ("apns-1", "blueprince@1.7.3"), ("apns-2", "blueprince@1.7.3"), ("apns-3", "hades2@patch2"),
            ("dawnwalker@1.1", nil), ("release-day-silverpalace", nil),
        ]
        #expect(NotificationService.deliveredToRemove(delivered, releaseIDs: ["blueprince@1.7.3"]) == ["apns-1", "apns-2"])
        #expect(NotificationService.deliveredToRemove(delivered, releaseIDs: ["dawnwalker@1.1"]) == ["dawnwalker@1.1"])
        #expect(NotificationService.deliveredToRemove(delivered, releaseIDs: ["nothing"]).isEmpty)
    }
}
