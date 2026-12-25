import Foundation
import Testing
@testable import Playscribe

/// s-news-rich-01 (Iris, 24 Dec): a story's picture comes from its game's own pool, in turn, stable across launches.
@Suite struct NewsPicturesTests {
    func story(_ i: Int) -> NewsItem {
        NewsItem(title: "t\(i)", date: Date(timeIntervalSince1970: 1_790_000_000 + Double(i) * 86_400),
                 url: URL(string: "https://example.com/news/\(i)")!, verification: "reported")
    }
    func pool(_ n: Int) -> [NewsPictures.Picture] {
        (0..<n).map { .still(WorldReel.Still(asset: "art\($0)", url: nil, title: "")) }
    }

    @Test func noRepeatUntilThePoolIsUsedUp() {
        let stories = (0..<7).map(story)
        let got = NewsPictures.assign(stories, pool: pool(4))
        let firstRound = stories.prefix(4).compactMap { got[$0.id] }
        #expect(Set(firstRound).count == 4)
        let secondRound = stories.dropFirst(4).compactMap { got[$0.id] }
        #expect(Set(secondRound).count == 3)
    }

    @Test func aStoryKeepsItsPictureWhenNewerOnesArrive() {
        let old = (0..<3).map(story)
        let before = NewsPictures.assign(old, pool: pool(6))
        let after = NewsPictures.assign(old + [story(3), story(4)], pool: pool(6))
        for s in old { #expect(before[s.id] == after[s.id]) }
    }

    @Test func emptyPoolIsTheCoverOnBlur() {
        let got = NewsPictures.assign([story(0), story(1)], pool: [])
        #expect(got.values.allSatisfy { $0 == .coverBlur })
    }

    @Test func hashIsFixed() {
        // FNV-1a of "a": the same on every launch (Swift's Hasher is not).
        #expect(NewsPictures.stableHash("a") == 0xaf63_dc4c_8601_ec8c)
    }

    @Test func poolIsArtThenVideoFramesThenFeedStillsThenCover() {
        let items = [
            GalleryItem(id: "1", gameID: "g", kind: .artwork, asset: "key", title: "Key art", alt: ""),
            GalleryItem(id: "2", gameID: "g", kind: .video, asset: "poster", title: "Trailer", alt: "", href: "https://youtu.be/x"),
            GalleryItem(id: "3", gameID: "g", kind: .video, asset: "poster2", title: "Again", alt: "", href: "https://youtu.be/x"),
            GalleryItem(id: "4", gameID: "g", kind: .video, asset: "card", title: "No link", alt: ""),
        ]
        let p = NewsPictures.pool(items, feed: [GameBasics.Still(imageId: "abc", kind: "screenshot")])
        #expect(p.count == 4)
        #expect(p.last == .coverBlur)
        #expect(NewsPictures.pool([]) == [.coverBlur])
        if case .still(let s) = p[0] { #expect(s.asset == "key") } else { Issue.record("art first") }
        // Iris 25 Dec: a video gives its mid-video frame, never its bundled poster (often a title card); one per video.
        #expect(p[1] == .videoFrame(URL(string: "https://i.ytimg.com/vi/x/hq2.jpg")!))
        if case .still(let s) = p[2] { #expect(s.url?.absoluteString.hasSuffix("/abc.jpg") == true) } else { Issue.record("feed last") }
        #expect(!p.contains { if case .still(let s) = $0 { return s.asset == "poster" || s.asset == "card" }; return false })
    }

    @Test func videoFrameURLRejectsOddIDs() {
        #expect(NewsPictures.videoFrameURL("dQw4w9WgXcQ")?.absoluteString == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hq2.jpg")
        #expect(NewsPictures.videoFrameURL("a/b") == nil)
        #expect(NewsPictures.videoFrameURL("") == nil)
    }
<<<<<<< HEAD

    @Test func leadReelStartsOnItsPictureTakesTheNextTwoAndSkipsTheCover() {
        let a = NewsPictures.Picture.still(WorldReel.Still(asset: "a", url: nil, title: ""))
        let b = NewsPictures.Picture.still(WorldReel.Still(asset: "b", url: nil, title: ""))
        let c = NewsPictures.Picture.videoFrame(URL(string: "https://i.ytimg.com/vi/x/hq2.jpg")!)
        let d = NewsPictures.Picture.still(WorldReel.Still(asset: "d", url: nil, title: ""))
        let pool = [a, b, c, d, .coverBlur]
        #expect(NewsPictures.reel(pool: pool, first: c) == [c, d, a])
        #expect(NewsPictures.reel(pool: pool, first: a) == [a, b, c])
        #expect(NewsPictures.reel(pool: [a, .coverBlur], first: a) == [a])
        #expect(NewsPictures.reel(pool: pool, first: .coverBlur) == [.coverBlur])
    }
=======
>>>>>>> origin/main
}
