import Foundation
import Testing
@testable import Playscribe

/// bug-257 (Quinn, tabclose run 52277321587): a fold into Tabletop with Add open took the system sheet down and left the Library's
/// split side by side, controls above the fold, even after Close. A sheet dismissed in Tabletop bumps the epoch that the Tabletop
/// splits use as their identity; a sheet closed in any other pose does not, so Book and Closed keep their scroll and state.
@MainActor
struct TabletopSheetRebuildTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "tt-rebuild-\(UUID().uuidString).json"))
    }

    @Test func aSheetTakenDownByAFoldIntoTabletopRebuildsTheSplits() {
        let m = model()
        m.livePose = .tabletop
        let before = m.arrangementEpoch
        m.sheetDismissed()
        #expect(m.arrangementEpoch == before + 1)
    }

    @Test func aSheetClosedInAnotherPoseLeavesThemAlone() {
        let m = model()
        for pose in [Pose.closed, .book, .flat] {
            m.livePose = pose
            let before = m.arrangementEpoch
            m.sheetDismissed()
            #expect(m.arrangementEpoch == before)
        }
    }
}
