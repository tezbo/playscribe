import Foundation
import Testing
@testable import Playscribe

/// Quinn on #724: at AX5 in Book the News error wrapped inside a word ("connectio / n and try again"), because Retry shared its row
/// and squeezed the text. Every one-line failure with a Retry now goes through RetryLine, which stacks at accessibility sizes.
struct RetryLineTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test func noFailureLineSharesARowWithItsRetry() throws {
        for file in ["NewsChapter.swift", "UpcomingView.swift"] {
            let s = try source(file)
            #expect(!s.contains("Spacer(minLength: 0)\n                    Button { Task { await UpcomingStore"), "\(file)")
            #expect(s.contains("RetryLine(") || file == "NewsChapter.swift", "\(file)")
        }
        #expect(try source("NewsChapter.swift").contains("ax ? AnyLayout(VStackLayout"))
    }
}
