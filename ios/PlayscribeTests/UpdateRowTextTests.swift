import Foundation
import Testing
@testable import Playscribe

/// s-06 (0.5.6): a game's update list rows lead with the patch name; the headline is second; a row is never blank; the PS5
/// line comes from the PS5 row's state only (spec acceptance 3); nothing is joined with a dot.
struct UpdateRowTextTests {
    private func release(name: String, headline: String?, ps5: PlatformStatus? = .live, verification: Verification = .official,
                         version: String? = nil, ps4: Bool? = nil) -> Release {
        let day = Date(timeIntervalSince1970: 1_789_516_800)   // 16 Sep 2026, UTC
        var platforms: [PlatformRelease] = []
        if let ps5 {
            platforms.append(PlatformRelease(platform: .ps5, status: ps5,
                                             version: version.map { Field(value: $0, verification: .official, sourceID: "s", checkedAt: day) },
                                             liveAt: ps5 == .live ? Field(value: day, verification: verification, sourceID: "s", checkedAt: day) : nil,
                                             verification: verification))
        }
        var r = Release(id: "g@\(name)", gameID: "g", displayName: name, kind: .patch, kindBasis: .inferred, announcedAt: day,
                        notes: [], sourceIDs: [], platforms: platforms, headline: headline)
        r.ps4 = ps4
        return r
    }

    @Test("Patch name first, headline second")
    func patchFirst() {
        let t = UpdateRowText(release(name: "Patch 1.7.3", headline: "Fixes and tuning"))
        #expect(t.title == "Patch 1.7.3")
        #expect(t.headline == "Fixes and tuning")
        #expect(t.status == "Out on PS5")
    }

    @Test("No patch name: the headline leads alone, never a blank row")
    func noPatchName() {
        let t = UpdateRowText(release(name: "  ", headline: "Seasonal rooms"))
        #expect(t.title == "Seasonal rooms")
        #expect(t.headline == nil)
        let neither = UpdateRowText(release(name: "", headline: nil))
        #expect(!neither.title.isEmpty)
    }

    @Test("A headline that repeats the patch name is not shown twice")
    func noRepeat() {
        let t = UpdateRowText(release(name: "Hotfix 1.7.1", headline: "hotfix 1.7.1"))
        #expect(t.headline == nil)
    }

    @Test("The PS5 line follows the PS5 row's state only, and never shows a version number")
    func ps5Line() {
        #expect(UpdateRowText(release(name: "P", headline: nil, version: "01.004.000")).status == "Out on PS5")
        #expect(UpdateRowText(release(name: "P", headline: nil, ps5: .announced)).status == "Announced for PS5")
        #expect(UpdateRowText(release(name: "P", headline: nil, ps5: .notPlanned)).status == "Not planned for PS5")
        #expect(UpdateRowText(release(name: "P", headline: nil, verification: .reported)).status == "Reported on PS5")
        #expect(UpdateRowText(release(name: "P", headline: nil, ps5: nil)).status == nil)
        let t = UpdateRowText(release(name: "Patch 1.7.3", headline: "Fixes", version: "01.004.000"))
        #expect(![t.title, t.headline ?? "", t.date, t.status ?? ""].contains { $0.contains("01.004.000") })
    }

