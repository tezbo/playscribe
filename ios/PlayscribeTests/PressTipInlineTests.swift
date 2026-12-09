import Foundation
import Testing
@testable import Playscribe

/// bug-120 (Jun, beta 2, Book): the "Press and hold a game…" tip floated over the PS Plus card as a toast. It is now one line under
/// the Library tiles (Iris, option A): no toast, gone on the first press and hold, and the bug-094 gating unchanged.
struct PressTipInlineTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "presstip-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test("The tip shows inline, never as a floating toast (bug-120)")
    func inlineNotToast() {
        let m = model()
        m.showPressTipIfNeeded(force: true)
        #expect(m.toast == nil, "a toast floats over whatever card sits there, the PS Plus card in Book")
        #expect(m.pressTipVisible)
        #expect(m.data.pressTipShows == 1, "still counts toward the two lifetime shows (B-10)")
    }

    @Test("The first press and hold ends the tip at once (bug-120)")
    func pressAndHoldEndsIt() {
        let m = model()
        m.showPressTipIfNeeded(force: true)
        m.pressTipUsed()
        #expect(!m.pressTipVisible)
        m.pressTipUsed()
        #expect(!m.pressTipVisible, "a second press changes nothing")
    }

    @Test("Offered once per launch: a second Library appearance does not count a second show (bug-094 kept)")
    func oncePerLaunch() {
        let m = model()
        m.showPressTipIfNeeded(force: true)
        m.pressTipUsed()
        m.showPressTipIfNeeded()
        #expect(!m.pressTipVisible)
        #expect(m.data.pressTipShows == 1)
    }

    @Test("The menu opening and a pose change both end the tip (bug-120, bug-094)")
    func hooksInSource() throws {
        let base = #filePath.replacingOccurrences(of: "PlayscribeTests/PressTipInlineTests.swift", with: "Playscribe/UI/")
        let actions = try String(contentsOfFile: base + "Actions.swift", encoding: .utf8)
        #expect(actions.contains("ActionMenuContent(sections: sections).onAppear { model.pressTipUsed() }"))
        let library = try String(contentsOfFile: base + "LibraryView.swift", encoding: .utf8)
        #expect(library.contains(".onChange(of: duo.pose) { old, new in model.pressTipUsed("))
        #expect(library.contains("if model.pressTipVisible && !all.isEmpty { PressTipLine()"))
    }
}
