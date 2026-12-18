import AVFoundation
import SwiftUI
import UIKit

// 6a, s-06-cover-trailer-loop: the Closed front cover's third motion mode. The game's official trailer loops, muted, behind the
// cover's shade, plate and lockup (CM-5: the shade belongs to the cover, so the caption keeps its contrast over any frame).
// Rights (12 Nov, restated on the card): the publisher's own mp4 plays from its source through AVPlayerLooper. Nothing is
// downloaded, re-hosted, trimmed, re-encoded or cached beyond the player's own buffer.

/// When the cover plays the loop, and what it shows instead. Pure, so the rules are unit tested.
enum TrailerLoopRule {
    /// The loop plays only when the person chose it, Reduce Motion is off, Autoplay videos is on (CM-1), the game has an
    /// official loop, Low Power Mode is off, and the source is https. Anything else shows Key-art motion, which keeps its own
    /// fallback to Still.
    static func plays(stored: CoverMotion, reduceMotion: Bool, autoplay: Bool, loop: URL?, lowPower: Bool) -> Bool {
        guard stored.resolved(reduceMotion: reduceMotion, autoplay: autoplay) == .trailer, !lowPower,
              let loop, loop.scheme?.lowercased() == "https" else { return false }
        return true
    }

    /// The loop URL for a game: the feed's `coverLoop`, or, in internal builds only, `-qaCoverLoop <https url>` for the first
    /// game on the cover (QA stills and the network log, before the feed carries one).
    /// Settings offers Trailer loop only when some game has a loop to play (Iris, #584: an option that does nothing is a
    /// promise the app cannot keep). Internal QA launches with `-qaCoverLoop` count.
    static func available(in games: some Sequence<CatalogGame>) -> Bool {
        #if INTERNAL
        if UserDefaults.standard.string(forKey: "qaCoverLoop") != nil { return true }
        #endif
        return games.contains { $0.coverLoop.flatMap(URL.init(string:))?.scheme?.lowercased() == "https" }
    }

    /// Where the video sits in the cover: aspect fill, centred across, and placed so the video's upper third lands on the
    /// cover's upper third (Iris, #584: crop toward the top, where faces and logos sit), never leaving an edge showing.
    static func frame(video: CGSize, in cover: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0, cover.width > 0, cover.height > 0 else { return CGRect(origin: .zero, size: cover) }
        let scale = max(cover.width / video.width, cover.height / video.height)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        return CGRect(x: (cover.width - size.width) / 2, y: (cover.height - size.height) / 3, width: size.width, height: size.height)
    }

    /// The open-pose outer cover's loop for a game (Scene 2): `-qaCoverLoop` (with `-qaCoverLoopRange <start>-<end>`) in internal
    /// builds, else the game's `outerLoop`, else its `coverLoop` with no range (the spec default applies, LoopRange).
    static func outerLoop(for game: CatalogGame) -> (url: URL, requested: ClosedRange<Double>?)? {
        #if INTERNAL
        if let qa = UserDefaults.standard.string(forKey: "qaCoverLoop"), let u = URL(string: qa) {
            return (u, UserDefaults.standard.string(forKey: "qaCoverLoopRange").flatMap(LoopRange.parse))
        }
        #endif
        if let o = game.outerLoop, let u = URL(string: o.url), u.scheme?.lowercased() == "https" {
            return (u, LoopRange.requested(start: o.startSec, end: o.endSec))
        }
        if let s = game.coverLoop, let u = URL(string: s), u.scheme?.lowercased() == "https" { return (u, nil) }
        return nil
    }

    static func url(for game: CatalogGame, lead: Bool) -> URL? {
        #if INTERNAL
        if lead, let qa = UserDefaults.standard.string(forKey: "qaCoverLoop"), let u = URL(string: qa) { return u }
        #endif
        return game.coverLoop.flatMap(URL.init(string:))
    }
}

