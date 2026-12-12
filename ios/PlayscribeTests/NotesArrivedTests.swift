import Testing
import Foundation
@testable import Playscribe

/// s-notes-arrived-app: the notes-arrived alert routes like any release alert (N-6), shows its own pill in the foreground (N-7)
/// and never touches read state or the badge (N-8). Payload: docs/api.md, "Notes arrived push".
struct NotesArrivedTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "na-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    private let payload: [AnyHashable: Any] = ["gameId": "dawnwalker", "releaseId": "dawnwalker@1.1", "kind": "notes-arrived", "verification": "official"]

    @Test("The payload routes to the release, as a release alert does (N-6)")
    func theRouteIsTheRelease() {
        #expect(NotificationRoute(identifier: "x", userInfo: payload) == .release(gameID: "dawnwalker", releaseID: "dawnwalker@1.1"))
    }

    @Test("Tapping it opens that update's page in every pose model: pushed in Closed and Open, selected in Book and Tabletop (N-6)")
    func opensTheUpdateInEveryPose() throws {
        for pose: Pose in [.closed, .flat, .book, .tabletop] {
            let m = model()
            let r = try #require(m.ps5Releases("dawnwalker").first)
            m.livePose = pose
            m.open(NotificationRoute(identifier: "x", userInfo: ["gameId": "dawnwalker", "releaseId": r.id, "kind": "notes-arrived"]))
            #expect(m.nav.gameID == "dawnwalker", "\(pose)")
            if pose == .closed || pose == .flat {
                #expect(m.nav.detailReleaseID == r.id, "\(pose)")
            } else {
                #expect(m.selectedRelease("dawnwalker")?.id == r.id, "\(pose)")
            }
        }
    }

    @Test("The foreground pill uses the alert's words: Notes added, or New PS5 update for a new release (N-7)")
    func pillWords() {
        #expect(AppModel.pillText(game: "Dawnwalker", release: "Update 1.1", notesArrived: true) == "Notes added: Dawnwalker Update 1.1")
        #expect(AppModel.pillText(game: "Dawnwalker", release: "Update 1.1", notesArrived: false) == "New PS5 update: Dawnwalker Update 1.1")
    }

    @Test("Showing the notes pill leaves a read release read and the badge unchanged; a later release pill clears the notes wording (N-8)")
    func readStaysRead() throws {
        let m = model()
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.markRead(r.id)
        let badge = m.badgeCount
        m.showPill(gameID: "dawnwalker", releaseID: r.id, notesArrived: true)
        #expect(m.pillIsNotesArrived)
        #expect(!m.isUnread(r))
        #expect(m.badgeCount == badge)
        m.showPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(!m.pillIsNotesArrived)
    }

    @Test("bug-136: notes for the update on screen fill in place with one quiet line and no pill; elsewhere the pill (N-7)")
    @MainActor
    func notesOnTheOpenUpdate() throws {
        let m = model()
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.livePose = .closed
        m.openRelease(gameID: "dawnwalker", releaseID: r.id)
        try #require(m.isViewing("dawnwalker", r.id))
        m.notesArrivedLanded(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill == nil, "no pill on the exact update")
        #expect(m.showsNotesJustAdded(r))
        // Leaving the page drops the line, and returning does not bring it back.
        m.nav.detailReleaseID = nil; m.nav.gameID = nil
        m.dropNotesJustAddedIfLeft()
        #expect(!m.showsNotesJustAdded(r))
        m.openRelease(gameID: "dawnwalker", releaseID: r.id)
        #expect(!m.showsNotesJustAdded(r))
        // Elsewhere: the Notes added pill, and no line.
        m.nav.detailReleaseID = nil; m.nav.gameID = nil
        m.notesArrivedLanded(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill?.releaseID == r.id && m.pillIsNotesArrived)
        #expect(m.notesJustAdded == nil)
    }

    @Test("bug-136: the pill shows on Add or Settings, not under them; its tap closes the sheet, opens the update and keeps Add's picks")
    @MainActor
    func pillOverSheets() throws {
        let m = model()
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.livePose = .closed
        #expect(!m.pillOnSheet)
        m.settingsOpen = true
        #expect(m.pillOnSheet)
        m.openPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(!m.settingsOpen)
        #expect(m.isViewing("dawnwalker", r.id))

        m.addSheetOpen = true
        #expect(m.pillOnSheet)
        let draft = AddDraft(status: .owned, query: "elden", picked: [:], pickOrder: [], method: .typeIt, matches: nil, custom: false,
                             customName: "", customPlatform: .ps5, letter: nil)
        m.addDraft = draft
        m.openPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(!m.addSheetOpen)
        m.addSheetOpen = true
        #expect(m.addDraft?.query == "elden", "the picks come back on the next open")
        m.addSheetOpen = false
        m.addSheetOpen = true
        #expect(m.addDraft == nil, "an ordinary close and open starts clean")
    }

    @Test("bug-136 (Iris): over Add the pill waits while the keyboard is up, then shows when it goes down or Add closes")
    @MainActor
    func pillWaitsForAddKeyboard() throws {
        let m = model()
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.addSheetOpen = true
        m.addKeyboardUp = true
        m.showPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill == nil, "held while the keyboard is up")
        m.addKeyboardUp = false
        #expect(m.pill?.releaseID == r.id, "shown once the keyboard goes down")

        m.pill = nil
        m.addKeyboardUp = true
        m.showPill(gameID: "dawnwalker", releaseID: r.id, notesArrived: true)
        #expect(m.pill == nil)
        m.addSheetOpen = false
        #expect(m.pill?.releaseID == r.id, "shown on the page when Add closes with the keyboard up")
        #expect(m.pillIsNotesArrived)

        m.pill = nil
        m.settingsOpen = true
        m.showPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill?.releaseID == r.id, "Settings has no keyboard hold")
        m.settingsOpen = false

        // Tabletop: the Add panel never raises the keyboard. At AX sizes the pill waits until Add closes; at std it shows at once.
        m.pill = nil
        m.livePose = .tabletop
        m.accessibilityTextSize = { true }
        m.addSheetOpen = true
        m.showPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill == nil, "Tabletop AX: held while the Add panel is open")
        m.addSheetOpen = false
        #expect(m.pill?.releaseID == r.id, "Tabletop AX: shown once Add closes")

        m.pill = nil
        m.accessibilityTextSize = { false }
        m.addSheetOpen = true
        m.showPill(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill?.releaseID == r.id, "Tabletop std: shown on the panel at once")
    }

    @Test("The sample push and the doc carry the same kind (api.md)")
    func sampleMatchesTheDoc() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let apns = try String(contentsOf: root.appendingPathComponent("ios/tools/qa/notes-arrived.apns"), encoding: .utf8)
        let doc = try String(contentsOf: root.appendingPathComponent("docs/api.md"), encoding: .utf8)
        #expect(apns.contains("\"kind\": \"notes-arrived\""))
        #expect(doc.contains("\"kind\": \"notes-arrived\""))
    }
}
