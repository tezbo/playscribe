import Foundation

/// s-07-in-app-browser (Terry, 14 Nov; design Iris, 29 Nov): news and link rows open in the in-app browser, which has a button
/// to open the page in Safari. Closed full screen, Open the system form sheet. Book and Tabletop hand links to Safari: in
/// Book no system presentation stays clear of the hinge (the form sheet ran 12 pt into it, #694; a sheet fitted to the left
/// page was cut and still crossed it, f8c8c24; an embedded web view draws nothing, 43ae0a4).
enum InAppBrowser {
    /// On in every build since Iris's design sign (the #694 switch is gone).
    static let isOn = true

    /// Whether `url` opens in the in-app browser in `pose`; otherwise it goes to the system as before.
    /// Only web pages: mail, phone, App Store and other schemes keep their own apps. Tabletop hands links to Safari (Iris):
    /// the browser's own controls would sit above the fold (CLAUDE.md: nothing tappable above it). Book too (see above).
    static func opens(_ url: URL, pose: Pose, on: Bool = isOn) -> Bool {
        guard on, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              !(url.host() ?? "").isEmpty else { return false }
        return InAppBrowserPlacement.of(pose) != nil
    }
}

/// The page shown in the in-app browser sheet.
struct BrowserPage: Identifiable, Equatable {
    let url: URL
    var id: String { url.absoluteString }
}
