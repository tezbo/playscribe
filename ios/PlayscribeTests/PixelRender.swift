import CoreGraphics
import Foundation
import SwiftUI
import Testing

/// The one way pixel tests render a view (bug-065).
///
/// Under CI load `ImageRenderer` can time out ("image provider timed out while waiting for phase 6") and hand back a fully
/// transparent image. Read as colours, that blank image passes or fails a test at random: on 29 Nov (job 141227913571)
/// ControlBorderTests got three blanks in a row, and in the same run CoverReduceMotionPixelTests compared two blank frames,
/// found 0% changed and failed. A blank also reads as black, so a contrast check against white text would pass falsely.
///
/// The renderer's image is copied once into a context this helper owns, and only that copy is checked and returned (reads of
/// `ImageRenderer.cgImage` are not repeatable: BrightArtScrimTests, run 44989259183). A render with no visible pixel at all is
/// a renderer stall, not a colour: the main run loop is let turn, with a growing pause, before the view is drawn again.
/// Back-to-back retries (#612) landed in the same stall. A view that still draws nothing fails with `Blank`.
@MainActor
enum PixelRender {
    struct Blank: Error, CustomStringConvertible {
        let tries: Int
        let size: CGSize
        var description: String {
            "ImageRenderer drew nothing (every pixel transparent) at \(Int(size.width))x\(Int(size.height)) \(tries) times, "
                + "with the run loop let turn between tries; no colours to check"
        }
    }

    /// The view drawn at `scale`, copied once into an RGBA context this helper owns. Throws `Blank` when every try draws nothing.
    static func image(_ view: some View, scale: CGFloat = 1, tries: Int = 6) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        var lastSize = CGSize.zero
        for attempt in 1...tries {
            // The renderer's own image keeps its geometry (whole pixels, content from the top); a first-try width or a 68.4 pt
            // band drawn into a bitmap of our own landed half a pixel off (#693 at 15bf221 and 4cac90b, MirrorPixelTests).
            if let cg = renderer.cgImage {
                lastSize = CGSize(width: cg.width, height: cg.height)
                if let ctx = copy(cg), !isBlank(ctx) { return try #require(ctx.makeImage()) }
            }
            print("PixelRender: blank render \(attempt) of \(tries) at \(Int(lastSize.width))x\(Int(lastSize.height)); "
                  + "letting the run loop turn")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2 * Double(attempt)))
        }
        throw Blank(tries: tries, size: lastSize)
    }

    /// One read of the renderer's image into a context that owns its buffer. Reads of `ImageRenderer.cgImage` are not
    /// repeatable (BrightArtScrimTests, run 44989259183: two copies differed at every byte), so the copy is what is checked
    /// and returned, never the renderer's image itself.
    private static func copy(_ cg: CGImage) -> CGContext? {
        guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx
    }

    /// True when no pixel has any alpha: nothing was drawn.
    static func isBlank(_ ctx: CGContext) -> Bool {
        guard let data = ctx.data else { return true }
        let bytes = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: ctx.bytesPerRow * ctx.height)
        var i = 3
        while i < bytes.count {
            if bytes[i] != 0 { return false }
            i += 4
        }
        return true
    }
}

/// Every pixel test renders through `PixelRender`, so a renderer stall can never be read as colours again (bug-065).
struct PixelRenderGuardTests {
    @Test func pixelTestsRenderThroughPixelRender() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: tests, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "PixelRender.swift" }
        #expect(files.count > 20, "read the unit test sources")
        var offenders: [String] = []
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let code = line.split(separator: "//", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
                if code.range(of: #"(?<![A-Za-z])ImageRenderer\("#, options: .regularExpression) != nil { offenders.append("\(file.lastPathComponent):\(i + 1)") }
            }
        }
        #expect(offenders.isEmpty, "render through PixelRender.image, not ImageRenderer directly: \(offenders)")
    }

    @MainActor @Test func aViewThatDrawsIsNotBlank() throws {
        let cg = try PixelRender.image(Color.red.frame(width: 20, height: 10), scale: 2)
        #expect(cg.width == 40 && cg.height == 20)
    }

    @MainActor @Test func aViewThatDrawsNothingThrowsBlank() {
        #expect(throws: PixelRender.Blank.self) {
            try PixelRender.image(Color.clear.frame(width: 20, height: 10), tries: 2)
        }
    }
}
