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
}
