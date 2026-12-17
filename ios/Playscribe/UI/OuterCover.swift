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
        if value && !seen { seen = true }
        // Remembered even where `seen` starts on (the simulator), so the check's "Ever offered" tells the truth everywhere.
        if value { UserDefaults.standard.set(true, forKey: OuterCoverMode.seenKey) }
    }

    // bug-159 (Terry's real Duo, beta 4: the open cover shows nothing outside). What the outer display check in Settings reads,
    // so a look at a TestFlight build names the cause. nil: that accessory has not reported since launch.
    var camera: Bool?
    var external: Bool?
    var lastChange: Date?
    /// Times the cover's content appeared since launch, and when it last did.
    var drawCount = 0
    var lastDrawn: Date?
    /// The scene accessories were registered (the root view's modifier ran) since launch.
    var registered = false

    enum Accessory: String { case camera, external }
    func report(_ kind: Accessory, _ value: Bool) {
        switch kind { case .camera: camera = value; case .external: external = value }
        lastChange = .now
        report((camera ?? false) || (external ?? false))
    }
    func drew() { drawCount += 1; lastDrawn = .now }

    /// Whether the system has ever offered the outer display on this device (persisted; the simulator's `seen` is forced on).
    static var everOffered: Bool { UserDefaults.standard.bool(forKey: OuterCoverMode.seenKey) }

    /// The check's one-line answer, from what the system reported (bug-159). Cause A: never offered. B: offered, nothing drew.
    /// C: offered and drawn, so the content exists and the system is not showing it.
    static func verdict(mode: OuterCoverMode, registered: Bool, camera: Bool?, external: Bool?, everOffered: Bool,
                        drawCount: Int) -> String {
        let now = (camera ?? false) || (external ?? false)
        if mode == .off { return "Outer display is set to Off, so Playscribe asks for nothing." }
        if !registered { return "The cover was never registered with iPhone in this launch." }
        if now && drawCount == 0 { return "Cause B: iPhone offers the outer display, but the cover has not drawn." }
        if now { return "Cause C: iPhone offers the outer display and the cover drew. If the outer screen is blank, iPhone is not showing it." }
        if everOffered { return "Offered before on this iPhone, not now. Open the Duo with Playscribe in front and look again." }
        if camera == nil && external == nil { return "Cause A: iPhone has not answered yet. Open the Duo with Playscribe in front and look again." }
        return "Cause A: iPhone has never offered the outer display to Playscribe, so nothing can show there."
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
        .onAppear { OuterCoverAvailability.shared.drew() }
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

    @ViewBuilder func body(content: Content) -> some View {
        let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
        // Constant for the launch (OuterCoverScope.scannerScoped), so only one branch is ever built.
        if OuterCoverScope.rootKinds(scannerScoped: OuterCoverScope.scannerScoped).contains(.camera) {
            content.sceneAccessory {
                ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                    .onAvailabilityChange { OuterCoverAvailability.shared.report(.external, $0) }
                CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                    .onAvailabilityChange { OuterCoverAvailability.shared.report(.camera, $0) }
            }
            .onAppear { OuterCoverAvailability.shared.registered = true }
        } else {
            content.sceneAccessory {
                ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                    .onAvailabilityChange { OuterCoverAvailability.shared.report(.external, $0) }
            }
            .onAppear { OuterCoverAvailability.shared.registered = true }
        }
    }
}

/// Where the camera capture accessory is declared (bug-159; Terry 17 Dec, "Yes, TestFlight only").
///
/// A real iPhone Duo offers CameraCaptureAccessory only while the app shows a live capture on the inner display, so the root
/// registration (#916) never draws on a device while the player reads. On a TestFlight or development device build the camera
/// accessory is instead declared on Scan with camera's live VisionKit scanner, where a genuine capture runs for its own purpose;
/// the root keeps only ExternalNonInteractiveAccessory, so there is one camera declaration at most. The App Store and the
/// simulator keep #916's root registration unchanged (the simulator's scan is a fixed feed, not a capture). Nothing here starts,
/// fakes or prolongs a capture session.
enum OuterCoverScope {
    enum Kind: Equatable { case external, camera }

    /// Read once per launch, so the registration never changes while the app runs.
    static let scannerScoped: Bool = {
        #if targetEnvironment(simulator)
        false
        #else
        scannerScoped(receiptName: Bundle.main.appStoreReceiptURL?.lastPathComponent)
        #endif
    }()

    /// TestFlight ("sandboxReceipt") and development builds (no receipt), never the App Store ("receipt"): the same channels as
    /// the Outer display check (BuildChannel.showsOuterCoverCheck).
    static func scannerScoped(receiptName: String?) -> Bool { BuildChannel.showsCrashTest(receiptName: receiptName) }
    static func rootKinds(scannerScoped: Bool) -> [Kind] { scannerScoped ? [.external] : [.external, .camera] }
    /// Only the genuine scanner, never the simulated scan's fixed feed, which is not a capture.
    static func scannerKinds(scannerScoped: Bool, genuineScanner: Bool) -> [Kind] {
        scannerScoped && genuineScanner ? [.camera] : []
    }
}

/// The camera capture accessory declared on the view that shows the genuine scanner (OuterCoverScope). SwiftUI removes the
/// declaration with the view. Content and the Off switch are the root cover's.
struct ScannerCoverAccessory: ViewModifier {
    let model: AppModel
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue

    @ViewBuilder func body(content: Content) -> some View {
        if OuterCoverScope.scannerKinds(scannerScoped: OuterCoverScope.scannerScoped, genuineScanner: true).contains(.camera) {
            let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
            content.sceneAccessory {
                CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                    .onAvailabilityChange { OuterCoverAvailability.shared.report(.camera, $0) }
            }
        } else {
            content
        }
    }
}
