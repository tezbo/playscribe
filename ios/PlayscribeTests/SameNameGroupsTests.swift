import Testing
import Foundation
@testable import Playscribe

/// R-5a (Terry, build 33, Stardew Valley): "Quality of life changes" under Fixed opened and closed the group of the same name under New, because
/// a group's open state and its spoiler reveals were keyed by its title alone. Each group is its own key.
struct SameNameGroupsTests {
    private func item(_ text: String, _ category: String) -> NoteItem {
        var i = NoteItem(text: text, spoiler: nil)
        i.category = category
        return i
    }

    /// One feed section whose lines are typed both new and fixed lands under New and under Fixed with the same title.
    private func titles() -> [[String]] {
        let sec = NoteSection(title: "Quality of life changes", items: [item("Added a button to sort the chest", "new"), item("Fixed the cursor in the shop menu", "fixed")])
        let other = NoteSection(title: "Changes for modded players", items: [item("Added a mod setting for the shop", "new"), item("Fixed a mod that failed to load", "fixed")])
        return ChangeKind.grouped([sec, other], ps5Only: true).map { $0.sections.map(\.title) }
    }

    @Test func sameNamedGroupsUnderNewAndFixedGetDifferentKeys() {
        let t = titles()
        #expect(t.count == 2 && t[0] == t[1], "the groups to test: the same two titles under New and under Fixed")
        let keys = NoteSectionView.keys(releaseID: "r1", titles: t)
        #expect(Set(keys.flatMap { $0 }).count == 4, "four groups, four keys")
    }

    @Test func aGroupWithAnUnrepeatedTitleKeepsItsOldKey() {
        // A spoiler already revealed in a player's book stays revealed.
        #expect(NoteSectionView.keys(releaseID: "r1", titles: [["Balance"], ["Fixes"]]) == [["cat:r1:Balance"], ["cat:r1:Fixes"]])
    }

    @Test func twoSectionsWithOneTitleInOneKindAreAlsoApart() {
        let keys = NoteSectionView.keys(releaseID: "r1", titles: [["General", "General"]])
        #expect(keys == [["cat:r1:General", "cat:r1:General#2"]])
    }

    @Test @MainActor func openingOneLeavesTheOtherShut() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "samename-\(UUID().uuidString).json"))
        let keys = NoteSectionView.keys(releaseID: "r1", titles: titles())
        m.setExpanded(keys[1][0], true)
        #expect(m.isExpanded(keys[1][0]))
        #expect(!m.isExpanded(keys[0][0]), "New's group stays shut while Fixed's opens")
    }

    @Test @MainActor func aSpoilerRevealedInOneStaysHiddenInTheOther() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "samename-\(UUID().uuidString).json"))
        let keys = NoteSectionView.keys(releaseID: "r1", titles: titles())
        m.reveal("\(keys[1][0]):0")   // a line's key is its group's key and its place, as NoteSectionView builds it
        #expect(m.isRevealed("\(keys[1][0]):0", gameID: "g"))
        #expect(!m.isRevealed("\(keys[0][0]):0", gameID: "g"))
    }
}
