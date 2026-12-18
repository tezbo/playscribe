import AVFoundation
import Foundation
import SwiftUI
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
    // MARK: Scene 2 bounded loop (LoopRange, TrailerLoopRule.outerLoop)

    @Test func requestedRangeShapeIsChecked() {
        #expect(LoopRange.requested(start: 46.3, end: 55.3) == 46.3...55.3)
        #expect(LoopRange.requested(start: nil, end: nil) == nil)
        #expect(LoopRange.requested(start: 46.3, end: nil) == nil)
        #expect(LoopRange.requested(start: nil, end: 55.3) == nil)
        #expect(LoopRange.requested(start: 20, end: 10) == nil)
        #expect(LoopRange.requested(start: -1, end: 5) == nil)
        #expect(LoopRange.requested(start: 0, end: 1.5) == nil)
        #expect(LoopRange.requested(start: .nan, end: 5) == nil)
        #expect(LoopRange.requested(start: 0, end: .infinity) == nil)
        #expect(LoopRange.parse("46.3-55.3") == 46.3...55.3)
        #expect(LoopRange.parse("46.3") == nil)
        #expect(LoopRange.parse("a-b") == nil)
        #expect(LoopRange.parse("-1-5") == nil)
    }

    /// Never a range past the end; unknown duration loops the whole item; otherwise the spec default (10 s to the end).
    @Test func resolveNeverPassesTheEnd() {
        let r = 46.3...55.3
        #expect(LoopRange.resolve(requested: r, duration: 93.7) == r)
        #expect(LoopRange.resolve(requested: r, duration: 55.3) == r)
        #expect(LoopRange.resolve(requested: r, duration: 50) == 10...50)       // past the end: the spec default
        #expect(LoopRange.resolve(requested: nil, duration: 93.7) == 10...93.7) // spec default
        #expect(LoopRange.resolve(requested: r, duration: 11) == nil)           // too short for the default: whole item
        #expect(LoopRange.resolve(requested: r, duration: nil) == nil)          // unknown: whole item
        #expect(LoopRange.resolve(requested: r, duration: .infinity) == nil)    // live stream: whole item
        #expect(LoopRange.resolve(requested: r, duration: .nan) == nil)
        #expect(LoopRange.resolve(requested: r, duration: 0) == nil)
        for d in [0.5, 3, 11, 12, 50, 55.29, 93.7] {
            if let got = LoopRange.resolve(requested: r, duration: d) { #expect(got.upperBound <= d && got.lowerBound >= 0) }
        }
    }

    /// The Closed cover is unchanged by Scene 2 data: a game with only `outerLoop` offers no Closed trailer and has no Closed
    /// loop URL, and the Closed cover's art view loops the whole item (no bounded range).
    @Test func closedCoverIgnoresOuterLoop() throws {
        guard UserDefaults.standard.string(forKey: "qaCoverLoop") == nil else { return }
        var game = try JSONDecoder().decode(CatalogGame.self, from: Data(#"{"id":"g","name":"G","platforms":["ps5"],"coverage":"none"}"#.utf8))
        game.outerLoop = .init(url: "https://example.com/t.m3u8", startSec: 46.3, endSec: 55.3)
        #expect(TrailerLoopRule.url(for: game, lead: true) == nil)
        #expect(!TrailerLoopRule.available(in: [game]))
        #expect(TrailerLoopArt(url: URL(string: "https://example.com/t.m3u8")!, playing: false, ready: .constant(false)).bounded == nil)
        let outer = try #require(TrailerLoopRule.outerLoop(for: game))
        #expect(outer.url.absoluteString == "https://example.com/t.m3u8" && outer.requested == 46.3...55.3)
    }

    /// Without `outerLoop` the outer cover uses `coverLoop` and the spec default range; http and missing sources give no loop.
    @Test func outerLoopSources() throws {
        guard UserDefaults.standard.string(forKey: "qaCoverLoop") == nil else { return }
        var game = try JSONDecoder().decode(CatalogGame.self, from: Data(#"{"id":"g","name":"G","platforms":["ps5"],"coverage":"none"}"#.utf8))
        #expect(TrailerLoopRule.outerLoop(for: game) == nil)
        game.coverLoop = "https://example.com/c.mp4"
        let c = try #require(TrailerLoopRule.outerLoop(for: game))
        #expect(c.url.absoluteString == "https://example.com/c.mp4" && c.requested == nil)
        game.outerLoop = .init(url: "http://example.com/o.mp4", startSec: 1, endSec: 5)
        #expect(TrailerLoopRule.outerLoop(for: game)?.url.absoluteString == "https://example.com/c.mp4")
    }

    /// The bundled Dawnwalker record carries the Scene 2 range (catalog.json, cut to cut in the launch trailer).
    @Test func dawnwalkerCarriesTheSceneTwoRange() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "outer-dw-\(UUID().uuidString).json"))
        let dw = try #require(m.game("dawnwalker"))
        let o = try #require(dw.outerLoop)
        #expect(o.url.hasPrefix("https://") && LoopRange.requested(start: o.startSec, end: o.endSec) == 46.3...55.3)
        #expect(dw.coverLoop == nil)   // the Closed cover is unchanged
    }

    /// AVFoundation, not assumed: the duration of a real 3 s movie is read, and a range past its end is never used.
    @Test func durationIsReadFromAVFoundation() async throws {
        let url = try await Self.writeMovie(seconds: 3)
        defer { try? FileManager.default.removeItem(at: url) }
        let d = try #require(await LoopRange.duration(of: url))
        #expect(d > 2.5 && d < 3.5)
        #expect(LoopRange.resolve(requested: 46.3...55.3, duration: d) == nil)   // past the end and too short for the default
        #expect(LoopRange.resolve(requested: 0.5...2.5, duration: d) == 0.5...2.5)
        let missing = URL.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString).mp4")
        #expect(await LoopRange.duration(of: missing) == nil)
    }

    // MARK: LoopView on real AVFoundation playback (local movies, no network)

    /// The Closed path is unchanged: an unbounded load starts its looper synchronously over the whole item.
    @Test func unboundedLoadStartsAtOnce() async throws {
        let url = try await Self.writeMovie(seconds: 3)
        defer { try? FileManager.default.removeItem(at: url) }
        let view = TrailerLoopArt.LoopView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        let gate = DurationGate([url: 3])
        view.durationReader = { await gate.read($0) }
        view.load(url)
        #expect(view.looperStarted && view.loopedRange == nil && view.looperInstalls == 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(gate.started == 0)   // no duration read on the Closed path
        view.stop()
    }

    /// A bounded load reads the duration first, then starts the looper and plays, although setPlaying(true) ran before the
    /// looper existed; playback stays inside the range and wraps back to its start.
    @Test func boundedLoadPlaysAfterTheDurationReadAndWraps() async throws {
        let url = try await Self.writeMovie(seconds: 15)
        defer { try? FileManager.default.removeItem(at: url) }
        let view = TrailerLoopArt.LoopView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        view.load(url, bounded: .some(2...5))
        view.setPlaying(true)
        #expect(!view.looperStarted)   // asynchronous: nothing is ranged before the duration is known
        try await Self.waitUntil(seconds: 10) { view.looperStarted && view.isPlaying }
        #expect(view.loopedRange == 2...5)
        var samples: [Double] = []
        for _ in 0..<40 {   // 8 s: more than two 3 s passes
            try await Task.sleep(for: .milliseconds(200))
            if let t = view.currentSeconds { samples.append(t) }
        }
        print("loopview samples", samples.map { String(format: "%.2f", $0) }.joined(separator: " "))
        #expect(samples.allSatisfy { $0 >= 1.9 && $0 <= 5.1 })
        let wraps = zip(samples, samples.dropFirst()).filter { $0.1 < $0.0 - 1 }.count
        #expect(wraps >= 2)
        view.stop()
    }

    /// Stale reads, with the duration read held open by a gate: each old read has begun and is suspended before the game
    /// changes, then it is released and must neither install a looper nor start playback.
    @Test func staleReadAfterGameChangeInstallsNothing() async throws {
        let a = try await Self.writeMovie(seconds: 15), b = try await Self.writeMovie(seconds: 13)
        defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
        let gate = DurationGate([a: 15, b: 13])
        let view = Self.gatedView(gate)
        view.load(a, bounded: .some(2...5))
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(a) == 1 }   // begun and suspended
        view.load(b, bounded: .some(nil))                                // another game, spec default
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(b) == 1 }
        gate.releaseOldest(a)                                            // the old read completes late
        try await Self.waitUntil(seconds: 5) { view.durationReadsFinished == 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(view.looperInstalls == 0 && !view.looperStarted && !view.isPlaying && view.url == b)
        gate.releaseOldest(b)
        try await Self.waitUntil(seconds: 10) { view.looperStarted && view.isPlaying }
        #expect(view.looperInstalls == 1 && view.loopedRange == 10...13)
        view.stop()
    }

    @Test func staleReadAfterRangeChangeInstallsNothing() async throws {
        let a = try await Self.writeMovie(seconds: 15)
        defer { try? FileManager.default.removeItem(at: a) }
        let gate = DurationGate([a: 15])
        let view = Self.gatedView(gate)
        view.load(a, bounded: .some(2...5))
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(a) == 1 }
        view.load(a, bounded: .some(6...9))                              // same game and URL, new range
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(a) == 2 }
        gate.releaseOldest(a)
        try await Self.waitUntil(seconds: 5) { view.durationReadsFinished == 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(view.looperInstalls == 0 && !view.looperStarted && !view.isPlaying)
        gate.releaseOldest(a)
        try await Self.waitUntil(seconds: 10) { view.looperStarted && view.isPlaying }
        #expect(view.looperInstalls == 1 && view.loopedRange == 6...9)
        view.stop()
    }

    /// Off, Still or Autoplay off dismantle the view (stop()) while a read is pending: releasing it later does nothing.
    @Test func staleReadAfterStopInstallsNothing() async throws {
        let a = try await Self.writeMovie(seconds: 15)
        defer { try? FileManager.default.removeItem(at: a) }
        let gate = DurationGate([a: 15])
        let view = Self.gatedView(gate)
        view.load(a, bounded: .some(2...5))
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(a) == 1 }
        view.stop()
        gate.releaseOldest(a)
        try await Self.waitUntil(seconds: 5) { view.durationReadsFinished == 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(view.looperInstalls == 0 && !view.looperStarted && !view.isPlaying && view.loopedRange == nil)
    }

    /// Paused while the read is pending (app inactive, cover off screen): the looper installs on release but stays paused,
    /// and plays only when asked again.
    @Test func pausedWhileReadPendingStaysPaused() async throws {
        let a = try await Self.writeMovie(seconds: 15)
        defer { try? FileManager.default.removeItem(at: a) }
        let gate = DurationGate([a: 15])
        let view = Self.gatedView(gate)
        view.load(a, bounded: .some(2...5))
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 5) { gate.pending(a) == 1 }
        view.setPlaying(false)
        gate.releaseOldest(a)
        try await Self.waitUntil(seconds: 5) { view.looperStarted }
        #expect(view.looperInstalls == 1 && view.loopedRange == 2...5)
        try await Task.sleep(for: .milliseconds(1500))
        // Never advanced: still at (or seeking to) the range start, 2 s; playing would have passed 3 s by now.
        #expect(!view.isPlaying && (view.currentSeconds ?? 0) < 2.3)
        view.setPlaying(true)
        try await Self.waitUntil(seconds: 10) { view.isPlaying }
        view.stop()
    }

    private static func gatedView(_ gate: DurationGate) -> TrailerLoopArt.LoopView {
        let view = TrailerLoopArt.LoopView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        view.durationReader = { await gate.read($0) }
        return view
    }

    private static func waitUntil(seconds: Double, _ condition: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition() {
            if Date.now > end { Issue.record("timed out after \(seconds) s"); return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// A short H.264 movie of blank 64 x 64 frames at 10 fps.
    nonisolated private static func writeMovie(seconds: Int) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "loop-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * 10) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                throw CocoaError(.fileWriteUnknown)
            }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds * 10), timescale: 10))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return url
    }
}

/// Holds each duration read open until the test releases it, oldest first.
@MainActor
final class DurationGate {
    private let durations: [URL: Double]
    private var waiting: [URL: [CheckedContinuation<Double?, Never>]] = [:]
    private(set) var started = 0

    init(_ durations: [URL: Double]) { self.durations = durations }

    func read(_ url: URL) async -> Double? {
        started += 1
        return await withCheckedContinuation { waiting[url, default: []].append($0) }
    }

    func pending(_ url: URL) -> Int { waiting[url]?.count ?? 0 }

    func releaseOldest(_ url: URL) {
        guard var list = waiting[url], !list.isEmpty else { Issue.record("no pending read for \(url.lastPathComponent)"); return }
        let first = list.removeFirst()
        waiting[url] = list
        first.resume(returning: durations[url])
    }
}
