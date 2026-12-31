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
    private var seen: [[Int]: Int] = [:]
    /// One text as drawn: the offset of each line's first character, and how many characters it has.
    func add(starts: [Int], length: Int) { lock.withLock { seen[starts] = max(seen[starts] ?? 0, length) } }
    var texts: [(starts: [Int], length: Int)] { lock.withLock { seen.map { ($0.key, $0.value) } } }
    func clear() { lock.withLock { seen = [:] } }
}

struct LineBreakSpy: TextRenderer {
    let log: LineBreakLog

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let lines = layout.map { line in line.flatMap { $0.characterIndices } }
        if let first = lines.joined().min(), let last = lines.joined().max() {
            log.add(starts: lines.compactMap { $0.min() }.map { first.distance(to: $0) }.sorted(), length: first.distance(to: last) + 1)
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
        let log = LineBreakLog()
        guard let r = await FoldHost.renderView(view.textRenderer(LineBreakSpy(log: log)), pose: HarnessPose.named(pose), type: type, model: model, heightScale: 8)
        else { return nil }
        defer { FoldHost.dispose(r) }
        // Only the settled screen counts: the first pass is laid out before a column's width is known. A text already drawn may not draw
        // again by itself, so the appearance flips, which redraws every one of them.
        log.clear()
        r.controller.overrideUserInterfaceStyle = r.controller.overrideUserInterfaceStyle == .light ? .dark : .light
        try? await Task.sleep(for: .milliseconds(800))
        return log.texts
    }

    /// Fails for each of `strings` that the screen split, or never drew. Strings are told apart by length, so give them different lengths.
    static func require(_ strings: [String], in texts: [(starts: [Int], length: Int)], _ screen: String) {
        for s in strings {
            let drawn = texts.filter { $0.length == s.count }
            #expect(!drawn.isEmpty, "\(screen): not drawn: \(s) (\(s.count)); drawn lengths \(texts.map(\.length).sorted())")
            for t in drawn { #expect(splits(s, starts: t.starts).isEmpty, "\(screen): split \(splits(s, starts: t.starts))") }
        }
    }
}
