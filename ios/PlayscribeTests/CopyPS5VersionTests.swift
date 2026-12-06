import Testing
import Foundation
@testable import Playscribe

struct CopyPS5VersionTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test func theUpdatePageStatusBlockOffersCopy() throws {
        #expect(try source("GameBookParts.swift").contains(".copyablePS5Version(r, model: model)"))
        #expect(try source("Actions.swift").contains("id: \"copyversion\", title: \"Copy PS5 version\""))
        let helper = try source("CopyPS5Version.swift")
        #expect(helper.contains("Copy PS5 version"))
        #expect(helper.contains("Copied \\(v)"))
    }

    /// Closed's update page has no More, so the copy glyph sits inline at the end of the version line (Iris, #731).
    @Test func closedUpdatePageHasAnInlineCopyGlyphOnTheVersionLine() throws {
        let page = try source("GameBookParts.swift")
        #expect(page.contains("duo.pose == .closed, status.version != nil, r.copyablePS5Version != nil"))
        #expect(page.contains(".accessibilityIdentifier(\"copyPS5Version\")"))
        #expect(page.contains("Image(systemName: \"doc.on.doc\")"))
    }
}
