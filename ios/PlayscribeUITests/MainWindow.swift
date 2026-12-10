import XCTest

/// The outer-display cover (#916, on by default) is a scene accessory: while the Duo is open the app has a second window, on the
/// outer display, and `windows.firstMatch` returned it. Every Book and Tabletop test then measured a 678 x 466 window with the
/// inner display active (iOS UI on main at 4bbca33, run 48460541368: "the synthetic fold needs the inner display; this window is
/// 678x466"). The app's own window is the largest one: the inner display while open, the only one while closed.
extension XCUIApplication {
    @MainActor
    var mainWindow: XCUIElement {
        let all = windows.allElementsBoundByIndex
        guard all.count > 1 else { return windows.firstMatch }
        let frames = all.map(\.frame)
        let best = frames.indices.max { frames[$0].width * frames[$0].height < frames[$1].width * frames[$1].height } ?? 0
        print("mainWindow: \(all.count) windows \(frames.map { "\(Int($0.width))x\(Int($0.height))" }), using \(Int(frames[best].width))x\(Int(frames[best].height))")
        return all[best]
    }
}
