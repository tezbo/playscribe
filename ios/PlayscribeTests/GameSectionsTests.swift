import Foundation
import Testing
@testable import Playscribe

/// R-7 (0.5.6 redesign, Card C): five sections in a fixed order, World and Companion merged, empty sections hidden.
@MainActor
struct GameSectionsTests {
    typealias C = GameSections.Content

    @Test func fullGameShowsAllFiveInOrder() {
        let c = C(worldEntries: 3, tipEntries: 2, newsCount: 4, galleryItems: 2)
        // task-turn-my-book-off: My book is the last section only while the one switch is on.
        #expect(GameSections.visible(c) == [.updates, .news, .companion, .gallery] + (GameSections.myBookEnabled ? [.mybook] : []))
        #expect(!GameSections.visible(c).contains(.world))
    }

    @Test func emptySectionsHideButWhatsNewAndMyBookStay() {
        let c = C(worldEntries: 0, tipEntries: 0, newsCount: 0, galleryItems: 0)
        #expect(GameSections.visible(c) == [.updates, .news] + (GameSections.myBookEnabled ? [.mybook] : []))
    }

    /// bug-195 (product owner, beta 6): GTA VI showed no News tab; a game with no headlines keeps the tab and says so ("No stories about <Game> found yet.").
    @Test func newsAlwaysShows() {
        #expect(GameSections.visible(C(newsCount: nil)).contains(.news))
        #expect(GameSections.visible(C(newsCount: 0)).contains(.news))
        #expect(GameSections.visible(C(newsCount: 1)).contains(.news))
    }

    @Test func newsOnScreenNeverVanishesUnderTheReader() {
        #expect(GameSections.visible(C(newsCount: 0), current: .news).contains(.news))
        #expect(GameSections.visible(C(newsCount: 0), current: .updates).contains(.news))
    }

    @Test func eitherKindOfEntryShowsCompanion() {
        #expect(GameSections.visible(C(worldEntries: 1)).contains(.companion))
        #expect(GameSections.visible(C(tipEntries: 1)).contains(.companion))
        // companion-scaffold: a game with only a Trophies or Maps row still shows Companion.
        #expect(GameSections.visible(C(companionLinks: 1)).contains(.companion))
    }

    @Test func storedSectionResolves() {
        let all = GameSections.visible(C(worldEntries: 1, tipEntries: 1, newsCount: 1, galleryItems: 1))
        #expect(GameSections.resolve(.world, in: all) == .companion)
        #expect(GameSections.resolve(.gallery, in: all) == .gallery)
        let bare = GameSections.visible(C(newsCount: 0))
        #expect(GameSections.resolve(.gallery, in: bare) == .updates)
        #expect(GameSections.resolve(.world, in: bare) == .updates)
    }

    @Test func filterOnlyWithBothKinds() {
        #expect(GameSections.companionFilters(C(worldEntries: 2, tipEntries: 1)) == [.world, .companion])
        #expect(GameSections.companionFilters(C(worldEntries: 2)).isEmpty)
        #expect(GameSections.companionFilters(C(tipEntries: 2)).isEmpty)
        #expect(GameSections.companionKind(nil, C(worldEntries: 2, tipEntries: 1)) == .world)
        #expect(GameSections.companionKind(.companion, C(worldEntries: 2, tipEntries: 1)) == .companion)
        #expect(GameSections.companionKind(.companion, C(worldEntries: 2)) == nil)
        #expect(GameSections.filterTitle(.world) == "World")
        #expect(GameSections.filterTitle(.companion) == "Tips")
    }

    // The model, on the bundled fixtures: Dawnwalker has World and Tips entries; KCD2 has none.

    private func model() -> AppModel { AppModel(storeURL: URL.temporaryDirectory.appending(path: "sections-\(UUID().uuidString).json")) }

    @Test func dawnwalkerHasCompanionWithTheFilter() {
        let m = model()
        #expect(m.chapters("dawnwalker").contains(.companion))
        #expect(m.companionKind("dawnwalker") == .world)
        m.setCompanionKind("dawnwalker", .companion)
        #expect(m.companionKind("dawnwalker") == .companion)
    }

    /// Decided from the content counts, not from a game and the live feed: once the feed carries base facts for every game (At a glance,
    /// companion-igdb-base-b), any real game may legitimately show Companion, so this asserts the rule itself.
    @Test func aGameWithNothingForCompanionHasNoCompanion() {
        let none = GameSections.Content(worldEntries: 0, tipEntries: 0, companionLinks: 0, newsCount: nil, galleryItems: 0)
        #expect(!GameSections.visible(none, current: nil).contains(.companion))
        #expect(GameSections.resolve(.companion, in: GameSections.visible(none, current: nil)) == .updates)
        let facts = GameSections.Content(worldEntries: 0, tipEntries: 0, companionLinks: 1, newsCount: nil, galleryItems: 0)
        #expect(GameSections.visible(facts, current: nil).contains(.companion))
    }

    @Test func openingAnEntryLandsOnCompanionAtItsKind() throws {
        let m = model()
        let tip = try #require(m.fixtures.book.first { $0.gameID == "dawnwalker" && $0.chapter == .companion })
        m.openGame("kcd2")
        m.openEntry(tip)
        #expect(m.nav.gameID == "dawnwalker")
        #expect(m.section("dawnwalker") == .companion)
        #expect(m.companionKind("dawnwalker") == .companion)
        #expect(m.nav.anchors[AppModel.bookKey("dawnwalker", .companion)] == "entry-\(tip.id)")
    }

    /// G-4 (#521): Tabletop's stage draws no bookmark glyph; the rail's Bookmarks menu lists what the stage shows and toggles it.
    @Test func railBookmarksListTheShownEntriesAndToggle() throws {
        let m = model()
        let shown = m.companionEntries("dawnwalker")
        #expect(!shown.isEmpty)
        #expect(shown.allSatisfy { $0.chapter == .world })   // World filter by default
        let action = try #require(m.companionBookmarkAction("dawnwalker"))
        #expect(action.title == "Bookmarks")
        guard case .menu(let sections) = action.kind else { Issue.record("Bookmarks is a menu"); return }
        let items = sections.flatMap(\.items)
        #expect(items.map(\.id) == shown.map(\.id))
        #expect(items.allSatisfy { !$0.checked })
        items[0].action()
        #expect(m.isBookmarked(kind: .entry, id: shown[0].id))
        let again = try #require(m.companionBookmarkAction("dawnwalker"))
        guard case .menu(let s2) = again.kind else { return }
        #expect(s2.flatMap(\.items).first?.checked == true)
        #expect(m.companionBookmarkAction("kcd2") == nil)
    }

    /// task-turn-my-book-off: with the switch off a saved route to My book reads as What's new, and no section or Bookmarks menu offers it.
    @Test func myBookOffReadsAsWhatsNewAndOffersNoBookmarks() {
        let c = C(worldEntries: 3, tipEntries: 2, newsCount: 4, galleryItems: 2)
        if !GameSections.myBookEnabled {
            #expect(!GameSections.visible(c).contains(.mybook))
            #expect(GameSections.resolve(.mybook, in: GameSections.visible(c)) == .updates)
            let m = model()
            m.openGame("dawnwalker", chapter: .companion)
            let more = m.moreMenu("dawnwalker", sideBySide: false, bookmarks: true)
            #expect(!more.contains { $0.title == "Bookmark an entry" })
        }
    }

    @Test func worldChapterOpensCompanion() {
        let m = model()
        m.openGame("dawnwalker", chapter: .world)
        #expect(m.nav.chapter == .companion)
    }
}
