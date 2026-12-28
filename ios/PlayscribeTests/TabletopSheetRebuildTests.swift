import Foundation
import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose run 52277321587): a fold into Tabletop with Add open as a system sheet left the Library's split side by
/// side, controls above the fold, even after Close. A fold into Tabletop that meets a sheet (up, or gone in the last 2 s) rebuilds
/// the Tabletop splits once the pose has settled and again when the lower-half panel closes. Folds with no sheet, and panels opened
/// in Tabletop itself, rebuild nothing, so a game page keeps its reading position.
@MainActor
struct TabletopSheetRebuildTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "tt-rebuild-\(UUID().uuidString).json"))
    }

    @Test func aFoldIntoTabletopWithASheetUpRebuildsOnSettleAndOnClose() {
        let m = model()
        m.livePose = .closed
        m.systemSheetAppeared("add")
        let before = m.arrangementEpoch
        m.livePose = .tabletop
        m.arrangementPoseChanged(to: .tabletop)
        m.systemSheetGone("add")
        #expect(m.arrangementStale)
        m.arrangementSettled()
        #expect(m.arrangementEpoch == before + 1)
        m.lowerPanelClosed()
        #expect(m.arrangementEpoch == before + 2)
        #expect(!m.arrangementStale)
        // A later panel opened and closed in Tabletop leaves the splits alone.
        m.lowerPanelClosed()
        #expect(m.arrangementEpoch == before + 2)
    }

    @Test func aSheetGoneJustBeforeThePoseChangeCountsToo() {
        let m = model()
        let t = Date()
        m.livePose = .closed
        m.systemSheetAppeared("add")
        m.systemSheetGone("add", now: t)
        m.livePose = .tabletop
        m.arrangementPoseChanged(to: .tabletop, now: t.addingTimeInterval(1))
        #expect(m.arrangementStale)
    }

    @Test func aFoldWithNoSheetOrALongGoneOneRebuildsNothing() {
        let m = model()
        let t = Date()
        m.systemSheetAppeared("settings")
        m.systemSheetGone("settings", now: t)
        let before = m.arrangementEpoch
        m.livePose = .tabletop
        m.arrangementPoseChanged(to: .tabletop, now: t.addingTimeInterval(5))
        #expect(!m.arrangementStale)
        m.arrangementSettled()
        m.lowerPanelClosed()
        #expect(m.arrangementEpoch == before)
    }

    @Test func passingThroughTabletopRebuildsNothing() {
        let m = model()
        m.systemSheetAppeared("add")
        let before = m.arrangementEpoch
        m.livePose = .tabletop
        m.arrangementPoseChanged(to: .tabletop)
        m.livePose = .flat
        m.arrangementPoseChanged(to: .flat)
        m.arrangementSettled()
        #expect(m.arrangementEpoch == before)
        #expect(!m.arrangementStale)
    }

    @Test func otherPosesNeverRebuild() {
        let m = model()
        m.systemSheetAppeared("add")
        let before = m.arrangementEpoch
        for pose in [Pose.closed, .book, .flat] {
            m.livePose = pose
            m.arrangementPoseChanged(to: pose)
            m.arrangementSettled()
            m.lowerPanelClosed()
        }
        #expect(m.arrangementEpoch == before)
    }
}