/// Which part of the trailer a bounded loop plays (Scene 2 outer cover only; the Closed cover always loops the whole item).
/// docs/cover-motion.md: `startSec`/`endSec`, default start 10 s (past the rating cards), end at the file's end.
nonisolated enum LoopRange {
    /// The spec's default start.
    static let defaultStart = 10.0
    /// Implementation guard, not in the spec: a range shorter than this reads as a stutter, so it is not used.
    static let minimumLength = 2.0

    /// A requested range, checked for shape only: both ends finite, start at or after 0, at least `minimumLength` long.
    /// Nil when either end is missing or the pair is invalid: the spec default then applies.
    static func requested(start: Double?, end: Double?) -> ClosedRange<Double>? {
        guard let start, let end, start.isFinite, end.isFinite, start >= 0, end - start >= minimumLength else { return nil }
        return start...end
    }

    /// "46.3-55.3" (QA launch argument) as a requested range; anything else is nil.
    static func parse(_ text: String) -> ClosedRange<Double>? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]) else { return nil }
        return requested(start: a, end: b)
    }

    /// The range to hand AVPlayerLooper, once the item's duration is known. Never passes a range past the end:
    /// - duration unknown, indefinite (live) or not positive: nil, the whole item loops (nothing is guessed);
    /// - a requested range that ends within the duration: that range;
    /// - otherwise the spec default, `defaultStart` to the end, when that is at least `minimumLength`; else the whole item.
    static func resolve(requested: ClosedRange<Double>?, duration: Double?) -> ClosedRange<Double>? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        if let requested, requested.upperBound <= duration { return requested }
        return duration - defaultStart >= minimumLength ? defaultStart...duration : nil
    }

    /// The item's duration in seconds, read through AVFoundation; nil when it cannot be read or is not a finite positive time.
    static func duration(of url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric else { return nil }
        let seconds = time.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }
}

/// The looping, muted trailer, filling its frame (aspect fill). It reports `ready` once the first frame can show, so the key
/// art stays in view until then and comes back if the source fails.
struct TrailerLoopArt: UIViewRepresentable {
    var url: URL
    /// Nil: loop the whole item, synchronously, as the Closed cover always has. Non-nil: a bounded loop (Scene 2), resolved
    /// against the item's duration first (LoopRange.resolve); `.some(nil)` asks for the spec default.
    var bounded: ClosedRange<Double>?? = nil
    var playing: Bool
    @Binding var ready: Bool

    func makeUIView(context: Context) -> LoopView {
        let view = LoopView()
        view.onReady = { ok in DispatchQueue.main.async { if ready != ok { ready = ok } } }
        view.load(url, bounded: bounded)
        view.setPlaying(playing)
        return view
    }

    func updateUIView(_ view: LoopView, context: Context) {
        if view.url != url || view.bounded != bounded { view.load(url, bounded: bounded) }
        view.setPlaying(playing)
    }

    static func dismantleUIView(_ view: LoopView, coordinator: ()) { view.stop() }

    final class LoopView: UIView {
        private let playerLayer = AVPlayerLayer()
        private var sizeObservation: NSKeyValueObservation?
        private var videoSize: CGSize = .zero
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var statusObservation: NSKeyValueObservation?
        private var readyObservation: NSKeyValueObservation?
        private(set) var url: URL?
        private(set) var bounded: ClosedRange<Double>?? = nil
        private var durationTask: Task<Void, Never>?
        /// The range the looper plays, for QA and tests (nil: the whole item).
        private(set) var loopedRange: ClosedRange<Double>?
        /// True once the looper exists for the current load (a bounded load starts it after the duration read).
        private(set) var looperStarted = false
        /// Every looper this view has created, across loads (tests: a stale read must not add one).
        private(set) var looperInstalls = 0
        /// Duration reads that have returned, stale ones included (tests wait on this rather than on time).
        private(set) var durationReadsFinished = 0
        /// Reads an item's duration for a bounded load. Tests swap in a gated reader to hold a read open.
        var durationReader: (URL) async -> Double? = { await LoopRange.duration(of: $0) }
        /// What the view last asked for, so a looper that starts after an asynchronous duration read still plays.
        private var wantsPlaying = false
        /// For tests and QA: whether the player is actually advancing, and where it is.
        var isPlaying: Bool { player?.timeControlStatus == .playing }
        var currentSeconds: Double? { player.map { $0.currentTime().seconds } }
        var onReady: ((Bool) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            // The layer is placed by TrailerLoopRule.frame (fill, upper-third crop), so it stretches to that frame exactly.
            playerLayer.videoGravity = .resize
            layer.addSublayer(playerLayer)
            clipsToBounds = true
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = TrailerLoopRule.frame(video: videoSize, in: bounds.size)
            CATransaction.commit()
        }

