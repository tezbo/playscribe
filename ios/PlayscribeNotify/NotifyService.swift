import OSLog
import UserNotifications

/// s-09-comeback-push-reword: rewrites a pushed "New PS5 update" alert for a game the player marked on a break or finished, on the
/// device, with the comeback words (ComebackAlertWords, the same function as the app's local alerts). The push carries only public
/// facts about the update; play status stays in the snapshot the app writes to a shared keychain item. Anything missing, and the alert keeps the
/// words it was pushed with.
final class NotifyService: UNNotificationServiceExtension {
    private static let log = Logger(subsystem: "co.codeconnectors.playscribe.notify", category: "comeback")
    private var handler: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        original = request.content
        let snap = ComebackAlertSnapshot.load()
        let body = snap.body(userInfo: request.content.userInfo)
        // Ids and counts only, never a body or a play status (CI reads this to tell "not run" from "nothing to reword").
        Self.log.notice("""
            push \(request.content.userInfo["gameId"] as? String ?? "-", privacy: .public) \
            snapshot games \(snap.games.count, privacy: .public), has game \(snap.games[request.content.userInfo["gameId"] as? String ?? ""] != nil, privacy: .public), \
            reworded \(body != nil, privacy: .public), read \(ComebackAlertSnapshot.lastRead, privacy: .public)
            """)
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent, let body else {
            contentHandler(request.content)
            return
        }
        content.body = body
        contentHandler(content)
    }

    /// Out of time: the alert as it was pushed.
    override func serviceExtensionTimeWillExpire() {
        if let handler, let original { handler(original) }
    }
}
