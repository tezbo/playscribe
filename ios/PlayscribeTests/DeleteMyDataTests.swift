import Foundation
import Testing
@testable import Playscribe

/// s-081-delete-my-data: one Settings row removes everything Playscribe holds about this player (the card's data_list). The relay
/// goes first: only when it holds nothing for this phone is anything on the phone removed, so the app never says done while the
/// relay still holds a token or a game list, and a failed try loses nothing. An extension of PushRegistrarTests, so it runs in
/// that serialized suite and never races it for the shared relay stub.
extension PushRegistrarTests {
    private func scratch() -> (model: AppModel, eraser: PhoneDataEraser, folder: URL, defaults: UserDefaults) {
        let folder = URL.temporaryDirectory.appending(path: "delete-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("cached".utf8).write(to: folder.appending(path: "feed-cache.json"))
        let suite = "delete-my-data-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set("animated", forKey: "coverMotion")
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "delete-\(UUID().uuidString).json"))
        m.resetDemo()
        let eraser = PhoneDataEraser(folders: [folder], defaults: defaults, widgetFolder: nil, clearsSystemStores: false)
        return (m, eraser, folder, defaults)
    }

    private func files(_ folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    @Test("Delete my data: the relay forgets both keys, then the phone is emptied and back at first run")
    func deleteMyDataRemovesEverything() async {
        setUp(key: "key-1")
        PushRegistrar.staleKeys = .memory("old-key")
        StubRelay.handler = { _ in (204, Data()) }
        let s = scratch()
        #expect(!s.model.data.collection.isEmpty)

        let result = await s.model.deleteMyData(eraser: s.eraser, crashReports: nil)

        #expect(result == .done)
        let deletes = StubRelay.seen.filter { $0.httpMethod == "DELETE" && $0.url?.path == "/v1/devices/me" }
        #expect(Set(deletes.compactMap { $0.value(forHTTPHeaderField: "Authorization") }) == ["Bearer key-1", "Bearer old-key"])
        #expect(PushRegistrar.keys.read() == nil && PushRegistrar.staleKeys.read() == nil)
        #expect(s.model.data.collection.isEmpty, "the Library is gone")
        #expect(s.model.data.read.isEmpty && s.model.data.notes.isEmpty && s.model.data.notify.isEmpty)
        #expect(s.model.toast?.text == "Your data is deleted from this device and Playscribe’s alert service.")
        #expect(files(s.folder).isEmpty, "cached files are gone")
        #expect(s.defaults.string(forKey: "coverMotion") == nil, "settings outside the state file are gone")
        #expect(s.model.data.relayHeldAfterDelete == true, "nothing goes back to the relay until a game is added")
    }

    @Test("Delete my data offline: nothing is removed, on the phone or off it, and it can be tried again")
    func deleteMyDataOfflineRemovesNothing() async {
        setUp(key: "key-1")
        StubRelay.handler = { _ in (503, Data()) }
        let s = scratch()
        let before = s.model.data.collection

        let result = await s.model.deleteMyData(eraser: s.eraser, crashReports: nil)

        #expect(result == .relayNotConfirmed)
        #expect(PushRegistrar.keys.read() == "key-1", "the key stays, so the next try can still ask the relay")
        #expect(s.model.data.collection == before, "the Library stays")
        #expect(files(s.folder) == ["feed-cache.json"])
        #expect(s.defaults.string(forKey: "coverMotion") == "animated")
        #expect(s.model.data.relayHeldAfterDelete == nil)
        #expect(!PushRegistrar.held, "a failed delete lets calls out again")

        StubRelay.handler = { _ in (204, Data()) }
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done, "tried again online, it finishes")
        #expect(s.model.data.collection.isEmpty)
    }

    @Test("Delete my data with an old install's key: a 401 counts as gone; one failed key keeps everything")
    func deleteMyDataNeedsEveryKeyGone() async {
        setUp(key: "key-1")
        PushRegistrar.staleKeys = .memory("old-key")
        StubRelay.handler = { r in r.value(forHTTPHeaderField: "Authorization") == "Bearer old-key" ? (500, Data()) : (401, Data()) }
        let s = scratch()
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .relayNotConfirmed)
        #expect(PushRegistrar.keys.read() == nil, "the relay no longer knew this key")
        #expect(PushRegistrar.staleKeys.read() == "old-key", "the old record may still be there, so it is kept and asked again")
        #expect(!s.model.data.collection.isEmpty, "the phone keeps everything until the relay holds nothing")
    }

    @Test("The relay answering \"no such device\" (401) for both keys is success: both keychain items go, and the phone is emptied")
    func deleteMyDataTreatsGoneAsDone() async {
        setUp(key: "key-1")
        PushRegistrar.staleKeys = .memory("old-key")
        StubRelay.handler = { _ in (401, Data()) }
        let s = scratch()
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done)
        #expect(PushRegistrar.keys.read() == nil && PushRegistrar.staleKeys.read() == nil)
        #expect(s.model.data.collection.isEmpty)
    }

    @Test("A player who never turned on alerts or Help keep my games up to date has no key: nothing is sent, so it works offline")
    func deleteMyDataWithoutAKey() async {
        setUp(key: nil)
        let s = scratch()
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done)
        #expect(StubRelay.seen.isEmpty)
        #expect(s.model.data.collection.isEmpty)
    }

    @Test("After a delete, the first game added lets the relay hear from this phone again, once")
    func relayHoldLiftsOnTheFirstGame() async throws {
        setUp(key: nil)
        let s = scratch()
        let game = try #require(s.model.data.collection.first)
        _ = await s.model.deleteMyData(eraser: s.eraser, crashReports: nil)
        #expect(!s.model.releaseRelayHoldIfNeeded(), "an empty Library sends nothing")
        s.model.data.collection = [game]
        #expect(s.model.releaseRelayHoldIfNeeded())
        #expect(s.model.data.relayHeldAfterDelete == nil)
        #expect(!s.model.releaseRelayHoldIfNeeded(), "only once")
    }

    // MARK: Quinn's hold on #1159: one record per phone, and none left behind by a call already out.

    private var dawnwalker: [PushRegistrar.Follow] { [PushRegistrar.Follow(gameId: "dawnwalker", igdbId: nil, notify: "all")] }
    private func posts() -> [String] { StubRelay.seen.filter { $0.httpMethod == "POST" }.map { $0.url!.path } }
    private func deletedKeys() -> [String] { StubRelay.seen.filter { $0.httpMethod == "DELETE" }.compactMap { $0.value(forHTTPHeaderField: "Authorization") } }
    /// Waits for the stub to have a request of this kind, so the delete starts while it is still unanswered.
    private func waitUntilOut(_ method: String) async throws {
        for _ in 0..<200 where !StubRelay.seen.contains(where: { $0.httpMethod == method }) { try await Task.sleep(for: .milliseconds(10)) }
        try #require(StubRelay.seen.contains(where: { $0.httpMethod == method }), "SETUP: no \(method) went out")
    }

    @Test("After a delete, alerts and Help keep my games up to date both on: the first game makes one record, never two")
    func firstGameAfterADeleteMakesOneRecord() async throws {
        setUp(key: nil)
        StubRelay.handler = { r in
            if r.httpMethod == "POST" { usleep(200_000); return (201, Data(#"{"deviceKey":"k-one"}"#.utf8)) }
            return (200, Data())
        }
        let s = scratch()
        let games = s.model.data.collection
        try #require(games.count > 1)
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done)
        s.model.data.keepCurrent = true
        await s.model.tellRelay(token: "abc")?.value
        #expect(StubRelay.seen.isEmpty, "an empty Library sends nothing")
        s.model.data.collection = [games[0]]
        let first = s.model.tellRelay(token: "abc")
        // A second game, saved before the first answer is back.
        s.model.data.collection = Array(games.prefix(2))
        let second = s.model.tellRelay(token: "abc")
        await first?.value; await second?.value
        #expect(posts() == ["/v1/devices"], "one POST, one record: \(posts())")
        #expect(PushRegistrar.keys.read() == "k-one")
        let put = try #require(StubRelay.seen.last(where: { $0.httpMethod == "PUT" }), "the second game reaches the record")
        let body = try JSONSerialization.jsonObject(with: put.httpBody ?? Data()) as? [String: Any]
        #expect((body?["follows"] as? [Any])?.count == 2)
    }

    @Test("A first registration still out when the delete starts: its record is deleted too, and nothing is sent afterwards")
    func aSlowFirstRegistrationIsDeletedToo() async throws {
        for route in ["/v1/devices", "/v1/follows"] {
            setUp(key: nil)
            StubRelay.handler = { r in
                if r.httpMethod == "POST" { usleep(400_000); return (201, Data(#"{"deviceKey":"k-late"}"#.utf8)) }
                return (r.httpMethod == "DELETE" ? 204 : 200, Data())
            }
            let s = scratch()
            let out = route == "/v1/devices" ? PushRegistrar.register(token: "abc", follows: dawnwalker, hourly: true) : PushRegistrar.syncKeepCurrent(true, follows: dawnwalker)
            try await waitUntilOut("POST")
            #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done)
            await out?.value
            #expect(posts() == [route])
            #expect(deletedKeys() == ["Bearer k-late"], "the record the late answer made is deleted")
            #expect(StubRelay.seen.last?.httpMethod == "DELETE", "nothing follows the delete")
            #expect(PushRegistrar.keys.read() == nil)
            // The app becoming active registers again with whatever it has: held, so nothing goes.
            let sent = StubRelay.seen.count
            await PushRegistrar.register(token: "abc", follows: dawnwalker)?.value
            await PushRegistrar.syncKeepCurrent(true, follows: dawnwalker)?.value
            #expect(StubRelay.seen.count == sent)
        }
    }

    @Test("A list update that gets its 401 during the delete does not register the phone again")
    func a401DuringTheDeleteMakesNoNewRecord() async throws {
        setUp()
        StubRelay.handler = { r in
            if r.httpMethod == "POST" { return (200, Data(#"{"deviceKey":"key-1"}"#.utf8)) }
            if r.httpMethod == "PUT" { usleep(400_000); return (401, Data()) }
            return (r.httpMethod == "DELETE" ? 204 : 200, Data())
        }
        let s = scratch()
        await PushRegistrar.register(token: "abc", follows: dawnwalker)?.value
        let before = posts().count
        let update = PushRegistrar.syncFollows(dawnwalker)
        try await waitUntilOut("PUT")
        #expect(await s.model.deleteMyData(eraser: s.eraser, crashReports: nil) == .done)
        await update?.value
        #expect(posts().count == before, "no new record: \(posts())")
        #expect(PushRegistrar.keys.read() == nil)
    }

    @Test("Alerts turned on while the relay can’t answer: the keep-current record keeps its key, so it can still be deleted")
    func anUnansweredTokenKeepsTheRecordsKey() async {
        setUp(key: nil)
        StubRelay.handler = { r in
            if r.httpMethod == "POST" { return (201, Data(#"{"deviceKey":"k-follows"}"#.utf8)) }
            return (503, Data())
        }
        await PushRegistrar.syncKeepCurrent(true, follows: dawnwalker)?.value
        await PushRegistrar.register(token: "abc", follows: dawnwalker)?.value
        #expect(PushRegistrar.keys.read() == "k-follows")
        #expect(posts() == ["/v1/follows"], "no second record: \(posts())")
    }

    @Test("Alerts and Help keep my games up to date both on: a game added later still reaches the relay")
    func aPushDeviceWithHourlyChecksSendsItsList() async throws {
        setUp()
        let s = scratch()
        s.model.data.keepCurrent = true
        await s.model.tellRelay(token: nil)?.value
        let put = try #require(StubRelay.seen.last)
        #expect(put.httpMethod == "PUT" && put.url?.path == "/v1/devices/me/follows")
        #expect(StubRelay.seen.first?.httpMethod == "PATCH", "the hourly flag goes first, on its own")
    }
}
