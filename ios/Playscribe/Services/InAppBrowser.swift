import Foundation

/// s-07-in-app-browser (Terry, 14 Nov): news and link rows open in an in-app sheet, with a way to open the page in the default
/// browser. This is the plumbing only. It stays off in every build until Iris signs the design, and then the switch is removed.
/// Until then it is reachable on internal builds with the launch argument `-inAppBrowser YES` (or `-qaRoute browser`).
enum InAppBrowser {
    static let key = "inAppBrowser"

    /// Off by default, and never on in a TestFlight or App Store build while the design is unsigned.
    static var isOn: Bool {
        #if INTERNAL
        return isOn(internalTools: BuildChannel.showsInternalTools, flag: UserDefaults.standard.bool(forKey: key))
        #else
        return false
        #endif
    }

    static func isOn(internalTools: Bool, flag: Bool) -> Bool { internalTools && flag }

    /// Whether `url` opens in the in-app sheet in `pose`; otherwise it goes to the system as before.
    /// Only web pages: mail, phone, App Store and other schemes keep their own apps. Tabletop keeps the system browser for
    /// now, because the sheet's own controls would sit above the fold (CLAUDE.md: nothing tappable above it). Iris's design
    /// decides Tabletop.
    static func opens(_ url: URL, pose: Pose, on: Bool = isOn) -> Bool {
        guard on, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              !(url.host() ?? "").isEmpty else { return false }
        return pose != .tabletop
    }
}

/// The page shown in the in-app browser sheet.
struct BrowserPage: Identifiable, Equatable {
    let url: URL
    var id: String { url.absoluteString }
}
