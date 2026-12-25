import Foundation
import SwiftUI
import Testing
@testable import Playscribe

/// s-tour-b-01-pick-games (Iris, spec-01-04.md): the tour's first screen, its layout numbers and what its two buttons do.
@MainActor
struct TourPickGamesTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "tourpick-\(UUID().uuidString).json"))
    }

    @Test func theButtonCountsWhatIsPickedAndHidesWithNone() {
        #expect(AppModel.tourPickButton(count: 0) == nil)
        #expect(AppModel.tourPickButton(count: 1) == "Add 1 game")
        #expect(AppModel.tourPickButton(count: 3) == "Add 3 games")
    }

    @Test func tilesPerRowFollowThePoseAndDropToTwoAtTheLargestText() {
        typealias L = TourPickLayout
        #expect(L.columns(pose: .closed, landscape: false, size: .large) == 3)
        #expect(L.columns(pose: .closed, landscape: true, size: .large) == 4)
        #expect(L.columns(pose: .book, landscape: true, size: .large) == 3)
        #expect(L.columns(pose: .flat, landscape: true, size: .large) == 4)
        #expect(L.columns(pose: .flat, landscape: false, size: .large) == 4)
        #expect(L.columns(pose: .tabletop, landscape: false, size: .large) == 4)
        #expect(L.columns(pose: .closed, landscape: false, size: .accessibility5) == 2)
        #expect(L.columns(pose: .book, landscape: true, size: .accessibility5) == 2)
        #expect(L.columns(pose: .flat, landscape: false, size: .accessibility5) == 2)
        #expect(L.columns(pose: .closed, landscape: false, size: .accessibility3) == 3, "only the largest size drops a column")
    }

    @Test func tileNamesShowUpToAX2AndTheArtCarriesThemFromAX3() {
        #expect(TourPickLayout.showsNames(.accessibility2))
        #expect(!TourPickLayout.showsNames(.accessibility3))
        #expect(!TourPickLayout.showsNames(.accessibility5))
        #expect(TourPickLayout.showsNames(.large, tileWidth: 105), "Closed portrait tiles keep their names")
        #expect(!TourPickLayout.showsNames(.large, tileWidth: 58), "a 58 pt Closed landscape tile lets the art carry the name")
    }

    @Test func tilesNeverGetNarrowerThanATapTarget() {
        #expect(TourPickLayout.tileWidth(columns: 3, width: 358) == 112)
        #expect(TourPickLayout.tileWidth(columns: 4, width: 20) == 44)
    }

    @Test func startingTheTourOpensThePickerAndSkipForNowLeadsToStepOne() {
        let m = model()
        m.resetToFirstRun()
        m.startTour()
        #expect(m.tourPicking && m.tourStep == nil && m.tourActive)
        let before = m.data.collection.count
        m.finishTourPicking(adding: [])
        #expect(!m.tourPicking && m.tourStep == .openGame)
        #expect(m.data.collection.count == before, "skipping adds nothing")
    }

    @Test func addNGamesAddsExactlyThePickedGamesAndOpensTheFirstUpdate() throws {
        let m = model()
        m.resetToFirstRun()
        m.startTour()
        let picks = Array(try #require(m.fixtures.games.prefix(2)))
        m.finishTourPicking(adding: picks)
        #expect(Set(m.data.collection.map(\.gameID)) == Set(picks.map(\.id)))
        // s-tour-b-02: the picks are added and the tour goes on by opening the first picked game's newest update (the fall-back to
        // step one when no pick has notes is firstTourRelease, covered in TourGamesTests), never straight to step one.
        #expect(!m.tourPicking && m.tourOpening && m.tourActive && m.tourStep == nil)
    }

    @Test func skipTourEndsThePickerToo() {
        let m = model()
        m.resetToFirstRun()
        m.startTour()
        m.endTour()
        #expect(!m.tourPicking && m.tourStep == nil && !m.tourActive)
        #expect(m.data.tourDone == true)
    }

    @Test func routesAndReplayKeepTheOldStepsWhereTheyAreAsked() {
        let m = model()
        m.startTour(picking: false)
        #expect(!m.tourPicking && m.tourStep == .openGame)
    }
}
