import SafariServices
import SwiftUI

/// s-07-in-app-browser (Iris, 29 Nov): the system web view controller. Its toolbar carries Done and "Open in Safari" (the
/// default-browser button, AC 2), with the system tint, so the app adds no chrome of its own.
/// Closed: full screen. Open: the system form sheet. Book and Tabletop never show it: links there go to Safari.
struct InAppBrowserSheet: UIViewControllerRepresentable {
    let url: URL
    /// Done was tapped: the model clears the page, which closes the sheet or cover.
    var onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .done
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: SFSafariViewController, context: Context) { context.coordinator.onDone = onDone }

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        var onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { onDone() }
    }
}

/// Where the in-app browser shows in each pose; nil hands the link to Safari.
enum InAppBrowserPlacement: Equatable {
    case fullScreen, formSheet

    static func of(_ pose: Pose) -> InAppBrowserPlacement? {
        switch pose {
        case .closed: .fullScreen
        case .flat: .formSheet
        // Book: no system presentation stays clear of the hinge's reserved region (see InAppBrowser).
        case .book, .tabletop: nil
        }
    }
}
