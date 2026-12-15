import UserNotifications

/// s-09-comeback-push-reword: rewrites a pushed "New PS5 update" alert for a game the player marked on a break or finished, on the
/// device, with the comeback words (ComebackAlertWords, the same function as the app's local alerts). The push carries only public
/// facts about the update; play status stays in the snapshot the app writes to a shared keychain item. Anything missing, and the alert keeps the
/// words it was pushed with.
final class NotifyService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        original = request.content
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent,
              let body = ComebackAlertSnapshot.load().body(userInfo: request.content.userInfo) else {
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
