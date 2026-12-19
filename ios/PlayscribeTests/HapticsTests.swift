import Testing
import Foundation
@testable import Playscribe

struct HapticsTests {
    @Test func throttleAllowsOnePer400ms() {
        var t = HapticThrottle()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let first = t.allow(at: t0)
        let at200 = t.allow(at: t0.addingTimeInterval(0.2))
        let at390 = t.allow(at: t0.addingTimeInterval(0.39))
        let at410 = t.allow(at: t0.addingTimeInterval(0.41))
        #expect(first && !at200 && !at390 && at410)
    }

    /// m-motion-haptics-1-touch: page turns and card ticks share a 120 ms gap, so a fast run of swipes never buzzes.
    @Test func turnThrottleAllowsOnePer120ms() {
        var t = HapticThrottle(minGap: 0.12)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let first = t.allow(at: t0)
        let at100 = t.allow(at: t0.addingTimeInterval(0.1))
        let at130 = t.allow(at: t0.addingTimeInterval(0.13))
        #expect(first && !at100 && at130)
    }

    /// Only a swipe the player began, ending on another card, ticks: not a swipe back to the same card, not a scroll from code.
    @Test func swipeTicksOnlyWhenThePlayerLandsOnAnotherCard() {
        #expect(HapticThrottle.swipeLanded(from: "a", on: "b"))
        #expect(!HapticThrottle.swipeLanded(from: "a", on: "a"))
        #expect(!HapticThrottle.swipeLanded(from: nil, on: "b"))
        // bug-160: one tick per swipe, whether the card changed before or after the scroll came to rest.
        #expect(HapticThrottle.swipeShouldFire(from: "a", on: "b", alreadyFired: false))
        #expect(!HapticThrottle.swipeShouldFire(from: "a", on: "b", alreadyFired: true), "never twice for one swipe")
        #expect(!HapticThrottle.swipeShouldFire(from: nil, on: "b", alreadyFired: false), "a move from code never ticks")
    }

    /// bug-180: a quick second flick takes hold while the first is still decelerating; it begins a new swipe, so it ticks.
    @Test func aFlickDuringADecelerationBeginsANewSwipe() {
        #expect(HapticThrottle.swipeBegins(oldIsIdle: true, oldIsMoving: false))
        #expect(HapticThrottle.swipeBegins(oldIsIdle: false, oldIsMoving: true), "a touch that takes hold of a scroll in flight")
        #expect(!HapticThrottle.swipeBegins(oldIsIdle: false, oldIsMoving: false), "tracking to interacting is the same touch")
        // The new swipe starts with a clean slate: from the card under the finger, nothing fired yet.
        #expect(HapticThrottle.swipeShouldFire(from: "b", on: "c", alreadyFired: false))
    }

    @MainActor @Test func everyGestureAsksForAHaptic() {
        // bug-160: the gestures Terry named each call one entry point that counts, so the Settings count can tell "never fired" apart.
        let log = HapticLog.shared
        let tiles = log.counts["tile", default: 0], swipes = log.counts["swipe", default: 0], tests = log.counts["test", default: 0]
        Haptics.tileTap()
        #expect(log.counts["tile", default: 0] == tiles + 1)
        Haptics.cardSettled()
        #expect(log.counts["swipe", default: 0] == swipes + 1)
        Haptics.test()
        #expect(log.counts["test", default: 0] == tests + 1)
    }
}
