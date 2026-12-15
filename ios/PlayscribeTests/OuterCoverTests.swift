import Foundation
import Testing
@testable import Playscribe

/// Open-pose outer cover, Scene 2 (docs/cover-motion-open.md, OC-3, Terry 15 Dec): Animated plays the official loop when the
/// settings allow it, else the still; Reduce Motion and Low Power Mode always give the still.
@MainActor
struct OuterCoverTests {
    private let loop = URL(string: "https://example.com/loop.mp4")!

    @Test func offIsNil() {
        #expect(OuterCoverMotion.resolve(mode: .off, reduceMotion: false, lowPower: false, autoplay: true, loop: loop) == nil)
    }

    @Test func stillNeverPlays() {
        #expect(OuterCoverMotion.resolve(mode: .still, reduceMotion: false, lowPower: false, autoplay: true, loop: loop) == .still)
    }

    @Test func animatedPlaysTheLoopOnlyWhenEverythingAllowsIt() {
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: false, lowPower: false, autoplay: true, loop: loop) == .loop(loop))
        // OC-3: Reduce Motion and Low Power Mode give the still.
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: true, lowPower: false, autoplay: true, loop: loop) == .still)
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: false, lowPower: true, autoplay: true, loop: loop) == .still)
        // CM-1: Autoplay videos off stops the video.
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: false, lowPower: false, autoplay: false, loop: loop) == .still)
        // No loop, or not https: the still.
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: false, lowPower: false, autoplay: true, loop: nil) == .still)
        let http = URL(string: "http://example.com/loop.mp4")!
        #expect(OuterCoverMotion.resolve(mode: .animated, reduceMotion: false, lowPower: false, autoplay: true, loop: http) == .still)
    }

    /// The plate shows the game's newest update live on PS5, as the Closed cover does; a game with none shows the game alone.
    @Test func plateCardIsTheNewestLivePS5Update() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "outer-\(UUID().uuidString).json"))
        m.resetToManyUpdatesDemo()
        let card = try #require(m.latestDeck.first(where: { $0.release != nil }))
        let outer = m.outerCoverCard(card.game)
        let r = try #require(outer.release)
        #expect(r.ps5State == .onPS5 && r.launch != true)
        #expect(!outer.unread)
        let none = try JSONDecoder().decode(CatalogGame.self, from: Data(#"{"id":"zz-none","name":"Zed","platforms":["ps5"],"coverage":"none"}"#.utf8))
        #expect(m.outerCoverCard(none).release == nil)
    }
}
