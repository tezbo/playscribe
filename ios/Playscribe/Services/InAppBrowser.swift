import Foundation

/// s-07-in-app-browser (Terry, 14 Nov; Iris, 29 Nov): news and link rows open in the system web view inside the app, with its own
/// Done and "Open in Safari" buttons. Closed shows it full screen and Open as a form sheet. Book and Tabletop hand the page to the
/// default browser: in Book a full-screen page would put its top bar across the hinge, and in Tabletop its controls would sit
/// above the fold (CLAUDE.md: nothing tappable above it).
enum InAppBrowser {
    /// Whether `url` opens in the app in `pose`; otherwise it goes to the system as before.
    /// Only web pages: mail, phone, App Store and other schemes keep their own apps.
    static func opens(_ url: URL, pose: Pose) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              !(url.host() ?? "").isEmpty else { return false }
        return pose == .closed || pose == .flat
    }
}

/// The page shown in the in-app browser: full screen in Closed, a form sheet in Open.
struct BrowserPage: Identifiable, Equatable {
    let url: URL
    var fullScreen = false
    var id: String { url.absoluteString }
}
