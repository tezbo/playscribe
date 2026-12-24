import Foundation

/// s-news-rich-01 (Iris, 24 Dec): every News story sits beside a picture from its own game's pool, never an outlet's (their terms
/// do not allow it). The pool is the game's bundled art, then its bundled video posters, then the feed's stills (s-11a), then its
/// cover on a blurred fill (Iris's page: "key art first, then its Gallery stills, then its cover"). Each story takes the pool's pictures in turn, so a picture repeats only once the pool is used up,
/// and the choice is the same on every launch. Decorative: hidden from VoiceOver, no caption.
nonisolated enum NewsPictures {
    enum Picture: Hashable {
        /// A bundled asset or a feed still.
        case still(WorldReel.Still)
        /// The game's cover on a blurred fill: always the pool's last picture.
        case coverBlur
    }

    /// The game's own pictures, each once, in order: bundled art, bundled video posters, feed stills, then the cover on blur.
    static func pool(_ items: [GalleryItem], feed: [GameBasics.Still]? = nil) -> [Picture] {
        var seen = Set<String>()
        let art = WorldReel.stills(items, feed: nil)
        art.forEach { if let a = $0.asset { seen.insert(a) } }
        let posters = items.filter { $0.kind == .video && !$0.asset.isEmpty && seen.insert($0.asset).inserted }
            .map { WorldReel.Still(asset: $0.asset, url: nil, title: "") }
        let remote = WorldReel.stills([], feed: feed)
        return (art + posters + remote).map(Picture.still) + [.coverBlur]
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
