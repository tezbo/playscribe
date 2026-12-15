import Foundation
import Testing
@testable import Playscribe

/// s-09-comeback-alert-reason: a game on a break or finished gets alert words that count the updates since, and answer the reason the
/// player gave when the update's own notes do (spec part 3: A, with C when the reason matches, until the product owner picks).
@MainActor
struct ComebackAlertTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z")! }

    private static func item(_ text: String, _ category: String, pcOnly: Bool = false) -> NoteItem {
        var i = NoteItem(text: text, spoiler: nil)
        i.category = category
        i.pcOnly = pcOnly
        return i
    }

    private static func rel(_ id: String, _ day: String, _ notes: [NoteSection], ver: Verification = .official) -> Release {
        Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: at(day), notes: notes,
                sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, verification: ver)])
    }

    private static let fixes = rel("Patch 3", "2026-12-10", [NoteSection(title: "Fixes", items: [
        item("Fixed a crash when opening the map on a new save file", "fixed"),
        item("Fixed the lighting in the harbour at night time", "fixed"),
        item("Fixed the shadows on the docks at sunset on PC", "fixed", pcOnly: true),
    ])])
    private static let content = rel("Patch 2", "2026-12-05", [NoteSection(title: "New", items: [
        item("A whole new region to explore in the frozen north", "new"),
    ])])
    private static let silent = rel("Hotfix 4", "2026-12-12", [])

    private func body(_ update: Release, _ all: [Release], reason: BreakReason?, finished: Bool = false, game: String = "Hades II") -> String {
        NotificationService.comebackBody(game: game, update: update,
                                         summary: ComebackSummary(releases: all, since: Self.at("2026-12-01"), finished: finished),
                                         reason: reason)
    }

    @Test func aBugBreakHearsTheFixCountWhenTheUpdateListsFixes() {
        #expect(body(Self.fixes, [Self.fixes, Self.content], reason: .bug) == "Hades II Patch 3 lists 2 fixes.", "a PC-only line is not counted")
        #expect(body(Self.content, [Self.content], reason: .bug) == "Hades II Patch 2 is out, the first update since your break.",
                "no fixes listed: the plain words, never a claim about the bug")
    }

    @Test func aWaitForContentHearsTheNewCount() {
        #expect(body(Self.content, [Self.fixes, Self.content], reason: .waitingForContent) == "Hades II Patch 2 lists 1 new change.")
        #expect(body(Self.fixes, [Self.fixes, Self.content], reason: .waitingForContent) == "Hades II Patch 3 is out. 2 updates since your break.")
    }

    @Test func otherwiseTheUpdateAndTheCountSinceTheBreak() {
        #expect(body(Self.fixes, [Self.fixes, Self.content], reason: .drifted) == "Hades II Patch 3 is out. 2 updates since your break.")
        #expect(body(Self.fixes, [Self.fixes, Self.content], reason: nil) == "Hades II Patch 3 is out. 2 updates since your break.")
        #expect(body(Self.content, [Self.fixes, Self.content], reason: nil, finished: true) == "Hades II Patch 2 is out. 2 updates since you finished.",
                "a finished game: no reason, its own words")
    }

    @Test func oneUpdateIsTheFirstSince() {
        #expect(body(Self.fixes, [Self.fixes], reason: nil) == "Hades II Patch 3 is out, the first update since your break.")
        #expect(body(Self.content, [Self.content], reason: nil, finished: true) == "Hades II Patch 2 is out, the first update since you finished.")
        #expect(body(Self.silent, [Self.silent], reason: nil) == "No patch notes found yet for Hades II Hotfix 4, the first update since your break.")
    }

    @Test func missingNotesStillLead() {
        #expect(body(Self.silent, [Self.silent, Self.fixes], reason: .bug)
                == "No patch notes found yet for Hades II Hotfix 4. 2 updates since your break.")
    }

    @Test func tooLongFallsBackToTheStandardWords() {
        let name = String(repeating: "Very Long Game Name ", count: 5).trimmingCharacters(in: .whitespaces)
        let b = body(Self.fixes, [Self.fixes, Self.content], reason: nil, game: name)
        #expect(b == "\(name) has a new PS5 update.")
    }

    @Test func theModelUsesTheComebackWordsOnlyForABreakOrFinish() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-alert-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first { e in
            m.releases(e.gameID).contains { $0.platforms.contains { $0.platform == .ps5 && $0.status == .live } && $0.ps4 != true }
        }?.gameID)
        m.setStatus(id, .owned)
        let newest = try #require(ComebackSummary(releases: m.releases(id), since: .distantPast).updates.first)
        #expect(m.comebackAlertBody(for: newest, gameID: id, name: "Game") == nil, "no play status: the standard alert")
        m.setPlayStatus(id, .playing)
        #expect(m.comebackAlertBody(for: newest, gameID: id, name: "Game") == nil)
        m.setPlayStatus(id, .onBreak(reason: .drifted, since: Date(timeIntervalSince1970: 0)))
        let b = try #require(m.comebackAlertBody(for: newest, gameID: id, name: "Game"))
        #expect(b.contains("since your break."), "drifted: plain words with the count")
        m.setPlayStatus(id, .onBreak(reason: .drifted, since: Date(timeIntervalSince1970: 4_000_000_000)))
        #expect(m.comebackAlertBody(for: newest, gameID: id, name: "Game") == nil, "an update from before the break is not a comeback")
    }
}
