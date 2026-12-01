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
        #expect(try source("GameBookParts.swift").contains(".copyablePS5Version(r)"))
        let helper = try source("CopyPS5Version.swift")
        #expect(helper.contains("Copy PS5 version"))
        #expect(helper.contains("UIPasteboard.general.string = v"))
    }
}
