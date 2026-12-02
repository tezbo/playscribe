import Foundation
import Testing

/// The Settings "Turn on alerts" row reads as tappable: action-colour text, no chevron, 44 pt row (N-1).
struct TurnOnAlertsAffordanceTests {
    @Test func theRowIsActionColourWithNoChevron() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/SettingsView.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(src.range(of: "Button(\"Turn on alerts\")"))
        let rest = String(src[start.lowerBound...])
        let end = try #require(rest.range(of: "turnOnAlerts"))
        let row = String(rest[..<end.upperBound])
        #expect(row.contains("foregroundStyle(PlayscribeRole.action)"))
        #expect(row.contains("minHeight: 52"))
        #expect(!row.contains("systemName: \"chevron"))
    }
}
