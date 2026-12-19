import UIKit
import Observation

/// bug-160: how many haptics each gesture asked the system for, shown in Settings on TestFlight and development builds, so a
/// tester can tell "fired but too soft" (the count rises, nothing felt) from "never fired" (the count stays put).
@MainActor @Observable
final class HapticLog {
    static let shared = HapticLog()
    private(set) var counts: [String: Int] = [:]
    func note(_ key: String) { counts[key, default: 0] += 1 }
    var summary: String {
        "Swipes \(counts["swipe", default: 0]), taps \(counts["tile", default: 0]), add pops \(counts["pop", default: 0]), test \(counts["test", default: 0])"
    }
}

/// Scan and Add feedback (handoff/0.5.0-scan-haptics.md). Light touches only, no sound, nothing on a loop.
/// Reduce Motion does not silence haptics: it is about movement on screen, and the system Haptics switch (Settings > Sounds
/// & Haptics) already turns them all off (m-motion-haptics-2-reduce-motion). `Throttle` is split out so the 400 ms rule is unit-testable.
struct HapticThrottle {
    var minGap: TimeInterval = 0.4
    private var last: Date?
    /// True (and records the time) when enough time has passed since the last allowed haptic.
    mutating func allow(at now: Date = .now) -> Bool {
        if let last, now.timeIntervalSince(last) < minGap { return false }
        last = now
        return true
    }
    /// A deck swipe the player began (`from` is the card when the drag started; nil when the scroll came from code) that came
    /// to rest on another card.
    static func swipeLanded(from: String?, on: String?) -> Bool { from != nil && from != on }
    /// bug-180: a touch begins a deck swipe from rest and also while a scroll is still in flight (a quick second flick).
    /// Moving into the interacting phase from itself is not a new touch.
    static func swipeBegins(oldIsIdle: Bool, oldIsMoving: Bool) -> Bool { oldIsIdle || oldIsMoving }
    /// bug-160: the card can change while the scroll is still coming to rest, before the idle phase, so a swipe fires the moment its
    /// card changes and the idle check only fires what that missed. Never twice for one swipe.
    static func swipeShouldFire(from: String?, on: String?, alreadyFired: Bool) -> Bool { !alreadyFired && swipeLanded(from: from, on: on) }
}

@MainActor
enum Haptics {
    private static var recognised = HapticThrottle()
    private static let enabled = true

    /// A newly recognised title in the camera: light impact, at most one per 400 ms.
    static func recognisedTitle() {
        guard enabled, recognised.allow() else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    /// Voice start and stop.
    static func voiceEdge() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    /// A match ticked or unticked in results.
    static func selection() {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    private static var lastPop = Date.distantPast
    /// Add pop: light at the first tile's peak, soft for later tiles at most every 120 ms.
    static func pop(first: Bool) {
        guard enabled, Date.now.timeIntervalSince(lastPop) >= (first ? 0 : 0.12) else { return }
        lastPop = .now
        HapticLog.shared.note("pop")
        UIImpactFeedbackGenerator(style: first ? .light : .soft).impactOccurred()
    }
    private static var turns = HapticThrottle(minGap: 0.12)
    /// A page turn in Book that the player chose (m-motion-haptics-1-touch): one soft tap, at most every 120 ms.
    static func pageTurn() {
        guard enabled, turns.allow() else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
    }
    /// A hero deck card settling after the player's own swipe: one selection tick, at most every 120 ms (shares the turn throttle).
    static func cardSettled() {
        guard enabled, turns.allow() else { return }
        HapticLog.shared.note("swipe")
        // A light impact, not a selection tick: Terry felt nothing on his Duo from the tick (beta 4, bug-160), while the Add pop,
        // a light impact, he did feel. Prepared first so the engine is awake.
        // bug-180: one generator kept ready between swipes; a new one made and fired in the same breath can drop the tap on a fast flick.
        swipeGenerator.impactOccurred(intensity: 0.8)
        swipeGenerator.prepare()
    }
    private static let swipeGenerator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    /// Opening a game from the Library: one light tap (bug-160: there was none).
    static func tileTap() {
        guard enabled else { return }
        HapticLog.shared.note("tile")
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        g.impactOccurred(intensity: 0.8)
    }
    /// Settings' "Feel a tap" row: the same light impact, on demand, whatever the gesture.
    static func test() {
        HapticLog.shared.note("test")
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        g.impactOccurred(intensity: 0.8)
    }
    static func success() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func warning() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
