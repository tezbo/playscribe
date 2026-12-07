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
        #expect(helper.contains("Copied \\(n)"))
        #expect(helper.contains("Not confirmed by the publisher."))
    }

    /// Closed's update page has no More, so the copy glyph sits inline at the end of the version line (Iris, #731).
    @Test func closedUpdatePageHasAnInlineCopyGlyphOnTheVersionLine() throws {
        let page = try source("GameBookParts.swift")
        #expect(page.contains("duo.pose == .closed, status.version != nil, r.copyablePS5Version != nil"))
        #expect(page.contains(".accessibilityIdentifier(\"copyPS5Version\")"))
        #expect(page.contains("Image(systemName: \"doc.on.doc\")"))
    }

    /// oia-0207-10: what is copied and what the toast says, by state. Live and official: the plain number. Build list (reported): the
    /// number with "Not confirmed by the publisher." Announced, press only or pending: nothing to copy.
    private func release(_ status: PlatformStatus, _ v: Verification, version: String?, source: String = "test") -> Release {
        let now = Date.now
        let ver = version.map { Field(value: $0, verification: v, sourceID: source, checkedAt: now) }
        let row = PlatformRelease(platform: .ps5, status: status, version: ver, liveAt: Field(value: now, verification: v, sourceID: source, checkedAt: now), verification: v)
        return Release(id: "r", gameID: "g", displayName: "Update", kind: .major, kindBasis: .studio, announcedAt: .now,
                       notes: [], sourceIDs: [], platforms: [row])
    }

    @Test func anOfficialLiveNumberCopiesPlainly() {
        let r = release(.live, .official, version: "01.006.000")
        #expect(r.copyablePS5Version == "01.006.000")
        #expect(r.copiedToastText == "Copied 01.006.000")
    }

    @Test func aBuildListNumberCopiesButSaysReported() {
        let r = release(.live, .reported, version: "01.006.000", source: PS5StatusLines.buildListSource)
        #expect(r.copyablePS5Version == "01.006.000")
        #expect(r.copiedToastText == "Copied 01.006.000. Not confirmed by the publisher.")
    }

    @Test func aNonLiveOrPressNumberOffersNoCopy() {
        #expect(release(.announced, .official, version: "01.007.000").copyablePS5Version == nil)
        #expect(release(.live, .reported, version: "01.007.000").copyablePS5Version == nil)
        #expect(release(.live, .official, version: nil).copyablePS5Version == nil)
    }
}
