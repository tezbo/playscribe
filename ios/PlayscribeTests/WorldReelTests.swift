import Foundation
import Testing
@testable import Playscribe

/// s-11b (Iris, 24 Dec): 6 s hold with a 3% drift, 1.2 s crossfade, 5 stills minimum, captions only for real titles.
@Suite struct WorldReelTests {
    private func item(_ asset: String, _ title: String, kind: GalleryItem.Kind = .artwork) -> GalleryItem {
        GalleryItem(id: asset, gameID: "g", kind: kind, asset: asset, title: title, alt: title)
    }

    @Test func holdsThenCrossfades() {
        let a = WorldReel.frame(at: 0, count: 5, start: 0)
        #expect(a.current == 0 && a.mix == 0 && a.scale == 1)
        let held = WorldReel.frame(at: 6, count: 5, start: 0)
        #expect(held.mix == 0 && abs(held.scale - 1.03) < 1e-9)
        let mid = WorldReel.frame(at: 6.6, count: 5, start: 0)
        #expect(mid.current == 0 && mid.next == 1 && abs(mid.mix - 0.5) < 1e-9)
        #expect(WorldReel.frame(at: 7.2, count: 5, start: 0).current == 1)
    }

    @Test func startsFromTheStillLastSeenAndWraps() {
        #expect(WorldReel.frame(at: 0, count: 5, start: 3).current == 3)
        #expect(WorldReel.frame(at: 2 * WorldReel.cycle, count: 5, start: 3).current == 0)
        #expect(WorldReel.frame(at: 0, count: 5, start: 4).next == 0)
    }

    @Test func stillsAreBundledArtworkOnce() {
        let s = WorldReel.stills([item("a", "Village"), item("a", "Village"), item("v", "Trailer", kind: .video), item("", "Empty")])
        #expect(s.map(\.asset) == ["a"])
    }

    @Test func feedStillsFollowWithNoCaption() {
        let s = WorldReel.stills([item("a", "Village")], feed: [.init(imageId: "sc1", kind: "screenshot"), .init(imageId: "sc1", kind: "screenshot"),
                                                               .init(imageId: "ar2", kind: "artwork")])
        #expect(s.count == 3)
        #expect(s[1].url?.absoluteString == "https://images.igdb.com/igdb/image/upload/t_1080p/sc1.jpg")
        #expect(WorldReel.caption(s[2].title) == nil)
    }

    @Test func captionOnlyForARealTitle() {
        #expect(WorldReel.caption("Key art") == nil)
        #expect(WorldReel.caption("Cover") == nil)
        #expect(WorldReel.caption("Screenshot") == nil)
        #expect(WorldReel.caption("  ") == nil)
        #expect(WorldReel.caption("Cathedral at night") == "Cathedral at night")
    }

    @MainActor @Test func dawnwalkerHasAReel() {
        let fixture = AppModel(storeURL: URL.temporaryDirectory.appending(path: "reel-\(UUID().uuidString).json")).gallery("dawnwalker")
        #expect(WorldReel.stills(fixture).count >= WorldReel.minimum)
    }
}
