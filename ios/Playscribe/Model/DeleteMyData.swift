import Foundation
import UserNotifications
import WebKit
import WidgetKit

/// s-081-delete-my-data (0.8.1, before outside players): one Settings row removes everything Playscribe holds about this player.
/// The full list is the board card's data_list; docs/api.md "Delete my data" has the relay half. The relay goes first: only once
/// it holds nothing for this phone is anything on the phone removed, so a failed try loses nothing and can be tried again, and
/// the app never says done while the relay still holds a token or a game list.
enum DeleteMyDataResult: Equatable {
    case done
    /// The relay could not be reached or did not confirm the delete. Nothing was removed, on the phone or off it.
    case relayNotConfirmed
}

/// What lives on the phone outside the app's state file. Each place can be pointed elsewhere, so tests never touch the real ones.
struct PhoneDataEraser {
    /// Folders whose whole contents go: the state file and feed copies (Application Support), downloads (Caches), share cards and
    /// QA files (Documents), and scratch files (tmp).
    var folders: [URL] = [.applicationSupportDirectory, .cachesDirectory, .documentsDirectory, FileManager.default.temporaryDirectory]
    var defaults: UserDefaults = .standard
    /// The App Group container the widget reads (its snapshot and cover thumbnails).
    var widgetFolder: URL? = WidgetSnapshot.containerURL
    /// Keychain, web views, delivered alerts, the shared URL cache and the widget's timeline: system stores a test must not clear.
    var clearsSystemStores = true

    func erase(crashReports: CrashReportStore?) async {
        for folder in folders + [widgetFolder].compactMap({ $0 }) {
            for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: item)
            }
        }
        crashReports?.clear()
        for key in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: key) }
        guard clearsSystemStores else { return }
        ComebackAlertSnapshot.delete()
        URLCache.shared.removeAllCachedResponses()
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier))
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension AppModel {
    /// Settings' Delete my data, after its one confirm. Relay first, then the phone, then first run.
    func deleteMyData(eraser: PhoneDataEraser = PhoneDataEraser(), crashReports: CrashReportStore? = .shared) async -> DeleteMyDataResult {
        guard await PushRegistrar.deleteEverything() else {
            // Whatever changed while the calls were held goes now, a switch turned off included.
            if storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled {
                if data.keepCurrent != true { PushRegistrar.syncKeepCurrent(false, follows: follows) }
                tellRelay(token: nil)
            }
            return .relayNotConfirmed
        }
        await eraser.erase(crashReports: crashReports)
        // The keep-current record went with the relay delete above; switch it off first so the reset sends nothing more.
        data.keepCurrent = nil
        resetToFirstRun()
        data.relayHeldAfterDelete = true
        saveNow()
        toast = Toast(text: Self.deletedToast)
        return .done
    }

    /// Ezra's done line, on the first-run screen.
    static let deletedToast = "Your data is deleted from this device and Playscribe’s alert service."

    /// The first game added after Delete my data lets the relay hear from this phone again. True once, when the hold lifts.
    func releaseRelayHoldIfNeeded() -> Bool {
        guard data.relayHeldAfterDelete == true, !data.collection.isEmpty else { return false }
        data.relayHeldAfterDelete = nil
        PushRegistrar.held = false
        return true
    }
}
