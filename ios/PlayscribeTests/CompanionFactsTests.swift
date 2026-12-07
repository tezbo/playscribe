import Foundation
import Testing
@testable import Playscribe

/// companion-igdb-base: the base facts every game's Companion can show, from the feed's `info/<n>.json`.
struct CompanionFactsTests {
    private func info(_ json: String) throws -> GameBasics {
        try JSONDecoder().decode(GameBasics.self, from: Data(json.utf8))
    }

    @Test func olderDataWithoutTheNewKeysStillDecodesAndGivesNoFacts() throws {
        let i = try info(#"{"summary":"A game."}"#)
        #expect(i.modes == nil && i.timeToBeat == nil)
        #expect(CompanionModel.facts(i).isEmpty)
        #expect(CompanionModel.facts(nil).isEmpty)
    }

    @Test func factsComeInAFixedOrderAndOnlyWhereTheFeedHasThem() throws {
        let i = try info(#"{"modes":["Single player","Co-operative"],"themes":["Fantasy"],"franchises":["Witcher"],"timeToBeat":{"normally":51.5}}"#)
        #expect(CompanionModel.facts(i) == [
            .init(label: "Time to beat", value: "About 52 hours"),
            .init(label: "Modes", value: "Single player, Co-operative"),
            .init(label: "Franchise", value: "Witcher"),
            .init(label: "Themes", value: "Fantasy"),
        ])
        let partial = try info(#"{"themes":[],"franchises":["Souls","Elden Ring"],"timeToBeat":{"normally":0}}"#)
        #expect(CompanionModel.facts(partial) == [.init(label: "Franchises", value: "Souls, Elden Ring")])
    }

    @Test func timeToBeatReadsAsAboutAndNeverFalselyPrecise() {
        #expect(CompanionModel.timeToBeat(12) == "About 12 hours")
        #expect(CompanionModel.timeToBeat(1) == "About 1 hour")
        #expect(CompanionModel.timeToBeat(21.6) == "About 22 hours")
        #expect(CompanionModel.timeToBeat(0.5) == "Under an hour")
    }

    @Test func theRushedAndCompleteRunsFormASecondLineOnlyWhereTheFeedHasThem() throws {
        let all = try info(#"{"timeToBeat":{"hastily":14.6,"normally":21.6,"completely":60.2}}"#)
        #expect(CompanionModel.facts(all) == [.init(label: "Time to beat", value: "About 22 hours", detail: "Rushed about 15 hours, everything about 60 hours")])
        let one = try info(#"{"timeToBeat":{"normally":10,"completely":25}}"#)
        #expect(CompanionModel.facts(one).first?.detail == "everything about 25 hours")
        let onlyOthers = try info(#"{"timeToBeat":{"hastily":0.4,"completely":9}}"#)
        #expect(CompanionModel.facts(onlyOthers) == [.init(label: "Time to beat", value: "Rushed under an hour, everything about 9 hours")])
    }

    @Test func theBlockIsFirstNamesGameDatabaseAndCountsAsCompanionContent() throws {
        let i = try info(#"{"modes":["Single player"]}"#)
        let slots = CompanionModel.build(entries: [], links: nil, info: i)
        #expect(slots == [.glance([.init(label: "Modes", value: "Single player")]), .sources(["Game database"])])
        #expect(!"\(slots)".contains("IGDB"))
        #expect(CompanionModel.build(entries: [], links: nil, info: nil).isEmpty)
        #expect(CompanionModel.spoken(.init(label: "Time to beat", value: "About 22 hours")) == "Time to beat, about 22 hours")
    }
}
