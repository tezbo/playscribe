import SafariServices
import SwiftUI

/// s-07-in-app-browser (Iris, 29 Nov): the system web view controller. Its toolbar carries Done and "Open in Safari" (the
/// default-browser button, AC 2), with the system tint, so the app adds no chrome of its own.
/// Closed: full screen. Open: the system form sheet. Book: `BookBrowserPanel`, on the left page clear of the hinge.
/// Tabletop never shows it: links there go to Safari (`InAppBrowser.opens`).
struct InAppBrowserSheet: UIViewControllerRepresentable {
    let url: URL
    /// Done was tapped. A sheet or cover closes itself; the Book panel is not presented, so the model closes it.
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

    /// Book: the left page's panel, in container coordinates: 8 pt in from the leading edge and 8 pt clear of the division's
    /// reserved region (Quinn on #694: the system form sheet ran from x 8 to 467, 12 pt into the region at 455 to 495).
    static let clearance: CGFloat = 8
    static func leftPageFrame(container: CGSize, division: CGRect) -> CGRect {
        let minX = clearance, maxX = division.minX - clearance
        return CGRect(x: minX, y: 0, width: max(0, maxX - minX), height: container.height)
    }
}

/// Book: the browser as a panel on the left page, over a dimmed ground, so it reads as the system sheet (rounded card,
/// dimming) without crossing the hinge. The dimmed ground takes no touches: nothing tappable sits in the reserved region.
struct BookBrowserPanel: View {
    @Environment(AppModel.self) private var model
    var duo: DuoContext
    var fold: CGRect

    var body: some View {
        if let page = model.browserPage {
            let frame = InAppBrowserPlacement.leftPageFrame(container: duo.size, division: fold)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.4).ignoresSafeArea().allowsHitTesting(false)
                InAppBrowserSheet(url: page.url) { model.browserPage = nil }
                    .frame(width: frame.width, height: frame.height)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .offset(x: frame.minX)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityIdentifier("inAppBrowser")
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .transition(.move(edge: .leading))
            .zIndex(6)
        }
    }
}
