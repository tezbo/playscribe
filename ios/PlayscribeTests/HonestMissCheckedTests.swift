import Testing
import Foundation
@testable import Playscribe

/// Honest-miss state 4 (design/honest-miss/spec.md): "Checked <time>" is always shown, relative under 24 h.
struct HonestMissCheckedTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func relativeUnder24Hours() {
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-30), now: now) == "just now")
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-12 * 60), now: now) == "12 min ago")
        #expect(AppModel.checkedAgo(now.addingTimeInterval(-3 * 3600 - 20), now: now) == "3 h ago")
    }

    @Test func aDateAtOrPast24Hours() {
        let d = now.addingTimeInterval(-86_400)
        #expect(AppModel.checkedAgo(d, now: now) == d.localDayMonth)
    }

    @Test func sentenceHasNoPromiseAndCurlyFreeCopy() {
        let t = AppModel.checkedSentence(now.addingTimeInterval(-12 * 60), now: now)
        #expect(t == "Checked 12 min ago.")
        for w in ["soon", "will", "we’ll"] { #expect(!t.lowercased().contains(w)) }
    }
}
