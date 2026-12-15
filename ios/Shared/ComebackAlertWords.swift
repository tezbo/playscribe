import Foundation
import Security

/// s-09 comeback alert words, in one place for both routes: the app's own local alerts (NotificationService) and pushed alerts, which
/// the notification service extension (PlayscribeNotify) rewrites on the device. Spec part 3: option A, with C when the reason matches,
/// until the product owner picks; the pick is a change to `body` only. The title stays "New PS5 update".
/// - C, when the update's own notes answer the reason the player gave: a bug break and the update lists fixes ("<Game> <update> lists
///   14 fixes."), or a wait for content and it lists new changes ("… lists 6 new changes."). "Lists", never "fixed your bug".
/// - A otherwise: "<Game> <update> is out. 3 updates since your break.", or for one "… is out, the first update since your break."
///   ("since you finished" for a finished game). Before any notes the missing notes still lead (N-12).
/// - Past 110 characters: nil, and the caller keeps the standard words.
nonisolated enum ComebackAlertWords {
    static let maxBody = 110

    /// `label` is "<Game> <update>" as the standard alert names it; `reason` is a BreakReason raw value.
    static func body(label: String, ownFixed: Int, ownNew: Int, hasNotes: Bool, count: Int, finished: Bool, reason: String?) -> String? {
        let when = finished ? "since you finished" : "since your break"
        // One update: "…, the first update since your break." (Iris, #995); several: ". 3 updates since your break."
        let since = count <= 1 ? ", the first update \(when)." : ". \(count) updates \(when)."
        let line: String
        if !finished, reason == "bug", ownFixed > 0 {
            line = "\(label) lists \(ownFixed) fix\(ownFixed == 1 ? "" : "es")."
        } else if !finished, reason == "waitingForContent", ownNew > 0 {
            line = "\(label) lists \(ownNew) new change\(ownNew == 1 ? "" : "s")."
        } else if !hasNotes {
            line = "No patch notes found yet for \(label)" + since
        } else {
            line = "\(label) is out" + since
        }
        return line.count <= maxBody ? line : nil
    }
}

/// What the notification service extension needs to word a pushed alert for a game on a break or finished. The app writes it into
/// a shared keychain item whenever the feed or a play status changes; the extension only reads it. Play status never leaves the device: the
/// push carries only the update's public facts (its counts, its UTC day and its label).
nonisolated struct ComebackAlertSnapshot: Codable, Equatable, Sendable {
    struct Game: Codable, Equatable, Sendable {
        /// The UTC day of the break or finish, "yyyy-MM-dd"; updates on or after it count.
        var since: String
        var finished: Bool
        /// BreakReason raw value, only for a break with a reason.
        var reason: String?
        /// Live PS5 updates the app already knows since that day.
        var updates: [String]
        /// Any of them lists something new (a finished game gets the words only then, or when the pushed update does).
        var addsSomething: Bool
    }

    var games: [String: Game]

    static let fileName = "comeback-alerts.json"
    static let empty = ComebackAlertSnapshot(games: [:])

    /// The pushed alert's new body, or nil to keep the words the push carried.
    func body(gameID: String, releaseID: String, day: String, label: String, fixed: Int, new: Int, hasNotes: Bool) -> String? {
        guard let g = games[gameID], !day.isEmpty, day >= g.since else { return nil }
        guard !g.finished || g.addsSomething || new > 0 else { return nil }
        let count = Set(g.updates + [releaseID]).count
        return ComebackAlertWords.body(label: label, ownFixed: fixed, ownNew: new, hasNotes: hasNotes, count: count,
                                       finished: g.finished, reason: g.reason)
    }

    /// The body for a push's userInfo (api.md: `label`, `day`, `digest.fixed`, `digest.new`, `notesPending`), or nil.
    func body(userInfo: [AnyHashable: Any]) -> String? {
        guard let gameID = userInfo["gameId"] as? String, let releaseID = userInfo["releaseId"] as? String,
              let label = userInfo["label"] as? String, let day = userInfo["day"] as? String,
              (userInfo["kind"] as? String) != "notes-arrived" else { return nil }
        let digest = userInfo["digest"] as? [String: Any]
        let fixed = (digest?["fixed"] as? NSNumber)?.intValue ?? 0
        let new = (digest?["new"] as? NSNumber)?.intValue ?? 0
        let pending = (userInfo["notesPending"] as? NSNumber)?.boolValue ?? false
        return body(gameID: gameID, releaseID: releaseID, day: day, label: label, fixed: fixed, new: new, hasNotes: !pending)
    }

    // Shared through the keychain group in Info.plist `PlayscribeKeychainGroup` (both entitlements list it), readable after the first
    // unlock so a push to a locked phone is worded too. One small item; nothing in it leaves the device. Also written to the App Group
    // file, which the extension reads only where it has the App Group (the simulator, Debug): a simulator build is not signed with
    // keychain groups (run 49638407883: the keychain write did not read back), and the release lane can't give the extension the App
    // Group (signing check run 49628481671).
    private static let service = "comeback-alerts"
    private static func query() -> [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "PlayscribeKeychainGroup") as? String, !group.isEmpty else { return nil }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: "snapshot", kSecAttrAccessGroup as String: group]
    }
    private static var fileURL: URL? {
        let group = Bundle.main.object(forInfoDictionaryKey: "PlayscribeAppGroup") as? String ?? "group.co.codeconnectors.playscribe"
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(fileName)
    }

    /// The last read's route and status, for the CI log ("keychain", "file", or "none <OSStatus>").
    nonisolated(unsafe) static var lastRead = ""

    static func load() -> ComebackAlertSnapshot {
        var status: OSStatus = errSecParam
        if var q = query() {
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            status = SecItemCopyMatching(q as CFDictionary, &out)
            if status == errSecSuccess, let data = out as? Data, let snap = try? JSONDecoder().decode(ComebackAlertSnapshot.self, from: data) {
                lastRead = "keychain"; return snap
            }
        }
        if let url = fileURL, let data = try? Data(contentsOf: url), let snap = try? JSONDecoder().decode(ComebackAlertSnapshot.self, from: data) {
            lastRead = "file (keychain \(status))"; return snap
        }
        lastRead = "none (keychain \(status), file \(fileURL == nil ? "no group" : "missing"))"
        return .empty
    }

    /// Writes both routes; returns the keychain status for the CI log.
    @discardableResult func save() -> OSStatus {
        guard let data = try? JSONEncoder().encode(self) else { return errSecParam }
        if let url = Self.fileURL { try? data.write(to: url, options: .atomic) }
        guard let q = Self.query() else { return errSecParam }
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(q.merging(attrs) { $1 } as CFDictionary, nil) }
        return status
    }
}
