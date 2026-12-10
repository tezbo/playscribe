import SwiftUI
import UIKit
@testable import Playscribe

/// Host one SwiftUI view (a sheet or panel's content, such as SettingsView) at a pose's size, Dynamic Type and optional extra
/// height, so a screen the app presents as a system sheet can be captured and checked headlessly. Advisory, like every harness
/// still: no system chrome, no real sheet, no hinge (docs/fold-harness.md).
extension FoldHost {
    /// `heightScale` > 1 hosts the view in a window taller than the pose, to see more of a scrolling screen (HARNESS_TALL).
    static func renderView<V: View>(_ content: V, pose: HarnessPose, type: UIContentSizeCategory = .large,
                                    model: AppModel = demoModel(), heightScale: CGFloat = 1,
                                    settle: Duration = .milliseconds(1500)) async -> Rendered? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        NSTimeZone.default = TimeZone(identifier: "Australia/Sydney") ?? .current
        var tall = pose
        if heightScale > 1 { tall.container.height *= heightScale }
        let root = content
            .environment(model)
            .environment(\.injectedRegions, tall.regions)
            .environment(\.railWidth, 0)
            .font(PlayscribeFont.body)
            .tint(PlayscribeRole.action)
            .foregroundStyle(PlayscribeRole.textPrimary)
            .background(Color.ink0)
            .modifier(HarnessStableMotion())
        let hc = UIHostingController(rootView: root)
        // G-11: the app follows the phone now (no Info.plist Dark), so the harness pins its own scheme on the hosting
        // controller, which AppAppearance.apply (windows only) never touches. Dark by default so main and the PR compare
        // like for like; HARNESS_APPEARANCE=light renders the light matrix. Same root styles as PlayscribeApp.
        hc.overrideUserInterfaceStyle = HarnessAppearance.style
        hc.traitOverrides.horizontalSizeClass = tall.compactWidth ? .compact : .regular
        hc.traitOverrides.verticalSizeClass = tall.windowSize.height > 500 ? .regular : .compact
        hc.traitOverrides.preferredContentSizeCategory = type
        let window = UIWindow(windowScene: scene)
        let screen = scene.screen.bounds.size
        let shell = UIViewController()
        shell.view.clipsToBounds = false
        shell.addChild(hc)
        shell.view.addSubview(hc.view)
        hc.view.frame = CGRect(origin: .zero, size: tall.windowSize)
        hc.didMove(toParent: shell)
        let side = min(200, screen.width / 3, screen.height / 3)
        window.frame = CGRect(x: (screen.width - side) / 2, y: (screen.height - side) / 2, width: side, height: side)
        window.rootViewController = shell
        window.isHidden = false
        window.layoutIfNeeded()
        hc.view.layoutIfNeeded()
        let inherited = hc.view.safeAreaInsets
        let t = tall.safeArea
        hc.additionalSafeAreaInsets = UIEdgeInsets(top: t.top - inherited.top, left: t.left - inherited.left,
                                                   bottom: t.bottom - inherited.bottom, right: t.right - inherited.right)
        let start = ContinuousClock.now
        while ContinuousClock.now - start < settle {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(150))
        }
        // A navigation bar in Closed is drawn down the trailing camera strip (a vertical bar pocket, 88 pt), as the tab bar is in
        // FoldHost.render: the bar supplies the trailing inset there. Added to the pose's 84 pt it made 172, and Settings at AX5
        // drew in a 254 pt column where the Duo shows about 350 (bug-harness-settings-narrow-column, harness run 48465022719:
        // safe right 84 on the navigation controller, 172 on its root page). So when a descendant's trailing safe area runs
        // past the pose's by a bar's width, drop the pose's trailing inset and lay out again.
        if t.right >= 80, Self.deepestTrailingInset(hc.view) >= t.right + 40 {
            hc.additionalSafeAreaInsets.right -= t.right
            let again = ContinuousClock.now
            while ContinuousClock.now - again < settle {
                window.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        var r = Rendered(pose: tall, livePose: tall.expected, frames: [], named: [:], window: window, controller: hc)
        r.viewSize = hc.view.bounds.size
        r.appliedInsets = hc.view.safeAreaInsets
        r.inheritedInsets = inherited
        return r
    }

    /// The largest trailing safe-area inset of any view under `view`, to 12 levels.
    static func deepestTrailingInset(_ view: UIView, depth: Int = 0) -> CGFloat {
        guard depth < 12 else { return view.safeAreaInsets.right }
        return view.subviews.reduce(view.safeAreaInsets.right) { max($0, deepestTrailingInset($1, depth: depth + 1)) }
    }
}
