import SwiftUI
import Testing
@testable import Playscribe

/// Iris (#619): the Tabletop reader's plate never clips at the stage's top, and never drops a line of content.
struct ReaderPlateFitTests {
    /// 41e69f7b, tabletop-*-reader-ax5: the room above the fold was about 170 pt and the drawn plate about 230 pt, with its
    /// "Out on PS5 01.006.000" row cut at the top. A plate taller than the room steps down until it fits.
    @Test func tallPlateStepsDownUntilItFits() {
        let room: CGFloat = 170
        // Heights as each level draws them on that stage (title already on one line, so level 1 is no shorter).
        let drawn: [CGFloat] = [230, 230, 196, 150, 120]
        var level = 0
        for _ in 0..<10 {
            let next = ReaderPlateFit.next(level: level, plateHeight: drawn[level], room: room)
            if next == level { break }
            level = next
        }
        #expect(level == 3)
        #expect(drawn[level] <= room)
    }

    @Test func plateThatFitsStaysFull() {
        #expect(ReaderPlateFit.next(level: 0, plateHeight: 160, room: 170) == 0)
        #expect(ReaderPlateFit.next(level: 0, plateHeight: 170.4, room: 170) == 0)
    }

    @Test func neverPastTheLastLevelAndNoRoomMeansNoStep() {
        let last = ReaderPlateFit.levels.count - 1
        #expect(ReaderPlateFit.next(level: last, plateHeight: 900, room: 170) == last)
        #expect(ReaderPlateFit.next(level: 0, plateHeight: 900, room: 0) == 0)
    }

    /// Same content in every pose: every level keeps the title and the overview's headline, each on at least one line, the title
    /// is cut before the headline, and the type cap only ever tightens.
    @Test func levelsKeepEveryLineAndCutTheTitleFirst() {
        let levels = ReaderPlateFit.levels
        // Level 0 is the plate as it was before the fit (the pose's own caps), so a plate that fits never changes.
        #expect(levels.first == .init(titleLines: nil, subtitleLines: nil, typeCap: .accessibility5))
        for l in levels { #expect((l.titleLines ?? 1) >= 1); #expect((l.subtitleLines ?? 1) >= 1) }
        let firstTitleCut = levels.firstIndex { $0.titleLines == 1 }!
        let firstHeadlineCut = levels.firstIndex { $0.subtitleLines == 1 }!
        #expect(firstTitleCut < firstHeadlineCut)
        for (a, b) in zip(levels, levels.dropFirst()) { #expect(b.typeCap <= a.typeCap) }
    }

    /// bug-156 item 14: at accessibility sizes the plate first tries one body line; the first step down only drops that line, so the
    /// title and headline keep their lines until the body is gone.
    @Test func firstStepDownDropsTheBodyLineBeforeCuttingAnythingElse() {
        let levels = ReaderPlateFit.levels
        #expect(!levels[0].dropsBody)
        #expect(levels[1].dropsBody && levels[1].titleLines == levels[0].titleLines && levels[1].subtitleLines == levels[0].subtitleLines && levels[1].typeCap == levels[0].typeCap)
        for l in levels.dropFirst() { #expect(l.dropsBody) }
        #expect(ReaderPlateFit.next(level: 0, plateHeight: 240, room: 170) == 1)
    }

    /// bug-161 (Iris): after the body line the update name goes to one line, and only then is the title cut.
    @Test func updateNameStepsToOneLineBeforeTheTitleIsCut() {
        let levels = ReaderPlateFit.levels
        let nameStep = levels.firstIndex { $0.nameLines == 1 }!
        let titleCut = levels.firstIndex { $0.titleLines == 1 }!
        #expect(levels.firstIndex { $0.dropsBody }! < nameStep)
        #expect(nameStep < titleCut)
        for l in levels[nameStep...] { #expect(l.nameLines == 1) }
    }

    @Test func nameCarriesVersionIsAWholeWordMatch() {
        #expect(AppModel.nameCarriesVersion("Update 9.9", version: "9.9"))
        #expect(AppModel.nameCarriesVersion("Patch 1.0302256.", version: "1.0302256"))
        #expect(!AppModel.nameCarriesVersion("Update 9.99", version: "9.9"))
        #expect(!AppModel.nameCarriesVersion("Respec with Draught of Mind", version: "9.9"))
        #expect(!AppModel.nameCarriesVersion("Update 9.9", version: nil))
    }

    /// The headline is the last text the plate cuts: three lines at accessibility sizes, then two, then one, each only after the
    /// body line, the update name and the title have stepped down (bug-tabletop-update-page-headline-cut).
    @Test func headlineStepsThreeToTwoToOneAfterEverythingElse() {
        let levels = ReaderPlateFit.levels
        #expect(ReaderBody.axHeadlineLines == 3)
        let two = levels.firstIndex { $0.subtitleLines == 2 }!
        let one = levels.firstIndex { $0.subtitleLines == 1 }!
        let titleCut = levels.firstIndex { $0.titleLines == 1 }!
        let nameCut = levels.firstIndex { $0.nameLines == 1 }!
        #expect(nameCut < titleCut && titleCut <= two && two < one)
        #expect(levels.dropFirst(one).allSatisfy { $0.subtitleLines == 1 })
    }

    /// bug-tabletop-update-page-headline-cut: the headline keeps its second line while the type cap tightens, and is cut to one line
    /// only at the smallest cap (diagnostic: Dawnwalker AX5 ended on the last level with 37 pt to spare).
    @Test func typeCapTightensBeforeTheHeadlineLosesItsSecondLine() {
        let levels = ReaderPlateFit.levels
        let one = levels.firstIndex { $0.subtitleLines == 1 }!
        let smallest = levels.map(\.typeCap).min()!
        #expect(levels[one].typeCap == smallest)
        #expect(levels[..<one].contains { $0.subtitleLines == 2 && $0.typeCap < .accessibility5 })
        #expect(one == levels.count - 1)
    }
}
