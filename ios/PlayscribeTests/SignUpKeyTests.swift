import Foundation
import Testing
@testable import Playscribe

/// bug-281: a sign-up whose answer is lost still makes a record on the relay. The phone saves its own key before it signs up, so a retry
/// finds that record and Delete my data, the hourly switch and alerts going off all reach it. An extension of PushRegistrarTests, so it
/// runs in that serialized suite and never races it for the shared relay stub.
extension PushRegistrarTests {
    private var list: [PushRegistrar.Follow] { [PushRegistrar.Follow(gameId: "dawnwalker", igdbId: nil, notify: "major")] }

    /// The relay with bug-281's rules: a record is made under the key it is sent, and the same key is the same record.
    nonisolated private final class KeyedRelay: @unchecked Sendable {
        private let lock = NSLock()
        private var _records: [String: String?] = [:]   // key -> alert token, nil without alerts
        private var _losesSignUps = false
        private var _offline = false
        private var _refusesOnce = false
        var records: [String: String?] { lock.withLock { _records } }
        var losesSignUps: Bool { get { lock.withLock { _losesSignUps } } set { lock.withLock { _losesSignUps = newValue } } }
        var offline: Bool { get { lock.withLock { _offline } } set { lock.withLock { _offline = newValue } } }

        /// The next call with a key gets a 401 although its record is there.
        var refusesOnce: Bool { get { lock.withLock { _refusesOnce } } set { lock.withLock { _refusesOnce = newValue } } }

        func handle(_ r: URLRequest) -> (Int, Data) {
            lock.withLock {
                if _offline { return (0, Data()) }
                if _refusesOnce, r.httpMethod != "POST" { _refusesOnce = false; return (401, Data()) }
                let key = (r.value(forHTTPHeaderField: "Authorization") ?? "").replacingOccurrences(of: "Bearer ", with: "")
                let body = (try? JSONSerialization.jsonObject(with: r.httpBody ?? Data())) as? [String: Any] ?? [:]
                switch (r.httpMethod ?? "", r.url!.path) {
                case ("POST", "/v1/follows"), ("POST", "/v1/devices"):
                    if let token = body["apnsToken"] as? String { _records[key] = .some(token) }
                    else if _records[key] == nil { _records[key] = .some(nil) }
                    return _losesSignUps ? (0, Data()) : (201, Data(#"{"deviceKey":"\#(key)","follows":[]}"#.utf8))
                case ("DELETE", "/v1/devices/me"):
                    _records[key] = nil
                    return (204, Data())
                case (_, "/v1/devices/me"), (_, "/v1/devices/me/follows"):
                    if let token = body["apnsToken"] as? String, _records[key] != nil { _records[key] = .some(token) }
                    return _records[key] == nil ? (401, Data()) : (200, Data())
                default: return (200, Data())
                }
            }
        }
    }

    private func start() -> KeyedRelay {
        setUp(key: nil)
        let relay = KeyedRelay()
        StubRelay.handler = { relay.handle($0) }
        return relay
    }
    private var posts: [URLRequest] { StubRelay.seen.filter { $0.httpMethod == "POST" } }

    @Test("Hourly checks: the sign-up's answer is lost, and Delete my data still removes its record")
    func deleteReachesALostFollowsSignUp() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        #expect(relay.records.count == 1 && PushRegistrar.keys.read() == nil, "a record the phone got no answer about")
        #expect(await PushRegistrar.deleteEverything())
        #expect(relay.records.isEmpty)
        #expect(PushRegistrar.signUpKeys.read() == nil)
    }

    @Test("Alerts: the sign-up's answer is lost, and Delete my data still removes its record and token")
    func deleteReachesALostAlertSignUp() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.register(token: "abc", follows: list)?.value
        #expect(relay.records.count == 1 && PushRegistrar.keys.read() == nil)
        #expect(await PushRegistrar.deleteEverything())
        #expect(relay.records.isEmpty)
    }

