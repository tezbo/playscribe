import SwiftUI

/// The outer display while the Duo is open (docs/cover-motion-open.md). Settings: Off, Still or Animated; on by default
/// (Terry, 8 Dec). The cover is an enhancement the system can withdraw, never a control and never tappable.
enum OuterCoverMode: String, CaseIterable, Identifiable {
    case off, still, animated
    var id: String { rawValue }
    var title: String { switch self { case .off: "Off"; case .still: "Still"; case .animated: "Animated" } }
    static let key = "outerCoverMode"
    static let seenKey = "outerCoverSeenAvailable"
    static var current: OuterCoverMode { OuterCoverMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .animated }
}

/// Whether the system has ever offered the outer display to us. Settings shows the option only after it has.
@Observable final class OuterCoverAvailability {
    static let shared = OuterCoverAvailability()
    var available = false
    /// QA only (`-qaRoute settings/outer`): lead Settings with the row so a still of the top of the form shows it.
    var leadsSettings = false
    #if targetEnvironment(simulator)
    // The simulator never says whether the Duo's outer display is offered, so Settings always shows the row there: design and
    // QA stills (screen diffs, harness stills) can see it. A device shows it only once the system has offered the display.
    var seen = true
    #else
    var seen = UserDefaults.standard.bool(forKey: OuterCoverMode.seenKey)
    #endif
    func report(_ value: Bool) {
        available = value
        if value && !seen { seen = true; UserDefaults.standard.set(true, forKey: OuterCoverMode.seenKey) }
    }
}

struct OuterCoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue

    private var game: CatalogGame? {
        if let id = model.nav.gameID ?? model.nav.lastGameID, let g = model.game(id) { return g }
        return model.featuredGame
    }

    var body: some View {
        // OC-5: Reduce Motion and Low Power Mode always give the still.
        let animate = modeRaw == OuterCoverMode.animated.rawValue && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        ZStack(alignment: .bottomLeading) {
            ArtView(asset: game?.coverAsset ?? game?.heroAsset, game: game, drift: animate, tonesStatusBar: false)
                .id(game?.id)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            // One quiet mark says whose cover it is; the game's own title is the art's (Iris, bug-outercover-wordmark-contrast: the
            // wordmark read dark on the scrim, and a second brand name competed with the art. HIG Branding: defer to content).
            BrandMark(size: 26)
                .padding(24)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Registers the outer-display cover. Both accessory kinds show the same cover; the system decides which, if either, is
    /// available (OC-1). Off switches the accessory off.
    @ViewBuilder func outerDisplayCover(model: AppModel) -> some View {
        modifier(OuterCoverModifier(model: model))
    }
}

private struct OuterCoverModifier: ViewModifier {
    let model: AppModel
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue

    func body(content: Content) -> some View {
        let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
        content.sceneAccessory {
            ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { OuterCoverAvailability.shared.report($0) }
            CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { OuterCoverAvailability.shared.report($0) }
        }
    }
}
