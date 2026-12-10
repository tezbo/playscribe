import Foundation
import Testing
@testable import Playscribe

/// bug-inline-video-voiceover-stray-iframe: inline, VoiceOver reached YouTube's iframe pieces (a 12 x 12 "Show player controls",
/// a caption line). Both inline players put InlineVideoSurface over the web view: one player element with the transport as
/// actions. The Duo `inline` scenario checks the real tree; this keeps either player from going back to the bare web view.
struct InlineVideoVoiceOverTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test(arguments: ["PlayerView.swift", "GameBookParts.swift"])
    func inlinePlayersUseTheSurface(file: String) throws {
        let s = try source(file)
        #expect(s.contains("InlineVideoSurface(controller: controller, title:"), "\(file): the inline player must use InlineVideoSurface")
        #expect(!s.contains(".overlay { WebSurface(webView: controller.webView) }"), "\(file): a bare web view overlay exposes YouTube's iframe to VoiceOver")
    }

    @Test func surfaceHidesTheIframeAndCarriesTheTransport() throws {
        let s = try source("PlayerView.swift")
        let start = try #require(s.range(of: "struct InlineVideoSurface: View {"))
        let end = try #require(s.range(of: "struct WebSurface: UIViewRepresentable", range: start.upperBound..<s.endIndex))
        let body = String(s[start.lowerBound..<end.lowerBound])
        for needle in [".accessibilityHidden(true)", ".allowsHitTesting(false)", "accessibilityIdentifier(\"inlinePlayer\")",
                       ".accessibilityAction(.magicTap)", "accessibilityAdjustableAction", "\"Back 10 seconds\"", "\"Forward 10 seconds\"",
                       "\"Turn captions off\" : \"Turn captions on\""] {
            #expect(body.contains(needle), "InlineVideoSurface lacks \(needle)")
        }
    }
}
