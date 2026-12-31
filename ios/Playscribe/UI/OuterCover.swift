import AVFoundation
import OSLog
import SwiftUI

/// Diagnostics for the outer cover (bug: Animated black at 130 degrees on CI, 15 Dec): availability per accessory kind and when the
/// cover view appears. Read with `log stream --predicate 'category == "outer-cover"'`.
enum OuterCoverLog {
    nonisolated static func note(_ text: String) {
        Logger(subsystem: "co.codeconnectors.playscribe", category: "outer-cover").notice("\(text, privacy: .public)")
    }
}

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
    /// QA `settings/outer/on/test`: the Outer cover test section leads Settings (AX5 stills).
    var testLeadsSettings = false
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

/// What the outer cover does now. Pure, so the rules are unit tested (OC-3, Scene 2 of the Duo front cover mock-up).
enum OuterCoverMotion: Equatable {
    case still
    /// The game's official trailer loop, muted (the Closed cover's Trailer loop, TrailerLoop.swift).
    case loop(URL)

    /// Terry, 15 Dec: Animated plays the loop when the motion and Autoplay videos settings allow it, with a still fallback.
    /// Reduce Motion and Low Power Mode always give the still (OC-3); Autoplay off stops the video (CM-1); a game with no https
    /// loop shows the still. Nil: the cover is off.
    static func resolve(mode: OuterCoverMode, reduceMotion: Bool, lowPower: Bool, autoplay: Bool, loop: URL?) -> OuterCoverMotion? {
        switch mode {
        case .off: return nil
        case .still: return .still
        case .animated:
            guard !reduceMotion, !lowPower, autoplay, let loop, loop.scheme?.lowercased() == "https" else { return .still }
            return .loop(loop)
        }
    }
}

extension AppModel {
    /// The outer cover's caption card for a game: its newest update live on PS5 (the plate the Closed cover shows), else the
    /// game alone. A launch marker is history, not an update (bug-061), and nor is a likely row 30+ days old (mf-03, as the deck).
    func outerCoverCard(_ game: CatalogGame) -> DeckCard {
        if let r = ps5Releases(game.id).first(where: { $0.ps5State == .onPS5 && $0.launch != true && $0.staleLikely() == nil }) {
            return DeckCard(game: game, release: r, unread: false, date: r.ps5Date)
        }
        return DeckCard(game: game, release: nil, unread: false, date: nil)
    }
}

