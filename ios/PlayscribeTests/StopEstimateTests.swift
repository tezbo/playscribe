import Foundation
import Testing
@testable import Playscribe

/// s-09-break-since-when (Iris, comeback spec "When did you stop?"): an optional estimate back-dates a break or a finish by 1, 3, 6 or
/// 12 months; no chip leaves it today, and the chosen chip tapped again clears it.
@MainActor
struct StopEstimateTests {
    private let now = Date(timeIntervalSince1970: 1_797_300_000)   // 2026-12-15 02:00 UTC
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }

    @Test("the four chips read the spec's words; the first three back-date by 1, 3 and 6 UTC months, and 'A year or more' has no date (bug-214)")
    func wordsAndMonths() {
        #expect(PlayStatus.StopEstimate.allCases.map(\.label) == ["About a month ago", "About 3 months ago", "About 6 months ago", "A year or more"])
        #expect(PlayStatus.StopEstimate.yearOrMore.date(from: now) == PlayStatus.openEnded, "counts every update held")
        for (e, months) in zip(PlayStatus.StopEstimate.allCases.dropLast(), [1, 3, 6]) {
            let d = e.date(from: now)
            #expect(utc.dateComponents([.month], from: d, to: now).month == months)
            #expect(utc.component(.day, from: d) == 15, "same day of the month")
        }
    }

    @Test("the row asks about a break or a finish only")
    func question() {
        #expect(PlayStatus.onBreak(reason: .bug, since: now).stopQuestion == "When did you stop?")
        #expect(PlayStatus.finished(since: now).stopQuestion == "When did you finish?")
        #expect(PlayStatus.playing.stopQuestion == nil)
        #expect(PlayStatus.unset.stopQuestion == nil)
    }

    @Test("choosing back-dates and keeps the reason; the chosen chip again clears it to today; other statuses don't change")
    func chooseAndClear() {
        var s = PlayStatus.onBreak(reason: .bug, since: now)
        #expect(s.stopEstimate(now: now) == nil, "no chip: since is today")
        s = s.choosing(.sixMonths, now: now)
        #expect(s == .onBreak(reason: .bug, since: PlayStatus.StopEstimate.sixMonths.date(from: now)))
        #expect(s.stopEstimate(now: now) == .sixMonths)
        s = s.choosing(.month, now: now)
        #expect(s.stopEstimate(now: now) == .month, "another chip moves the choice")
        s = s.choosing(.month, now: now)
        #expect(s == .onBreak(reason: .bug, since: now), "the chosen chip again clears it")
        #expect(PlayStatus.finished(since: now).choosing(.yearOrMore, now: now) == .finished(since: PlayStatus.StopEstimate.yearOrMore.date(from: now)))
        #expect(PlayStatus.playing.choosing(.month, now: now) == .playing)
        #expect(PlayStatus.unset.choosing(.month, now: now) == .unset)
    }

    @Test("a reason picked after an estimate keeps the back-dated day")
    func reasonKeepsDay() {
        let s = PlayStatus.onBreak(reason: nil, since: now).choosing(.threeMonths, now: now).choosing(.waitingForContent)
        #expect(s.reason == .waitingForContent)
        #expect(s.stopEstimate(now: now) == .threeMonths)
    }

    @Test("a day later nothing shows as chosen, and the status line keeps a month-only date")
    func nextDayAndLine() {
        let s = PlayStatus.onBreak(reason: nil, since: now).choosing(.threeMonths, now: now)
        #expect(s.stopEstimate(now: now.addingTimeInterval(86_400)) == nil)
        #expect(s.ownedLine() == "Owned, taking a break since Sep 2026")
    }

    @Test("the Status menu adds the question after the reasons on a break, alone after the chips when finished, and sets the day")
    func menu() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "stop-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        m.setStatus(id, .owned)
        m.setPlayStatus(id, .playing)
        let titles = m.playStatusMenu(id).compactMap(\.title)
        #expect(!titles.contains("When did you stop?"))
        #expect(!titles.contains("When did you finish?"))

        m.setPlayStatus(id, .onBreak(reason: nil, since: .now))
        var sections = m.playStatusMenu(id)
        #expect(Array(sections.map(\.title).suffix(2)) == ["What stopped you?", "When did you stop?"])
        let stop = try #require(sections.last)
        #expect(stop.items.map(\.id) == ["stop-1", "stop-3", "stop-6", "stop-12"])
        let checked = stop.items.filter(\.checked).count   // a negated rethrowing call inside #expect fails to compile (Precheck, twice)
        #expect(checked == 0)
        stop.items[3].action()
        #expect(m.playStatus(id).stopEstimate() == .yearOrMore)
        #expect(m.playStatusMenu(id).last?.items[3].checked == true)

        m.setPlayStatus(id, .finished(since: .now))
        sections = m.playStatusMenu(id)
        #expect(sections.count == 2)
        #expect(sections.last?.title == "When did you finish?")
    }
}