        func load(_ url: URL, bounded: ClosedRange<Double>?? = nil) {
            stop()
            self.url = url
            self.bounded = bounded
            // Muted cover video must never stop the person's music: only when the app still has the default solo session.
            let session = AVAudioSession.sharedInstance()
            if session.category == .soloAmbient { try? session.setCategory(.ambient, options: .mixWithOthers) }
            let item = AVPlayerItem(url: url)
            // The player's own buffer only (the card's rights rule): a short forward buffer, no download task, no cache.
            item.preferredForwardBufferDuration = 8
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.allowsExternalPlayback = false
            if case .some(let requested) = bounded {
                // Scene 2: read the duration first, so a range past the end is never handed to the looper (LoopRange.resolve).
                durationTask = Task { [weak self] in
                    guard let read = self?.durationReader else { return }
                    let duration = await read(url)
                    guard let self else { return }
                    self.durationReadsFinished += 1
                    // A read that finishes after a newer load, a range change or stop() must not install or play anything.
                    guard !Task.isCancelled, self.url == url, self.player === player else { return }
                    let range = LoopRange.resolve(requested: requested, duration: duration)
                    OuterCoverLog.note("loop duration=\(duration.map { String($0) } ?? "unknown") range=\(range.map { "\($0.lowerBound)-\($0.upperBound)" } ?? "whole")")
                    self.startLooper(player: player, item: item, range: range)
                }
            } else {
                startLooper(player: player, item: item, range: nil)
            }
            playerLayer.player = player
            self.player = player
        }

        private func startLooper(player: AVQueuePlayer, item: AVPlayerItem, range: ClosedRange<Double>?) {
            loopedRange = range
            looperStarted = true
            looperInstalls += 1
            if let range {
                let timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                                            end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
                looper = AVPlayerLooper(player: player, templateItem: item, timeRange: timeRange)
            } else {
                looper = AVPlayerLooper(player: player, templateItem: item)
            }
            statusObservation = looper?.observe(\.status, options: [.new]) { [weak self] looper, _ in
                if looper.status == .failed { self?.onReady?(false) }
            }
            sizeObservation = player.observe(\.currentItem?.presentationSize, options: [.new]) { [weak self] player, _ in
                let size = player.currentItem?.presentationSize ?? .zero
                DispatchQueue.main.async {
                    guard let self, size != .zero, size != self.videoSize else { return }
                    self.videoSize = size
                    self.setNeedsLayout()
                }
            }
            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
                self?.onReady?(layer.isReadyForDisplay)
            }
            // A bounded load starts its looper after setPlaying(true) has already run on an empty queue: start it here.
            if wantsPlaying { player.play() }
        }

        func setPlaying(_ on: Bool) {
            wantsPlaying = on
            guard let player else { return }
            if on, player.timeControlStatus == .paused { player.play() }
            if !on, player.timeControlStatus != .paused { player.pause() }
        }

        func stop() {
            durationTask?.cancel()
            durationTask = nil
            loopedRange = nil
            looperStarted = false
            statusObservation = nil
            readyObservation = nil
            sizeObservation = nil
            looper?.disableLooping()
            player?.pause()
            player?.removeAllItems()
            playerLayer.player = nil
            looper = nil
            player = nil
        }
    }
}

/// Whether a cover loop shows its frames now. The page-edge leaves take their dark backing from it (Iris, #584), and UI
/// tests read it from a hidden QA marker beside the cover: the cover is one VoiceOver element (CM-7) and never says its mode.
@Observable
final class TrailerLoopState {
    static let shared = TrailerLoopState()
    var playing = false
}

/// The cover's art layer in Trailer loop mode: the key art (moving as Key-art motion while the loop loads or if it fails),
/// with the loop over it once its first frame is ready. Pauses with the app, off screen and under Low Power Mode.
struct TrailerLoopCoverArt<KeyArt: View>: View {
    var url: URL
    /// See TrailerLoopArt.bounded. The Closed cover leaves it nil.
    var bounded: ClosedRange<Double>?? = nil
    @ViewBuilder var keyArt: () -> KeyArt
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false
    @State private var ready = false

    var body: some View {
        ZStack {
            keyArt()
            TrailerLoopArt(url: url, bounded: bounded, playing: onScreen && scenePhase == .active, ready: $ready)
                // Full bleed, under the status bar, as the key art (Iris, #584: an 80 pt black band read as a letterbox).
                .ignoresSafeArea()
                .opacity(ready ? 1 : 0)
                .animation(.easeInOut(duration: 0.4), value: ready)
                .accessibilityHidden(true)
        }
        .clipped()
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false; TrailerLoopState.shared.playing = false }
        .onChange(of: ready && onScreen, initial: true) { _, now in TrailerLoopState.shared.playing = now }
    }
}
