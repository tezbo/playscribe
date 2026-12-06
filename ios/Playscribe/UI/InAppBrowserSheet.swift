import SafariServices
import SwiftUI

/// s-07-in-app-browser: the system web view controller in a sheet. Its toolbar already carries Done and "Open in Safari"
/// (the default-browser button, AC 2), so the app adds no chrome of its own. Shown only while `InAppBrowser.isOn`.
struct InAppBrowserSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .done
        vc.preferredControlTintColor = UIColor(PlayscribeRole.action)
        return vc
    }

    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}
