import SwiftUI
import Testing
import Foundation
@testable import Playscribe

/// s-07-library-sorts (design/library-sorts/spec.md): four orders, ties by name, the active sort always in words, the date line
/// following the sort, and the choice surviving a relaunch (D-13).
@MainActor
struct LibrarySortsTests {
    private let day: TimeInterval = 86_400

    private func row(_ id: String, _ name: String, added: Double, released: String?, updatedDaysAgo: Double? = nil) -> AppModel.LibraryRow {
        let game = CatalogGame(id: id, name: name, platforms: [.ps5], releaseDate: released, releasePrecision: .day, igdbID: nil, coverage: .none)
        var latest: Release?
        if let u = updatedDaysAgo {
            let at = Date.now.addingTimeInterval(-u * day)
            let p = PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: at, verification: .official, sourceID: "t", checkedAt: at), verification: .official)
            latest = Release(id: id + "@1", gameID: id, displayName: "Update 1", kind: .patch, kindBasis: .studio, announcedAt: at, notes: [], sourceIDs: [], platforms: [p])
        }
        return AppModel.LibraryRow(game: game, status: .owned, addedAt: Date(timeIntervalSince1970: added * day), unread: 0, latest: latest)
    }

    private func ids(_ rows: [AppModel.LibraryRow], _ sort: LibrarySort) -> [String] { AppModel.sortedRows(rows, by: sort).map(\.id) }

    @Test("There are four sorts, and the default is Recently updated on PS5")
    func fourSorts() {
        #expect(LibrarySort.allCases.map(\.label) == ["Recently updated on PS5", "Date added", "Release date", "Name"])
        #expect(LibrarySort.allCases.map(\.value) == ["Recently updated", "Date added", "Release date", "Name"])
        #expect(NavState().sort == .updated)
    }

    @Test("Date added: newest first, ties by name")
    func dateAdded() {
        let rows = [row("b", "Beta", added: 10, released: nil), row("a", "Alpha", added: 10, released: nil), row("c", "Gamma", added: 30, released: nil), row("d", "Delta", added: 20, released: nil)]
        #expect(ids(rows, .added) == ["c", "d", "a", "b"])
    }

    @Test("Release date: newest first, unknown dates last, ties by name")
    func releaseDate() {
        let rows = [row("old", "Old", added: 1, released: "2019-05-01"), row("none", "Zed", added: 2, released: nil), row("new", "New", added: 3, released: "2025-02-10"),
                    row("same2", "Beta", added: 4, released: "2025-02-10"), row("none2", "Able", added: 5, released: nil)]
        #expect(ids(rows, .released) == ["same2", "new", "old", "none2", "none"])
    }

    @Test("Name: A to Z by the localized standard compare (Game 2 before Game 10), equal names by id")
    func name() {
        let rows = [row("g10", "Game 10", added: 1, released: nil), row("g2", "Game 2", added: 2, released: nil), row("z", "alpha", added: 3, released: nil),
                    row("dup2", "Same", added: 4, released: nil), row("dup1", "Same", added: 5, released: nil)]
        #expect(ids(rows, .name) == ["z", "g2", "g10", "dup1", "dup2"])
    }

    @Test("Recently updated: games with an update first (newest first), then games already out, then the rest, ties by name")
    func recentlyUpdated() {
        let rows = [row("none", "Cee", added: 1, released: nil), row("older", "Bee", added: 2, released: "2020-01-01", updatedDaysAgo: 40),
                    row("newer", "Ay", added: 3, released: "2021-01-01", updatedDaysAgo: 2), row("out", "Dee", added: 4, released: "2022-01-01")]
        #expect(ids(rows, .updated) == ["newer", "older", "out", "none"])
    }

    @Test("The date line follows the sort, with the year; the other two sorts keep the update date")
    func dateLine() {
        let added = Date(timeIntervalSince1970: 1_730_592_000)   // 3 Nov 2024 UTC
        let released = ISO8601DateFormatter().date(from: "2027-01-14T00:00:00Z")
        let a = AppModel.sortDateLine(.added, addedAt: added, releaseDate: released)
        let r = AppModel.sortDateLine(.released, addedAt: added, releaseDate: released, now: added.addingTimeInterval(3 * 365 * 86_400))
        #expect(a?.hasPrefix("Added ") == true && a?.contains("2024") == true)
        #expect(r?.hasPrefix("Released ") == true && r?.contains("2027") == true)
        #expect(AppModel.sortDateLine(.released, addedAt: added, releaseDate: nil) == nil)
        #expect(AppModel.sortDateLine(.updated, addedAt: added, releaseDate: released) == nil)
        #expect(AppModel.sortDateLine(.name, addedAt: added, releaseDate: released) == nil)
    }

    @Test("bug-307: a game not out yet is never Released, and a year or a quarter is never shown as a day")
    func releaseDatesSayOnlyWhatIsKnown() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2027-01-01T04:00:00Z"))
        func line(_ d: String, _ p: DatePrecision) -> String? {
            AppModel.sortDateLine(.released, addedAt: now, releaseDate: d.isoDay, precision: p, now: now)?.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        #expect(line("2027-02-01", .day) == "Expected 1 Feb 2027")
        #expect(line("2026-12-25", .day) == "Released 25 Dec 2026")
        #expect(line("2026-12-31", .year) == "Was expected 2026")
        let split = AppModel.leadAndDate("Was expected Q4\u{00A0}2026"), added = AppModel.leadAndDate("Added 3\u{00A0}Nov\u{00A0}2026")
        #expect(split.lead == "Was expected" && split.date == "Q4\u{00A0}2026", "never \"Was\" and the rest (Iris)")
        #expect(added.lead == "Added" && added.date == "3\u{00A0}Nov\u{00A0}2026")
        #expect(line("2027-03-31", .quarter) == "Expected Q1 2027")
        func game(_ d: String, _ p: DatePrecision) -> CatalogGame {
            CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: d, releasePrecision: p, coverage: .none)
        }
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "vague-\(UUID().uuidString).json"))
        func caption(_ g: CatalogGame) -> String { m.tileCaption(AppModel.LibraryRow(game: g, status: .owned, addedAt: now, unread: 0, latest: nil)).plain }
        #expect(caption(game("2020-12-31", .year)) == "Was expected 2020")
        #expect(caption(game("2099-03-31", .quarter)) == "Expected Q1 2099")
        #expect(DeckCard(game: game("2020-12-31", .year), release: nil, unread: false, date: "2020-12-31".isoDay).noReleaseWhen == "Was expected 2020")
        var proved = game("2020-12-31", .year)
        proved.seenOnPS5 = true
        #expect(caption(proved) == "Released 2020", "bug-308: a live PS5 update proves it")
        let row = AppModel.LibraryRow(game: game("2020-12-31", .year), status: .owned, addedAt: now, unread: 0, latest: nil)
        #expect(m.tileAccessibilityLabel(row) == "T, was expected 2020, owned")
    }

    @Test("At accessibility sizes the tile shows the sort date alone, day and month together, and always keeps its year (Iris, Quinn, #793)")
    func sortLineWraps() {
        let w = AppModel.sortLineForWrapping("Added 1\u{00A0}May\u{00A0}2027")
        #expect(w == "1\u{00A0}May 2027")
        #expect(AppModel.sortLineForWrapping("Released 14\u{00A0}Jan\u{00A0}2027") == "14\u{00A0}Jan 2027")
        #expect(AppModel.sortLineForWrapping("12 Oct") == "12 Oct")
    }

    @Test("bug-096, bug-277: Tabletop opens the sort choices as a list in the page at every size, Book at accessibility sizes; elsewhere the menu stays")
    func whereTheListOpensInThePage() {
        for size in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5] {
            #expect(LibraryListControls.opensInline(pose: .tabletop, size: size), "\(size)")
            #expect(LibraryListControls.opensInline(pose: .book, size: size) == size.isAccessibilitySize, "book \(size)")
            for pose in [Pose.closed, .flat] {
                #expect(!LibraryListControls.opensInline(pose: pose, size: size), "\(pose) \(size)")
            }
        }
    }

    @Test("The sort survives a relaunch: it is part of the saved state, and a state saved before the new cases still loads")
    func persistence() throws {
        var nav = NavState()
        nav.sort = .added
        let data = try JSONEncoder().encode(nav)
        #expect(try JSONDecoder().decode(NavState.self, from: data).sort == .added)
        // An older save held only "updated" or "name".
        for old in ["updated", "name"] { #expect(LibrarySort(rawValue: old) != nil) }
    }

    @Test("The sort button and the Upcoming label say the order in words; the View menu no longer carries Sort or Show")
    func wordsAndMenu() throws {
        #expect(UpcomingSortLabel.words == "Sorted by: Release date, soonest first")
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe/UI/LibraryView.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let menu = try #require(src.range(of: "struct LibraryViewMenu"))
        let controls = try #require(src.range(of: "struct LibraryListControls"))
        let menuSrc = String(src[menu.lowerBound..<controls.lowerBound])
        #expect(!menuSrc.contains("\"Sort by\"") && !menuSrc.contains("\"Show\""))
        let controlsSrc = String(src[controls.lowerBound...].prefix(6000))
        #expect(controlsSrc.contains("Sorted by: ") && controlsSrc.contains("chevron.up.chevron.down") && controlsSrc.contains("minHeight: 44"))
        #expect(!controlsSrc.contains("navigationTitle"), "no menu title")
    }
}