struct OuterCoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue
    @AppStorage(YouTubeController.autoplayKey) private var autoplay = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// Where the plate (caption and mark) starts and the page's height, in points, for the shade.
    @State private var plateTop: CGFloat = 0
    @State private var pageHeight: CGFloat = 0

    /// The Closed cover's plate-following shade (FrontCoverPage.fadeStops with followPlate): 88 percent at the plate's top edge,
    /// eased in over 96 pt above it, solid at the foot. Before the first layout, the Closed cover's standard shade.
    static func shadeStops(plateTop: CGFloat, pageHeight: CGFloat) -> [(opacity: Double, location: Double)] {
        guard pageHeight > 0, plateTop > 0 else { return FrontCoverPage.fadeStops(accessibility: false, plateTop: nil) }
        return FrontCoverPage.fadeStops(accessibility: false, plateTop: Double(plateTop / pageHeight), followPlate: true,
                                        pageHeight: Double(pageHeight))
    }

    private var game: CatalogGame? {
        if let id = model.nav.gameID ?? model.nav.lastGameID, let g = model.game(id) { return g }
        return model.featuredGame
    }

    /// Scene 2's loop source and requested range (TrailerLoopRule.outerLoop): never the Closed cover's settings.
    private var outerLoop: (url: URL, requested: ClosedRange<Double>?)? { game.flatMap { TrailerLoopRule.outerLoop(for: $0) } }

    private var motion: OuterCoverMotion {
        let loop = outerLoop?.url
        return OuterCoverMotion.resolve(mode: OuterCoverMode(rawValue: modeRaw) ?? .animated, reduceMotion: reduceMotion,
                                        lowPower: lowPower, autoplay: autoplay, loop: loop) ?? .still
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if case .loop(let url) = motion {
                    // CM-2: the still art is the first frame; the loop fades in over it once it plays, and the art stays if it fails.
                    TrailerLoopCoverArt(url: url, bounded: .some(outerLoop?.requested)) { art }
                } else {
                    art
                }
            }
            .id(game?.id)
            // The plate's shade (CM-5), Iris on #1029: the Closed cover's bright-art scrim (#514), bottom-weighted and following the
            // plate, so a key-art logo under the caption never competes with it (Still), and the same floor under a trailer frame.
            LinearGradient(stops: OuterCoverView.shadeStops(plateTop: plateTop, pageHeight: pageHeight)
                                .map { .init(color: PlayscribeColor.ink950.opacity($0.opacity), location: $0.location) },
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                if let game { plate(game) }
                // One quiet mark says whose cover it is (bug-outercover-wordmark-contrast).
                BrandMark(size: 26)
            }
            .padding(24)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("outerCover")).minY } action: { y in
                if abs(y - plateTop) > 0.5 { plateTop = y }
            }
        }
        .coordinateSpace(.named("outerCover"))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
            if abs(h - pageHeight) > 0.5 { pageHeight = h }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onAppear {
            let kind = if case .loop = motion { "loop" } else { "still" }
            OuterCoverLog.note("cover appear motion=\(kind) game=\(game?.id ?? "none")")
            OuterCoverAvailability.shared.drew()
        }
        .onDisappear { OuterCoverLog.note("cover disappear") }
    }

    private var art: some View {
        ArtView(asset: game?.coverAsset ?? game?.heroAsset, game: game, tonesStatusBar: false)
    }

    /// Scene 2's caption: the Closed cover's plate (patch name, game and day, "Out on PS5" and the PS5 version). A game with no
    /// PS5 update shows its name and its PS5 date line ("Out 26 May 2026", never "Released" for a future day, GR-5).
    /// OC-7: a game name, PS5 facts and art only; never notes, wishlist state or alerts.
    @ViewBuilder private func plate(_ game: CatalogGame) -> some View {
        let card = model.outerCoverCard(game)
        if card.release != nil {
            FrontCoverPlate(card: card)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(game.name.gluingTrailingNumeral)
                    .font(PlayscribeFont.title).foregroundStyle(PlayscribeColor.onDarkText)
                    .fixedSize(horizontal: false, vertical: true)
                if let line = game.ps5DateLine {
                    DateText(line).font(PlayscribeFont.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(PlayscribeColor.onDarkText)
                        .padding(.horizontal, 8).padding(.vertical, 3).frame(minHeight: 24)
                        .background { Color.clear.artLabel(in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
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
        // t-081: the build outside players get has no cover at all.
        if !OuterCoverBuild.enabled {
            content
        // Constant for the launch (OuterCoverScope.scannerScoped), so only one branch is ever built.
        } else if OuterCoverScope.rootKinds(scannerScoped: OuterCoverScope.scannerScoped).contains(.camera) {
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
            .overlay(alignment: .bottomTrailing) { ReadingCameraHost(model: model) }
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

    /// The beta's "Outer cover test" Settings section: where the reading camera can run, and on the simulator too so CI stills can
    /// show it for design review (there the switch does nothing: the simulator is never scoped and has no camera).
    static var showsReadingSection: Bool { OuterCoverBuild.enabled && showsReadingSectionBase }
    private static let showsReadingSectionBase: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        scannerScoped
        #endif
    }()

    /// TestFlight ("sandboxReceipt") and development builds (no receipt), never the App Store ("receipt"): the same channels as
    /// the Outer display check (BuildChannel.showsOuterCoverCheck).
    static func scannerScoped(receiptName: String?) -> Bool { BuildChannel.showsCrashTest(receiptName: receiptName) }
    static func rootKinds(scannerScoped: Bool) -> [Kind] { scannerScoped ? [.external] : [.external, .camera] }
    /// Only the genuine scanner, never the simulated scan's fixed feed, which is not a capture.
    /// With the beta's reading camera on, the reading preview carries the camera kind instead (one declaration at most).
    static func scannerKinds(scannerScoped: Bool, genuineScanner: Bool, readingCamera: Bool = false) -> [Kind] {
        scannerScoped && genuineScanner && !readingCamera ? [.camera] : []
    }
    static func readingKinds(scannerScoped: Bool, readingCamera: Bool) -> [Kind] {
        ReadingCamera.active(scannerScoped: scannerScoped, switchOn: readingCamera) ? [.camera] : []
    }
}

/// The camera capture accessory declared on the view that shows the genuine scanner (OuterCoverScope). SwiftUI removes the
/// declaration with the view. Content and the Off switch are the root cover's.
struct ScannerCoverAccessory: ViewModifier {
    let model: AppModel
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue
    @AppStorage(ReadingCamera.key) private var readingCamera = false

    @ViewBuilder func body(content: Content) -> some View {
        if OuterCoverBuild.enabled, OuterCoverScope.scannerKinds(scannerScoped: OuterCoverScope.scannerScoped, genuineScanner: true,
                                        readingCamera: readingCamera).contains(.camera) {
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

/// TestFlight beta only (Terry 18 Dec: "Let's fake it for the beta and keep thinking about the right way to go about it prior to
/// App Store release"). With the Settings switch "Keep the outer cover on while reading" on, a small live camera preview sits in
/// the inner display's corner while the app is active, and the camera capture accessory is declared on it, so a real Duo can show
/// the outer cover while the player reads. The camera light is on while it runs; nothing is recorded or kept. Never in App Store
/// builds or on the simulator (OuterCoverScope.scannerScoped), and off until the tester turns it on. Must be replaced before any
/// App Store submission (s-08-outer-cover-drop-camera-route).
enum ReadingCamera {
    static let key = "outerCoverReadingCamera"
    /// Terry 18 Dec: "Try to hide the camera preview". Off (default): the preview is 2 pt and nearly transparent. iPhone may
    /// refuse the outer display without visible capture UI; then this switch shows the 44 pt preview without a new build.
    static let visibleKey = "outerCoverReadingCameraVisible"
    static func side(visible: Bool) -> CGFloat { visible ? 44 : 2 }
    static func opacity(visible: Bool) -> Double { visible ? 1 : 0.02 }
    static func active(scannerScoped: Bool, switchOn: Bool) -> Bool { scannerScoped && switchOn }
}

/// The preview's capture session, run off the main thread. Video input only, no outputs: frames are shown, never kept.
nonisolated final class ReadingCameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "co.codeconnectors.playscribe.reading-camera")
    private var configured = false

    func start() {
        queue.async { [self] in
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: break
            case .notDetermined:
                // First switch-on: start once iPhone's own prompt is answered, so no off-and-on is needed (Quinn, #1029).
                AVCaptureDevice.requestAccess(for: .video) { [self] granted in if granted { start() } }
                return
            default:
                OuterCoverLog.note("reading camera: no camera permission"); return
            }
            if !configured { configure() }
            if !session.isRunning { session.startRunning() }
            OuterCoverLog.note("reading camera running=\(session.isRunning)")
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning(); OuterCoverLog.note("reading camera stopped") }
        }
    }

    private func configure() {
        configured = true
        session.beginConfiguration()
        session.sessionPreset = .low
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        } else {
            OuterCoverLog.note("reading camera: no camera input")
        }
        session.commitConfiguration()
    }
}

private struct ReadingCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// The reading camera's preview, in the corner of every screen while the switch is on. Not a control: it takes no touches.
private struct ReadingCameraHost: View {
    let model: AppModel
    @AppStorage(ReadingCamera.key) private var switchOn = false
    @AppStorage(ReadingCamera.visibleKey) private var visible = false
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue
    @Environment(\.scenePhase) private var phase
    @State private var camera = ReadingCameraSession()

    var body: some View {
        if OuterCoverScope.readingKinds(scannerScoped: OuterCoverScope.scannerScoped, readingCamera: switchOn).contains(.camera) {
            let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
            ReadingCameraPreview(session: camera.session)
                .frame(width: ReadingCamera.side(visible: visible), height: ReadingCamera.side(visible: visible))
                .clipShape(RoundedRectangle(cornerRadius: visible ? 10 : 1, style: .continuous))
                .overlay {
                    if visible { RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.white.opacity(0.7), lineWidth: 1) }
                }
                .opacity(ReadingCamera.opacity(visible: visible))
                .padding(visible ? 12 : 0)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Camera on for the outer cover, beta test")
                .sceneAccessory {
                    CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                        .onAvailabilityChange { OuterCoverAvailability.shared.report(.camera, $0) }
                }
                .onAppear { camera.start() }
                .onDisappear { camera.stop() }
                .onChange(of: phase) { _, p in if p == .active { camera.start() } else { camera.stop() } }
        }
    }
}
