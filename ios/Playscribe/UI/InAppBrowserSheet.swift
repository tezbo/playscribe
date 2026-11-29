import SafariServices
import SwiftUI

/// s-07-in-app-browser (Iris, 29 Nov): the system web view controller. Its toolbar carries Done and "Open in Safari" (the
/// default-browser button, AC 2), with the system tint, so the app adds no chrome of its own.
/// Closed: full screen. Open: the system form sheet. Book: the same sheet, sized to the left page clear of the hinge.
/// Tabletop never shows it: links there go to Safari (`InAppBrowser.opens`).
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

/// Where the in-app browser shows in each pose (Iris, 29 Nov).
enum InAppBrowserPlacement: Equatable {
    case fullScreen, formSheet, leftPage

    static func of(_ pose: Pose) -> InAppBrowserPlacement? {
        switch pose {
        case .closed: .fullScreen
        case .flat: .formSheet
        case .book: .leftPage
        case .tabletop: nil
        }
    }

    /// Book: the sheet's frame on the left page, in container coordinates: 8 pt in from the leading edge and 8 pt clear of the
    /// division's reserved region (Quinn on #694: the default form sheet ran from x 8 to 467, 12 pt into 455 to 495).
    /// The system web view only draws when presented (embedded in a panel it stayed blank, 43ae0a4), so Book keeps a real
    /// sheet and sizes it to this width.
    static let clearance: CGFloat = 8
    static func leftPageFrame(container: CGSize, division: CGRect) -> CGRect {
        let minX = clearance, maxX = division.minX - clearance
        return CGRect(x: minX, y: 0, width: max(0, maxX - minX), height: container.height)
    }
}
