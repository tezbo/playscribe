import Testing
import Foundation
@testable import Playscribe

/// Honest-miss state 4 (design/honest-miss/spec.md): "Checked <time>" is always shown, relative under 24 h.
struct HonestMissCheckedTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func relativeUnder24Hours() {
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-30), now: now) == "just now")
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-12 * 60), now: now) == "12 min ago")
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-3 * 3600 - 20), now: now) == "3 hours ago")
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-3600 - 5), now: now) == "1 hour ago")
    }

    @Test func aDateAtOrPast24Hours() {
        let d = now.addingTimeInterval(-86_400)
        #expect(AppModel.checkedAgo(d, now: now) == d.localShortDay)
    }

    /// bug-104: one format on the game page, the Library's bar and the toast; never a clock time.
    @Test func oneFormatWithNoClockTime() {
        #expect(AppModel.checkedLabel(now.addingTimeInterval(-27 * 60), now: now) == "Checked 27 min ago")
        #expect(AppModel.checkedLabelSpoken(now.addingTimeInterval(-27 * 60), now: now) == "Checked 27 minutes ago")
        let old = now.addingTimeInterval(-3 * 86_400)
        let label = AppModel.checkedLabel(old, now: now)
        #expect(label == "Checked \(old.localShortDay)")
        #expect(!label.contains(":"), "no clock time")
        #expect(label.contains("2027") || label.contains("2026") || label.contains("2025") || label.contains("2024"), "the year is there")
    }

    @Test func sentenceHasNoPromiseAndCurlyFreeCopy() {
        let t = AppModel.checkedSentence(now.addingTimeInterval(-12 * 60), now: now)
        #expect(t == "Checked 12 min ago.")
        for w in ["soon", "will", "we’ll"] { #expect(!t.lowercased().contains(w)) }
    }
}

extension HonestMissCheckedTests {
    @MainActor @Test func theLibraryLineSaysWhenItChecked() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "libline-\(UUID().uuidString).json"))
        m.feedStatus = .updated(.now.addingTimeInterval(-12 * 60))
        #expect(m.feedStatusLine == "Checked for PS5 updates 12 min ago.")
        m.feedStatus = .offline(nil)
        #expect(m.feedStatusLine == "Offline")   // offline replaces it (E-1)
    }
}

extension HonestMissCheckedTests {
    @Test func spokenFormsAndTheListsDateForm() {
        #expect(AppModel.checkedAgoSpoken(now.addingTimeInterval(-12 * 60), now: now) == "12 minutes ago")
        #expect(AppModel.checkedAgoSpoken(now.addingTimeInterval(-3600), now: now) == "1 hour ago")
        let old = now.addingTimeInterval(-3 * 86_400)
        #expect(AppModel.checkedAgo(old, now: now) == old.localShortDay)   // with the year, like the list
        #expect(AppModel.checkedSentenceSpoken(now.addingTimeInterval(-12 * 60), now: now) == "Checked 12 minutes ago.")
    }
}
