import SwiftUI
import UIKit

/// Reduce Motion in one place (m-motion-haptics-2-reduce-motion, T-4): anything that slides, scrolls by itself or springs is
/// instant or a cross-fade when the setting is on. Fades and in-place colour changes are not motion and keep their animation.
enum Motion {
    /// The system setting, for code with no view environment (a Task, a model call).
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }
    /// An animation that moves something across the screen (a programmatic scroll, an expanding list): nil, so instant,
    /// under Reduce Motion.
    static func moving(_ animation: Animation) -> Animation? { reduced ? nil : animation }
}

/// A panel or pill that slides in from an edge; a cross-fade under Reduce Motion.
private struct SlideTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var edge: Edge
    var fading: Bool

    func body(content: Content) -> some View {
        let slide: AnyTransition = fading ? .move(edge: edge).combined(with: .opacity) : .move(edge: edge)
        content.transition(reduceMotion ? .opacity : slide)
    }
}

extension View {
    /// `.transition(.move(edge:))` that honours Reduce Motion (a cross-fade instead).
    func slideTransition(_ edge: Edge, fading: Bool = false) -> some View { modifier(SlideTransition(edge: edge, fading: fading)) }
}
