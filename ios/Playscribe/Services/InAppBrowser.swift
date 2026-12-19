import Foundation

/// s-07-in-app-browser (Terry, 14 Nov; Iris, 29 Nov): news and link rows open in the system web view inside the app, with its own
/// Done and "Open in Safari" buttons. Closed and Open show it full screen (bug-187: Open's form sheet closed on a tap beside it and lost the reader's place). Book and Tabletop hand the page to the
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

    /// Whether a page already open stays in the app when the device moves to `pose` (V-3a). Only Tabletop takes it away,
    /// because its controls would sit above the fold (G-4). Book keeps it full screen, as Safari's own chrome spans Book: the
    /// system web view never tells the app where the reader went, so a handoff would throw them back to the first page.
    static func keepsOpenPage(in pose: Pose) -> Bool { pose != .tabletop }
}

/// The page shown in the in-app browser, full screen in every pose that keeps it (bug-187).
struct BrowserPage: Identifiable, Equatable {
    let url: URL
    var id: String { url.absoluteString }
}