    @Test("Delete my data offline after a lost sign-up is not done, and works when tried again online")
    func deleteAfterALostSignUpNeedsAnAnswer() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.register(token: "abc", follows: list)?.value
        relay.offline = true
        #expect(await PushRegistrar.deleteEverything() == false, "it never says deleted while a record may be there")
        #expect(PushRegistrar.signUpKeys.read() != nil, "the key is kept, so it can be tried again")
        relay.offline = false
        #expect(await PushRegistrar.deleteEverything())
        #expect(relay.records.isEmpty)
    }

    @Test("A retry after a lost answer finds the same record, for hourly checks and for alerts", arguments: [false, true])
    func retryMakesNoSecondRecord(alerts: Bool) async {
        let relay = start()
        func signUp() async {
            if alerts { await PushRegistrar.register(token: "abc", follows: list)?.value }
            else { await PushRegistrar.syncKeepCurrent(true, follows: list)?.value }
        }
        relay.losesSignUps = true
        await signUp()
        relay.losesSignUps = false
        await signUp()
        #expect(posts.count == 2)
        #expect(Set(posts.compactMap { $0.value(forHTTPHeaderField: "Authorization") }).count == 1, "the same key both times")
        #expect(relay.records.count == 1)
        #expect(relay.records.keys.first == PushRegistrar.keys.read(), "and the phone holds it")
        #expect(PushRegistrar.signUpKeys.read() == nil)
    }

    @Test("The hourly switch off after a lost answer deletes the record")
    func switchOffReachesALostSignUp() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        await PushRegistrar.syncKeepCurrent(false, follows: list)?.value
        #expect(relay.records.isEmpty)
        #expect(PushRegistrar.signUpKeys.read() == nil && PushRegistrar.staleKeys.read() == nil)
    }

    @Test("The switch off while the sign-up is out, and its answer then lost: the record is deleted")
    func switchOffDuringASignUpThatIsLost() async {
        let relay = start()
        relay.losesSignUps = true
        let on = PushRegistrar.syncKeepCurrent(true, follows: list)
        let off = PushRegistrar.syncKeepCurrent(false, follows: list)
        await on?.value; await off?.value
        #expect(posts.count == 1 && relay.records.isEmpty)
        #expect(PushRegistrar.signUpKeys.read() == nil)
    }

    @Test("Alerts off after a lost answer deletes the alert record; a follow-list sign-up is left alone while its switch is on")
    func alertsOffReachesALostSignUp() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.register(token: "abc", follows: list)?.value
        await PushRegistrar.forgetDevice(keepFollows: true)?.value
        #expect(relay.records.isEmpty)

        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        #expect(PushRegistrar.forgetDevice(keepFollows: true) == nil)
        #expect(relay.records.count == 1 && PushRegistrar.signUpKeys.read() != nil)
    }

    @Test("Hourly sign-up lost, then alerts turned on: one record in the end, the one the phone holds")
    func theOtherKindOfSignUpLeavesNothingBehind() async {
        let relay = start()
        relay.losesSignUps = true
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        relay.losesSignUps = false
        await PushRegistrar.register(token: "abc", follows: list)?.value
        await PushRegistrar.deleteStaleRecord()?.value
        #expect(relay.records.count == 1)
        #expect(relay.records.keys.first == PushRegistrar.keys.read())
        #expect(PushRegistrar.staleKeys.read() == nil)
    }

    @Test("Every launch registers with the key this phone has, so the record keeps it")
    func eachLaunchKeepsTheKey() async {
        let relay = start()
        await PushRegistrar.register(token: "abc", follows: list)?.value
        let key = PushRegistrar.keys.read()
        await PushRegistrar.register(token: "abc", follows: list)?.value
        #expect(key != nil && PushRegistrar.keys.read() == key)
        #expect(Set(posts.compactMap { $0.value(forHTTPHeaderField: "Authorization") }) == ["Bearer \(key ?? "")"])
        #expect(relay.records.count == 1)
    }

    @Test("A 401 just after signing up (the relay can't see the new record yet) signs up again with the same key", arguments: [false, true])
    func a401KeepsTheKey(alerts: Bool) async {
        let relay = start()
        if alerts { await PushRegistrar.register(token: "abc", follows: list)?.value }
        else { await PushRegistrar.syncKeepCurrent(true, follows: list)?.value }
        let key = PushRegistrar.keys.read()
        let more = list + [PushRegistrar.Follow(gameId: "kcd2", igdbId: nil, notify: "all")]
        relay.refusesOnce = true
        if alerts { await PushRegistrar.syncFollows(more)?.value } else { await PushRegistrar.syncKeepCurrent(true, follows: more)?.value }
        #expect(posts.count == 2 && key != nil && PushRegistrar.keys.read() == key)
        #expect(Set(posts.compactMap { $0.value(forHTTPHeaderField: "Authorization") }).count == 1)
        #expect(relay.records.count == 1)
    }

    @Test("The switch off and on again before the delete is answered: the new record is one the phone holds the key to")
    func aSignUpWaitsForADeleteThatIsOut() async throws {
        let relay = start()
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        let key = PushRegistrar.keys.read()
        StubRelay.answerDelay = { $0.httpMethod == "DELETE" ? 0.5 : 0 }
        let off = PushRegistrar.syncKeepCurrent(false, follows: list)
        for _ in 0..<200 where !relay.records.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(relay.records.isEmpty, "the relay has deleted the record, its answer is still on the way")
        let more = list + [PushRegistrar.Follow(gameId: "kcd2", igdbId: nil, notify: "all")]
        await PushRegistrar.syncKeepCurrent(true, follows: more)?.value
        await off?.value
        #expect(relay.records.count == 1)
        #expect(PushRegistrar.keys.read() != nil && relay.records.keys.first == PushRegistrar.keys.read())
        #expect(PushRegistrar.keys.read() != key)
    }

    @Test("A launch that is answered with the key this phone has writes nothing to the Keychain")
    func anUnchangedKeyIsNotWrittenAgain() async {
        _ = start()
        await PushRegistrar.register(token: "abc", follows: list)?.value
        let key = PushRegistrar.keys.read()
        PushRegistrar.keys = DeviceKeyStore(read: { key }, store: { _ in Issue.record("wrote an unchanged key"); return true })
        await PushRegistrar.register(token: "abc", follows: list)?.value
        #expect(posts.count == 2 && key != nil)
    }

    @Test("After a delete that worked, the next sign-up has a new key")
    func aNewKeyAfterADelete() async {
        let relay = start()
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        let key = PushRegistrar.keys.read()
        await PushRegistrar.syncKeepCurrent(false, follows: list)?.value
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        #expect(key != nil && PushRegistrar.keys.read() != nil && PushRegistrar.keys.read() != key)
        #expect(relay.records.count == 1)
    }

    @Test("No sign-up without a saved key: a Keychain that refuses it means no request")
    func noSavedKeyNoSignUp() async {
        _ = start()
        PushRegistrar.signUpKeys = DeviceKeyStore(read: { nil }, store: { _ in false })
        await PushRegistrar.syncKeepCurrent(true, follows: list)?.value
        await PushRegistrar.register(token: "abc", follows: list)?.value
        #expect(StubRelay.seen.isEmpty)
    }

    @Test("A reinstall hands over every key left behind, and an older one still waiting is not pushed out")
    func everyLeftoverKeyIsDeleted() async {
        let relay = start()
        PushRegistrar.keys = .memory("key-1")
        PushRegistrar.staleKeys = .memory("old-key")
        PushRegistrar.signUpKeys = .memory("lost-key")
        relay.offline = true
        await PushRegistrar.dropStaleKey()?.value
        #expect(PushRegistrar.keys.read() == nil && PushRegistrar.signUpKeys.read() == nil)
        StubRelay.seen = []
        relay.offline = false
        await PushRegistrar.deleteStaleRecord()?.value
        #expect(StubRelay.seen.compactMap { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer old-key", "Bearer key-1", "Bearer lost-key"])
        #expect(PushRegistrar.staleKeys.read() == nil)
    }
}
