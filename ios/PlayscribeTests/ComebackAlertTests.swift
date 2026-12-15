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

    // MARK: Pushed alerts (s-09-comeback-push-reword): the extension's decision, from the App Group snapshot and the push's userInfo.

    private static let snap = ComebackAlertSnapshot(games: [
        "hades2": .init(since: "2026-12-01", finished: false, reason: "bug", updates: ["hades2@p2"], addsSomething: true),
        "drift": .init(since: "2026-12-01", finished: false, reason: nil, updates: [], addsSomething: false),
        "done": .init(since: "2026-12-01", finished: true, reason: nil, updates: ["done@1"], addsSomething: false),
    ])

    private static func push(_ game: String, _ id: String, day: String = "2026-12-10", fixed: Int = 0, new: Int = 0,
                             pending: Bool = false, kind: String = "patch", label: String = "Hades II Patch 3") -> [AnyHashable: Any] {
        var u: [AnyHashable: Any] = ["gameId": game, "releaseId": id, "kind": kind, "label": label, "day": day,
                                     "digest": ["new": new, "fixed": fixed, "balance": 0, "ps5": 0]]
        if pending { u["notesPending"] = true }
        return u
    }

    @Test func aPushForABugBreakWithFixesSaysTheCount() {
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p3", fixed: 14)) == "Hades II Patch 3 lists 14 fixes.")
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p3", new: 2)) == "Hades II Patch 3 is out. 2 updates since your break.",
                "no fixes listed: the plain words, counting the update the app already knew and this one")
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p2", fixed: 0)) == "Hades II Patch 3 is out, the first update since your break.",
                "an update the app already knew is not counted twice")
    }

    @Test func aPushWithNoNotesYetStillLeadsWithThat() {
        #expect(Self.snap.body(userInfo: Self.push("drift", "drift@9", pending: true, label: "Drift 9"))
                == "No patch notes found yet for Drift 9, the first update since your break.")
    }

    @Test func aPushKeepsItsWordsWhenItIsNotAComeback() {
        #expect(Self.snap.body(userInfo: Self.push("other", "other@1")) == nil, "a game not on a break")
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p0", day: "2026-11-30")) == nil, "an update from before the break day")
        #expect(Self.snap.body(userInfo: Self.push("done", "done@2", fixed: 3)) == nil, "a finished game with nothing new")
        #expect(Self.snap.body(userInfo: Self.push("done", "done@2", new: 1, label: "Done 2")) == "Done 2 is out. 2 updates since you finished.")
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p3", fixed: 4, kind: "notes-arrived")) == nil, "Notes added keeps its words")
        var noLabel = Self.push("hades2", "hades2@p3", fixed: 4); noLabel["label"] = nil
        #expect(Self.snap.body(userInfo: noLabel) == nil, "an older relay without the label: the pushed words")
        #expect(ComebackAlertSnapshot.empty.body(userInfo: Self.push("hades2", "hades2@p3", fixed: 4)) == nil, "no snapshot yet")
        let long = String(repeating: "Long Name ", count: 12)
        #expect(Self.snap.body(userInfo: Self.push("hades2", "hades2@p3", fixed: 4, label: long)) == nil, "over 110 characters")
    }

    @Test func theAppsSnapshotHasOnlyBreaksAndFinishesAndRoundTrips() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-snap-\(UUID().uuidString).json"))
        m.resetDemo()
        let ids = m.data.collection.map(\.gameID)
        let a = try #require(ids.first), b = try #require(ids.dropFirst().first)
        m.setStatus(a, .owned); m.setStatus(b, .owned)
        m.setPlayStatus(a, .onBreak(reason: .bug, since: Date(timeIntervalSince1970: 0)))
        m.setPlayStatus(b, .playing)
        let snap = m.comebackAlertSnapshot
        #expect(Array(snap.games.keys) == [a], "playing and unset games are not in it")
        #expect(snap.games[a]?.since == "1970-01-01" && snap.games[a]?.reason == "bug")
        #expect(snap.games[a]?.updates == ComebackSummary(releases: m.releases(a), since: Date(timeIntervalSince1970: 0)).updates.map(\.id))
        let data = try JSONEncoder().encode(snap)
        #expect(try JSONDecoder().decode(ComebackAlertSnapshot.self, from: data) == snap)
    }
}