    @Test("No dot separators in what the row shows or what VoiceOver reads")
    func noDots() {
        let r = release(name: "Patch 1.7.3", headline: "Fixes and tuning", ps4: true)
        let t = UpdateRowText(r)
        let spoken = UpdateRowLabel.spoken(t, unread: true, release: r)
        // This release has no notes, so the row says "No notes" after the headline (honest-miss state 1).
        #expect(spoken == "Patch 1.7.3, New, Fixes and tuning, No notes, \(t.spokenDate), Out on PS5, PS4 update")
        for s in [t.title, t.headline ?? "", t.date, t.status ?? "", spoken] { #expect(!s.contains("·")) } // dot-ok
    }

    /// Ezra's final strings (27 Nov): every row of the list shows the year, "16 Sep 2026" (UTC day), and VoiceOver reads it in full.
    @Test("The year shows on every row, and VoiceOver reads the month in full")
    func yearOnEveryRow() {
        let t = UpdateRowText(release(name: "Patch 1", headline: nil))
        #expect(t.date == "16 Sep 2026")
        #expect(t.spokenDate == "16 September 2026")
        let spoken = UpdateRowLabel.spoken(t, unread: false, release: release(name: "Patch 1", headline: nil))
        #expect(spoken.contains("16 September 2026") && !spoken.contains("16 Sep 2026"))
    }

    /// A PS4 patch on a PS5 row says "PS4 update, plays on PS5" where any other reported row says "Reported on PS5"; the chip would
    /// only repeat it, so neither the row nor VoiceOver says "PS4 update" twice.
    @Test("A PS4 patch on a PS5 row reads 'PS4 update, plays on PS5'")
    func ps4PlaysOnPS5() {
        let r = release(name: "Patch 1", headline: nil, verification: .reported, ps4: true)
        #expect(r.isPS4PlayingOnPS5)
        let t = UpdateRowText(r)
        #expect(t.status == "PS4 update, plays on PS5")
        let spoken = UpdateRowLabel.spoken(t, unread: false, release: r)
        #expect(spoken.hasSuffix("PS4 update, plays on PS5"))
        #expect(spoken.components(separatedBy: "PS4 update").count == 2, "said once")
        // Other reported rows, and a PS4 patch that is out on PS5, keep their words.
        #expect(UpdateRowText(release(name: "P", headline: nil, verification: .reported)).status == "Reported on PS5")
        #expect(UpdateRowText(release(name: "P", headline: nil, ps4: true)).status == "Out on PS5")
    }

    /// copy-update-list-year-and-reported (Ezra, 2 Dec): "Reported on PS5" is explained in place by one line, "Out on PS5" gets none,
    /// and a PS4 patch that plays on PS5 already says what it is. The row, the update page and VoiceOver use the same words.
    @Test("'Reported on PS5' carries 'Not confirmed by the publisher yet.'; 'Out on PS5' carries nothing")
    func reportedNote() {
        let reported = release(name: "Patch 2", headline: nil, verification: .reported)
        let t = UpdateRowText(reported)
        #expect(t.statusNote == "Not confirmed by the publisher yet.")
        #expect(UpdateRowLabel.spoken(t, unread: false, release: reported).hasSuffix("Reported on PS5, Not confirmed by the publisher yet."))
        #expect(PS5StatusLines(reported).spoken == "Reported on PS5. Not confirmed by the publisher yet.")
        #expect(UpdateRowText(release(name: "P", headline: nil)).statusNote == nil)
        #expect(PS5StatusLines(release(name: "P", headline: nil)).note == nil)
        #expect(UpdateRowText(release(name: "P", headline: nil, verification: .reported, ps4: true)).statusNote == nil)
        #expect(UpdateRowText(release(name: "P", headline: nil, ps5: .announced)).statusNote == nil)
        // An update out on PS5 whose number came from the PS5 build list says "Reported as 01.006.000 on PS5" on its page, so the
        // page explains it with the same line; its list row stays "Out on PS5" with no extra line.
        var build = release(name: "P", headline: nil)
        if let i = build.platforms.firstIndex(where: { $0.platform == .ps5 }) {
            build.platforms[i].version = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: .now)
        }
        #expect(PS5StatusLines(build).note == "Not confirmed by the publisher yet.")
        #expect(PS5StatusLines(build).spoken == "Out on PS5. Reported as 01.006.000 on PS5. Not confirmed by the publisher yet.")
        #expect(UpdateRowText(build).statusNote == nil)
        #expect(PS5StatusLines(release(name: "P", headline: nil, version: "01.004.000")).note == nil)
    }

    /// bug-078: where a headline shows, it is the feed's own words or nothing. The app never invents a filler such as
    /// "Fixes and tuning" for a release that has none.
    @Test("No invented headline filler in the app's views")
    func noInventedHeadline() throws {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe/UI")
        let files = try FileManager.default.contentsOfDirectory(at: ui, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        for f in files {
            let src = try String(contentsOf: f, encoding: .utf8)
            #expect(!src.contains("Text(\"Fixes and tuning\")"), "\(f.lastPathComponent) draws an invented headline")
        }
    }
}
