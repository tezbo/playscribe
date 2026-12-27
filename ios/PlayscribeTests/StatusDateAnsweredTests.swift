import Foundation
import Testing
@testable import Playscribe

/// bug-finish-date-never-given (Jun's Leah, 0.8 candidate 2): "Finished" chosen in Add with "When did you finish?" left unanswered read
/// "Owned, finished in Dec 2026", a month the player never gave. The status line names a month only when the player answered;
/// otherwise it says "Owned, finished" or "Owned, taking a break", words already in use. The stored date stays, for the comeback count.
@MainActor
struct StatusDateAnsweredTests {
    private let now = Date(timeIntervalSince1970: 1_797_300_000)   // 2026-12-15 02:00 UTC

    private func model() throws -> (AppModel, String) {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "status-date-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        m.setStatus(id, .owned)
        m.setPlayStatus(id, .unset)
        return (m, id)
    }

    private func line(_ m: AppModel, _ id: String) -> String? { m.entry(id)?.playStatusLine }

    @Test("unanswered: no month, the reason still shows; 'A year or more' keeps its words")
    func undatedWords() {
        #expect(PlayStatus.finished(since: now).ownedLine(dated: false) == "Owned, finished")
        #expect(PlayStatus.onBreak(reason: nil, since: now).ownedLine(dated: false) == "Owned, taking a break")
        #expect(PlayStatus.onBreak(reason: .bug, since: now).ownedLine(dated: false) == "Owned, taking a break, after a bug or crash")
        #expect(PlayStatus.onBreak(reason: .drifted, since: now).ownedLine(dated: false) == "Owned, taking a break, drifted off")
        #expect(PlayStatus.finished(since: PlayStatus.openEnded).ownedLine(dated: false) == "Owned, finished over a year ago")
        #expect(PlayStatus.onBreak(reason: nil, since: PlayStatus.openEnded).ownedLine(dated: false) == "Owned, taking a break for over a year")
        #expect(PlayStatus.playing.ownedLine(dated: false) == "Owned, playing now")
    }

    @Test("a chip tap is not an answer; an estimate is; tapping the chosen estimate again takes the answer back")
    func datedOnlyFromAnAnswer() {
        let tapped = PlayStatus.unset.toggling(.finished, now: now)
        #expect(!tapped.datedAfterSet(from: .unset, wasDated: false, now: now))
        let answered = tapped.choosing(.threeMonths, now: now)
        #expect(answered.datedAfterSet(from: tapped, wasDated: false, now: now))
        let cleared = answered.choosing(.threeMonths, now: now)
        #expect(!cleared.datedAfterSet(from: answered, wasDated: true, now: now))
        #expect(!PlayStatus.playing.datedAfterSet(from: .unset, wasDated: true, now: now))
    }

    @Test("Add with Finished and no answer reads 'Owned, finished'; with an answer it names the month")
    func addPath() throws {
        let (m, id) = try model()
        let g = try #require(m.game(id))
        m.removeGame(id)
        m.addGames([g], status: .owned, play: PlayStatus.unset.toggling(.finished))
        #expect(m.entry(id)?.playDated == false)
        #expect(line(m, id) == "Owned, finished")

        m.removeGame(id)
        let since = PlayStatus.StopEstimate.sixMonths.date(from: .now)
        m.addGames([g], status: .owned, play: PlayStatus.unset.toggling(.onBreak).choosing(.sixMonths))
        #expect(m.entry(id)?.playDated == true)
        #expect(line(m, id) == "Owned, taking a break since \(PlayStatus.monthYear(since))")
    }

    @Test("game page menu: Taking a break with no answer has no month; a reason keeps that; an answer adds the month; a reason later keeps it")
    func gamePagePath() throws {
        let (m, id) = try model()
        m.setPlayStatus(id, PlayStatus.unset.toggling(.onBreak, now: now), now: now)
        #expect(line(m, id) == "Owned, taking a break")
        m.setPlayStatus(id, m.playStatus(id).choosing(.waitingForContent), now: now)
        #expect(line(m, id) == "Owned, taking a break, waiting for new content")
        m.setPlayStatus(id, m.playStatus(id).choosing(.month, now: now), now: now)
        #expect(line(m, id) == "Owned, taking a break since Nov 2026, waiting for new content")
        // Days later the estimate no longer reads as chosen, but a reason change keeps the answered month.
        m.setPlayStatus(id, m.playStatus(id).choosing(.bug), now: now.addingTimeInterval(9 * 86_400))
        #expect(line(m, id) == "Owned, taking a break since Nov 2026, after a bug or crash")
        // Finished from a break is a new status: unanswered until the player answers again.
        m.setPlayStatus(id, m.playStatus(id).toggling(.finished, now: now), now: now)
        #expect(line(m, id) == "Owned, finished")
        m.setPlayStatus(id, .unset)
        #expect(m.entry(id)?.playDated == nil)
    }

    @Test("a date Playscribe inferred ('Still playing?' > Taking a break) never names a month")
    func inferredDate() throws {
        let (m, id) = try model()
        let firstUnopened = PlayStatus.StopEstimate.month.date(from: .now)   // even when it lands on an estimate's day
        m.setPlayStatus(id, .onBreak(reason: nil, since: firstUnopened), dated: false)
        #expect(line(m, id) == "Owned, taking a break")
    }

    @Test("saved games from before the flag read as unanswered, except 'A year or more'")
    func olderSaves() throws {
        let json = #"[{"gameID":"a","status":"owned","addedAt":0,"play":{"finished":{"since":786000000}}},"#
            + #"{"gameID":"b","status":"owned","addedAt":0,"play":{"finished":{"since":-978307200}}}]"#
        let entries = try JSONDecoder().decode([CollectionEntry].self, from: Data(json.utf8))
        #expect(entries.map(\.playDated) == [nil, nil])
        #expect(entries[0].playStatusLine == "Owned, finished")
        #expect(entries[1].playStatusLine == "Owned, finished over a year ago")
    }
}
