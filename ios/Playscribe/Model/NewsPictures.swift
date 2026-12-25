import Foundation

/// s-news-rich-01 (Iris, 24 Dec): every News story sits beside a picture from its own game's pool, never an outlet's (their terms
/// do not allow it). The pool is the game's bundled art, then a mid-video frame of each of its videos, then the feed's stills (s-11a), then its
/// cover on a blurred fill (Iris's page: "key art first, then its Gallery stills, then its cover"). Each story takes the pool's pictures in turn, so a picture repeats only once the pool is used up,
/// and the choice is the same on every launch. Decorative: hidden from VoiceOver, no caption.
nonisolated enum NewsPictures {
    enum Picture: Hashable {
        /// A bundled asset or a feed still.
        case still(WorldReel.Still)
        /// A frame from the middle of one of the game's YouTube videos (`hq2.jpg`, Iris 25 Dec): the default thumbnail is often a
        /// title card with words baked in ("LAUNCH TRAILER"), which reads as if the story were a trailer. 4:3 with the 16:9 frame
        /// letterboxed inside it; the view crops the bars.
        case videoFrame(URL)
        /// The game's cover on a blurred fill: always the pool's last picture.
        case coverBlur
    }

    /// The game's own pictures, each once, in order: bundled art, a mid-video frame of each YouTube video, feed stills, then the
    /// cover on blur. A video with no YouTube ID adds nothing: its bundled poster may be a title card.
    static func pool(_ items: [GalleryItem], feed: [GameBasics.Still]? = nil) -> [Picture] {
        var seen = Set<String>()
        let art = WorldReel.stills(items, feed: nil)
        art.forEach { if let a = $0.asset { seen.insert(a) } }
        let frames = items.filter { $0.kind == .video }.compactMap { $0.href.flatMap(YouTubeLink.id(from:)) }.filter { seen.insert("yt:" + $0).inserted }
            .compactMap(videoFrameURL).map(Picture.videoFrame)
        let remote = WorldReel.stills([], feed: feed)
        return art.map(Picture.still) + frames + remote.map(Picture.still) + [.coverBlur]
    }

    /// YouTube's frame from the middle of the video, 480 x 360.
    static func videoFrameURL(_ id: String) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(id)/hq2.jpg")
    }

    /// The lead's reel (s-news-rich-02, Iris 24 Dec): the lead's own picture first, then the pool's next pictures in order, up to
    /// `limit`, never the cover on blur (it is the fallback, not a scene). Fewer than two means the lead stays still.
    static let reelLimit = 3
    static func reel(pool: [Picture], first: Picture, limit: Int = reelLimit) -> [Picture] {
        let scenes = pool.filter { $0 != .coverBlur }
        guard let i = scenes.firstIndex(of: first) else { return [first] }
        let n = min(limit, scenes.count)
        return (0..<n).map { scenes[(i + $0) % scenes.count] }
    }

    /// Each story's picture, by story id. Stories are taken oldest first; each wants the pool slot its id names (a stable hash, so
    /// a story keeps its picture when newer ones arrive) and takes the next free one in this round when that is taken. A new round
    /// starts only when every picture has been used, so nothing repeats before the pool runs out.
    static func assign(_ stories: [NewsItem], pool: [Picture]) -> [String: Picture] {
        let pool = pool.isEmpty ? [Picture.coverBlur] : pool
        let n = pool.count
        let ordered = stories.sorted { ($0.date ?? .distantPast, $0.id) < ($1.date ?? .distantPast, $1.id) }
        var out: [String: Picture] = [:]
        var used = Set<Int>()
        for s in ordered where out[s.id] == nil {
            if used.count == n { used.removeAll() }
            var k = Int(stableHash(s.id) % UInt64(n))
            while used.contains(k) { k = (k + 1) % n }
            used.insert(k)
            out[s.id] = pool[k]
        }
        return out
    }

    /// FNV-1a over the UTF-8 bytes: the same on every launch and device (Swift's Hasher is seeded per launch).
    static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x0000_0100_0000_01b3 }
        return h
    }
}

#if INTERNAL
/// QA (INTERNAL): appends one line to Documents/<file>, which a Duo scenario reads with `simctl get_app_container`, so a state the
/// stills can't show (which pictures the News lead was offered and held, whether a game's info shard loaded) is in the run log.
enum QATrace {
    static func append(_ line: String, to file: String = "qa-news-lead.txt") {
        guard BuildChannel.showsInternalTools, let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent(file)
        let text = String(format: "%.1f ", ProcessInfo.processInfo.systemUptime) + line + "\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        else { try? text.write(to: url, atomically: true, encoding: .utf8) }
    }
}
#endif
