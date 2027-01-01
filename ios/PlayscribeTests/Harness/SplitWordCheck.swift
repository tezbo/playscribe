import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-289 (Nadia): a check that fails when a text on a real screen splits a word at the largest text, so this stops being found one
/// screen at a time. A `TextRenderer` set at the root of a screen sees where every text under it really broke its lines; a line that
/// starts inside a word of one of the strings we name is a split.
///
/// To cover another screen, host it with `SplitWordCheck.lines(on:)` and pass the strings it shows. A string the screen never drew
/// fails too ("not drawn"), so the check cannot pass by looking at nothing.
final class LineBreakLog: @unchecked Sendable {
    private let lock = NSLock()
    private struct Entry: Hashable { var pass: Int, length: Int, starts: [Int] }
    private var seen: Set<Entry> = []
    /// One text as drawn in a pass: the offset of each line's first character, and how many characters it has. Every text is kept: two
    /// on one line each have the same starts.
    func add(pass: Int, starts: [Int], length: Int) { _ = lock.withLock { seen.insert(Entry(pass: pass, length: length, starts: starts)) } }
    func texts(pass: Int) -> [(starts: [Int], length: Int)] { lock.withLock { seen.filter { $0.pass == pass }.map { ($0.starts, $0.length) } } }
}

/// Which draw of the screen this is. Changing it changes the renderer itself, so SwiftUI has to draw every text again.
@MainActor @Observable final class SpyPass { var n = 1 }

private struct SpyHost<V: View>: View {
    var content: V
    var log: LineBreakLog
    var pass: SpyPass
    var body: some View { content.textRenderer(LineBreakSpy(log: log, pass: pass.n)) }
}

struct LineBreakSpy: TextRenderer {
    let log: LineBreakLog
    let pass: Int

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let lines = layout.map { line in line.flatMap { $0.characterIndices } }
        if let first = lines.joined().min(), let last = lines.joined().max() {
            log.add(pass: pass, starts: lines.compactMap { $0.min() }.map { first.distance(to: $0) }.sorted(), length: first.distance(to: last) + 1)
        }
        for line in layout { context.draw(line) }
    }
}

@MainActor enum SplitWordCheck {
    /// Where `text`, drawn with these line starts, breaks inside a word: "optimizati | ons".
    nonisolated static func splits(_ text: String, starts: [Int]) -> [String] {
        let c = Array(text)
        return starts.compactMap { s in
            guard s > 0, s < c.count, !c[s - 1].isWhitespace, !c[s].isWhitespace, !LineFit.breaksAfter.contains(c[s - 1]) else { return nil }
            let from = c[..<s].lastIndex(where: \.isWhitespace).map { $0 + 1 } ?? 0
            let to = c[s...].firstIndex(where: \.isWhitespace) ?? c.count
            return String(c[from..<s]) + " | " + String(c[s..<to])
        }
    }

    /// Hosts `view` in a pose, taller than the panel so a scrolling screen draws all of it, and returns every text's line breaks.
    static func lines(on view: some View, pose: String, type: UIContentSizeCategory, model: AppModel) async -> [(starts: [Int], length: Int)]? {
        let log = LineBreakLog(), pass = SpyPass()
        guard let r = await FoldHost.renderView(SpyHost(content: view, log: log, pass: pass), pose: HarnessPose.named(pose), type: type, model: model, heightScale: 8)
        else { return nil }
        defer { FoldHost.dispose(r) }
        // Only the settled screen counts: the first pass is laid out before a column's width is known. Flipping the appearance did not draw
        // the texts again (run 53068155461: nothing logged on any screen), so a second pass changes the renderer, and a snapshot makes the
        // screen draw now.
        let first = log.texts(pass: 1).count
        pass.n = 2
        r.window.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(500))
        let redrawn = log.texts(pass: 2).count
        let size = r.controller.view.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        _ = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            r.controller.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        try? await Task.sleep(for: .milliseconds(300))
        let texts = log.texts(pass: 2)
        if texts.isEmpty {
            Issue.record("the renderer saw no text in \(pose) \(type.rawValue): first pass \(first), second pass \(redrawn), after the snapshot 0, view \(size)")
        }
        return texts
    }

    /// `WordFitText` and `WholeWordText` also draw the sizes and cuts they did not pick, clipped to nothing in a zero-wide box: almost every
    /// letter is on a line of its own. Those are not on screen, so they do not count.
    nonisolated static func isCollapsed(starts: [Int], length: Int) -> Bool { length > 3 && starts.count * 2 > length }

    /// Fails for each of `strings` that the screen split, or never drew. Strings are told apart by length, so give them different lengths.
    static func require(_ strings: [String], in texts: [(starts: [Int], length: Int)], _ screen: String) {
        for s in strings {
            let drawn = texts.filter { $0.length == s.count && !isCollapsed(starts: $0.starts, length: $0.length) }
            #expect(!drawn.isEmpty, "\(screen): not drawn: \(s) (\(s.count)); drawn lengths \(texts.map(\.length).sorted())")
            for t in drawn { #expect(splits(s, starts: t.starts).isEmpty, "\(screen): split \(splits(s, starts: t.starts)), lines start at \(t.starts)") }
        }
    }
}
