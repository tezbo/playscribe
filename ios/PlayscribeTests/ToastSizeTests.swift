import Foundation
import Testing
@testable import Playscribe

/// bug-236 (Jun, Aiko at the largest text): the "Added <game>, Undo" toast was four lines, 178 by 241 pt, over the Library heading and
/// the Checked line. The toast reads at most AX2, wraps whole words, and keeps its VoiceOver actions (B-8, AX5 gate).
struct ToastSizeTests {
    @Test func theToastIsCappedAtAX2AndStillWrapsWhole() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/RootView.swift")
        let s = try String(contentsOf: url, encoding: .utf8)
        #expect(s.contains(".dynamicTypeSize(...DynamicTypeSize.accessibility2)"), "the toast caps its own text size")
        #expect(s.contains("Text(toast.text).font(PlayscribeFont.subheadline).lineLimit(4).fixedSize(horizontal: false, vertical: true)"),
                "whole words, wrapping, never shrunk or cut mid-word (bug-218)")
        #expect(s.contains("Button(\"Dismiss\") { model.toastClear() }"), "VoiceOver keeps Dismiss and the action")
    }

    /// bug-236 pass bar (Iris): the art runs unbroken behind the toast. The clearance may not shorten the page.
    @Test func theClearanceInsetsTheContentAndDoesNotShortenThePage() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/RootView.swift")
        let s = try String(contentsOf: url, encoding: .utf8)
        #expect(s.contains(".safeAreaPadding(.bottom, pad)"), "the pad insets the scroll content")
        #expect(!s.contains(".padding(.bottom, pad)"), "a padded scroll view ends above the toast and shows page colour")
    }
}
