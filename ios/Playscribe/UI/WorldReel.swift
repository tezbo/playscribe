import SwiftUI

/// s-11b (0.8 Companion, Iris's rule 24 Dec): in Tabletop the comeback page's stage plays the game's stills back, slow and silent,
/// above what changed. Each still holds 6 s with a 3% drift, then a 1.2 s crossfade. It shows only with 5 or more stills; under
/// Reduce Motion or Low Power the still the player last saw stays fixed; it pauses off screen and in the background and resumes
/// on the still last seen. A caption shows only a real gallery title. View only (G-4): nothing on the stage is tappable.
nonisolated enum WorldReel {
    static let hold = 6.0
    static let fade = 1.2
    static let drift = 0.03
    static let minimum = 5
    /// The caption scrim: the hero ground at this opacity, both modes (Iris, #1084).
    static let scrim = 0.55
    static var cycle: Double { hold + fade }

    /// Titles that name the picture type, not what it shows (Iris): no caption for these.
    static let genericTitles: Set<String> = ["key art", "cover", "screenshot", "artwork", "wallpaper"]

    /// One picture in the reel: a bundled asset with its gallery title, or a feed still (no title, so no caption).
    struct Still: Hashable {
        var asset: String?
        var url: URL?
        var title: String
    }

    /// The bundled stills of a gallery in its order, then the feed's (s-11a), each picture once.
    static func stills(_ items: [GalleryItem], feed: [GameBasics.Still]? = nil) -> [Still] {
        var seen = Set<String>()
        let bundled = items.filter { $0.kind == .artwork && !$0.asset.isEmpty && seen.insert($0.asset).inserted }
            .map { Still(asset: $0.asset, url: nil, title: $0.title) }
        let remote = (feed ?? []).filter { !$0.imageId.isEmpty && seen.insert($0.imageId).inserted }
            .compactMap { s in URL(string: "https://images.igdb.com/igdb/image/upload/t_1080p/\(s.imageId).jpg").map { Still(asset: nil, url: $0, title: "") } }
        return bundled + remote
    }

    static func caption(_ title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || genericTitles.contains(t.lowercased()) ? nil : t
    }

    struct Frame: Equatable {
        var current: Int
        var next: Int
        /// 0 while the current still holds, rising to 1 over the crossfade.
        var mix: Double
        /// The current still's drift scale, 1 to 1.03 over its hold.
        var scale: Double
    }

    /// Where the reel is `t` seconds after it started on still `start`.
    static func frame(at t: Double, count: Int, start: Int) -> Frame {
        guard count > 0 else { return Frame(current: 0, next: 0, mix: 0, scale: 1) }
        let t = max(0, t)
        let k = Int(t / cycle), p = t - Double(k) * cycle
        let current = (start + k) % count
        return Frame(current: current, next: (current + 1) % count,
                     mix: p < hold ? 0 : min(1, (p - hold) / fade), scale: 1 + drift * min(1, p / hold))
    }

    static func anchorKey(_ gameID: String) -> String { "reel-\(gameID)" }
}

struct WorldReelStage: View {
    var gameID: String
    var stills: [WorldReel.Still]
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var start: Int?
    @State private var played: Double = 0
    @State private var runStart: Date?

    /// QA: `-qaMotionTime <seconds>` holds the reel at that time (6.6 is mid-crossfade).
    private var frozen: Double? { KeyArtMotionArt.frozenTime }
    private var still: Bool { reduceMotion || FrontCoverPage.qaReduceMotion || lowPower }
    private var running: Bool { !still && frozen == nil && onScreen && scenePhase == .active }

    var body: some View {
        GeometryReader { geo in
            Group {
                if running {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        reel(geo.size, t: played + (runStart.map { ctx.date.timeIntervalSince($0) } ?? 0))
                    }
                } else {
                    reel(geo.size, t: still ? 0 : (frozen ?? played))
                }
            }
        }
        .clipped()
        .statusBarArt("world reel")   // it runs under the clock, as the one backdrop it replaces does (bug-273: black clock on dark art)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if start == nil { start = model.nav.anchors[WorldReel.anchorKey(gameID)].flatMap(Int.init).map { $0 % max(stills.count, 1) } ?? 0 }
            onScreen = true
        }
        .onDisappear { onScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: running, initial: true) { _, now in
            if now { runStart = .now; return }
            if let s = runStart { played += Date.now.timeIntervalSince(s); runStart = nil }
            guard let st = start, played > 0 else { return }
            // The still last seen, so the next visit starts there (Iris).
            let f = WorldReel.frame(at: played, count: stills.count, start: st)
            model.nav.anchors[WorldReel.anchorKey(gameID)] = String(f.mix < 0.5 ? f.current : f.next)
        }
    }

    private func reel(_ size: CGSize, t: Double) -> some View {
        let f = WorldReel.frame(at: t, count: stills.count, start: start ?? 0)
        return ZStack(alignment: .bottomLeading) {
            ZStack {
                picture(stills[f.current], size).scaleEffect(f.scale)
                // Always built, so a feed still is downloaded during the hold and fades in loaded.
                picture(stills[f.next], size).opacity(f.mix)
            }
            .frame(width: size.width, height: size.height)
            // The stage's own fade on the pictures only: the caption draws above it (Iris on #1084: under it, AX5 dark read 1.15:1).
            .modifier(FadeMask())
            caption(stills[f.current]).opacity(1 - f.mix)
            if f.mix > 0 { caption(stills[f.next]).opacity(f.mix) }
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func picture(_ item: WorldReel.Still, _ size: CGSize) -> some View {
        Group {
            if let asset = item.asset { Image(asset).resizable().scaledToFill() }
            else if let url = item.url { CachedCoverImage(url: url, maxPixel: 1280) }
            else { PlayscribeColor.heroGround }
        }
        .frame(width: size.width, height: size.height).clipped()
    }

    /// One line, whole words, only for a real title. Its scrim is the hero ground at 55% (both modes), held flat from the art's lower
    /// edge up to the caption's top, then faded to clear over 24 pt (Iris on #1084: 4.5:1 or better at the 95th percentile in light).
    @ViewBuilder private func caption(_ item: WorldReel.Still) -> some View {
        if let text = WorldReel.caption(item.title) {
            VStack(alignment: .leading, spacing: 0) {
                LinearGradient(colors: [.clear, PlayscribeColor.heroGround.opacity(WorldReel.scrim)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 24)
                WholeWordText(text: text, font: PlayscribeFont.caption.weight(.semibold), lines: 1, color: PlayscribeColor.onDarkText)
                    .padding(.horizontal, 20).padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PlayscribeColor.heroGround.opacity(WorldReel.scrim))
            }
            // Capped with the stage text (Iris on #1084): never the largest text on the stage.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
    }
}
