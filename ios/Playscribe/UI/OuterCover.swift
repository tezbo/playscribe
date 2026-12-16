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
    /// game alone. A launch marker is history, not an update (bug-061).
    func outerCoverCard(_ game: CatalogGame) -> DeckCard {
        if let r = ps5Releases(game.id).first(where: { $0.ps5State == .onPS5 && $0.launch != true }) {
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
            // The plate's shade: clear in the top half, dark under the caption (CM-5: the shade belongs to the cover).
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                if let game { plate(game) }
                // One quiet mark says whose cover it is (bug-outercover-wordmark-contrast).
                BrandMark(size: 26)
            }
            .padding(24)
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
                    Text(line).font(PlayscribeFont.caption.weight(.semibold)).monospacedDigit()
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

/// Scan lab (experiment, Terry 16 Dec): where the camera capture accessory is registered.
///
/// Normal builds are untouched: the lab exists only when the app is compiled with the extra Swift condition SCAN_LAB, which no
/// configuration in ios/project.yml, no scheme and no workflow or fastlane lane defines (normal Debug = DEBUG INTERNAL, Release =
/// INTERNAL; TestFlight = Release app-store export). An isolated QA build adds it on the command line, for example
/// `xcodebuild ... OTHER_SWIFT_FLAGS='-DSCAN_LAB'`. Without SCAN_LAB the root registers both accessories exactly as #916 did, the
/// scanner registers nothing, and nothing here runs.
///
/// In a SCAN_LAB build the opt-in (`-qaScanAccessory YES`, or the lab switch in Settings, next launch) is read once, before the
/// root registers anything, and holds for the whole launch. Opted in: the root keeps only ExternalNonInteractiveAccessory, and
/// CameraCaptureAccessory is declared on the view that shows the genuine VisionKit scanner, as Apple's "Registering a camera
/// capture accessory on iPhone Duo" describes. One camera registration at most, never two. Nothing here starts, fakes or prolongs
/// a capture session.
enum OuterCoverScope {
    enum Kind: Equatable { case external, camera }
    static let qaKey = "qaScanAccessory"

    /// The raw compile condition, with or without INTERNAL: only so tests can tell a leaked SCAN_LAB from an absent one.
    static let scanLabFlagCompiled: Bool = {
        #if SCAN_LAB
        true
        #else
        false
        #endif
    }()

    /// True only in a build compiled with SCAN_LAB (and INTERNAL).
    static let labCompiled: Bool = {
        #if SCAN_LAB && INTERNAL
        true
        #else
        false
        #endif
    }()

    /// Pure, unit tested.
    static func scannerScoped(labCompiled: Bool, optIn: Bool) -> Bool { labCompiled && optIn }
    static func rootKinds(scannerScoped: Bool) -> [Kind] { scannerScoped ? [.external] : [.external, .camera] }
    /// Only the genuine scanner (never the simulator's fixed feed, which is not a capture).
    static func scannerKinds(scannerScoped: Bool, genuineScanner: Bool) -> [Kind] { scannerScoped && genuineScanner ? [.camera] : [] }

    /// SCAN_LAB builds only: the opt-in can also come from this process's environment, so a test run states it per process
    /// (xcodebuild passes `TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN=1` to the test host as `PLAYSCRIBE_SCAN_LAB_OPT_IN=1`) and two
    /// runs can never share or race on a stored value.
    /// `nonisolated` (a constant): test traits read it outside the main actor.
    nonisolated static let optInEnvironmentKey = "PLAYSCRIBE_SCAN_LAB_OPT_IN"

    /// The opt-in's inputs as they are right now (stored key, or the process environment read live with getenv), never cached.
    /// Only `atLaunch` uses it in the app, once; the tests use it to show their stimulus really changed after that read.
    static func currentOptIn() -> Bool {
        UserDefaults.standard.bool(forKey: qaKey) || getenv(optInEnvironmentKey).map { String(cString: $0) } == "1"
    }

    /// Read once per launch, the first time anything asks (the root, as it builds its accessories); never re-read, so
    /// registration never changes in a launch. A normal build reads neither the defaults key nor the environment.
    static let atLaunch: Bool = {
        guard labCompiled else { return false }
        let on = scannerScoped(labCompiled: true, optIn: currentOptIn())
        OuterCoverLog.note("scan lab build optIn=\(on ? 1 : 0): root registers \(on ? "external only" : "external + camera")")
        return on
    }()
}

private struct OuterCoverModifier: ViewModifier {
    let model: AppModel
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue

    func body(content: Content) -> some View {
        let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
        #if SCAN_LAB
        // Constant for the launch (OuterCoverScope.atLaunch), so only one branch is ever built.
        if !OuterCoverScope.rootKinds(scannerScoped: OuterCoverScope.atLaunch).contains(.camera) {
            content.sceneAccessory {
                ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                    .onAvailabilityChange { v in
                        OuterCoverLog.note("external available=\(v) mode=\(modeRaw)")
                        OuterCoverAvailability.shared.report(v)
                    }
            }
        } else {
            registerBoth(content, on: on)
        }
        #else
        // Normal builds: the production registration (#916), unchanged.
        content.sceneAccessory {
            ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { v in
                    OuterCoverLog.note("external available=\(v) mode=\(modeRaw)")
                    OuterCoverAvailability.shared.report(v)
                }
            CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { v in
                    OuterCoverLog.note("camera available=\(v) mode=\(modeRaw)")
                    OuterCoverAvailability.shared.report(v)
                }
        }
        #endif
    }

    #if SCAN_LAB
    /// Scan lab build, not opted in: the same registration as normal builds.
    private func registerBoth(_ content: Content, on: Binding<Bool>) -> some View {
        content.sceneAccessory {
            ExternalNonInteractiveAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { v in
                    OuterCoverLog.note("external available=\(v) mode=\(modeRaw)")
                    OuterCoverAvailability.shared.report(v)
                }
            CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                .onAvailabilityChange { v in
                    OuterCoverLog.note("camera available=\(v) mode=\(modeRaw)")
                    OuterCoverAvailability.shared.report(v)
                }
        }
    }
    #endif
}

#if SCAN_LAB
/// Scan lab only: the camera capture accessory declared on the view that shows the genuine scanner (OuterCoverScope). SwiftUI
/// removes the declaration with the view. Content and Off switch are the root cover's.
struct ScannerCoverAccessory: ViewModifier {
    let model: AppModel
    @AppStorage(OuterCoverMode.key) private var modeRaw = OuterCoverMode.animated.rawValue

    func body(content: Content) -> some View {
        let on = Binding.constant(modeRaw != OuterCoverMode.off.rawValue)
        if OuterCoverScope.scannerKinds(scannerScoped: OuterCoverScope.atLaunch, genuineScanner: true).contains(.camera) {
            content
                .sceneAccessory {
                    CameraCaptureAccessory(isEnabled: on) { OuterCoverView().environment(model) }
                        .onAvailabilityChange { v in
                            OuterCoverLog.note("scan camera available=\(v) mode=\(modeRaw)")
                            OuterCoverAvailability.shared.report(v)
                        }
                }
                // Only that the view carrying the declaration appeared; whether the system accepted or presents it is what
                // "scan camera available=" reports.
                .onAppear { OuterCoverLog.note("scan accessory declared: scanner view appeared") }
                .onDisappear { OuterCoverLog.note("scan scanner view gone") }
        } else {
            content
        }
    }
}
#endif
