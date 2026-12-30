import Foundation

/// t-081-outer-cover-off-in-outside-build: one build-time switch for everything the outer cover adds. The internal build (Terry's and
/// Jun's TestFlight group, the simulator, development builds) leaves it on; the build outside players get is made with
/// PLAYSCRIBE_OUTER_COVER=NO (release.yml `outside_build`), which writes `PlayscribeOuterCover = NO` into Info.plist. With it off there
/// is no cover registration at all (root or scan-time), no tour step, no Outer display, Outer cover test or Outer display check rows,
/// and nothing here asks for the camera. Scan with camera keeps its own camera prompt: that is the Scan feature, not the cover.
enum OuterCoverBuild {
    /// Tests only: force the switch on or off.
    nonisolated(unsafe) static var override: Bool?

    static var enabled: Bool {
        if let override { return override }
        return enabled(plistValue: Bundle.main.object(forInfoDictionaryKey: "PlayscribeOuterCover"))
    }

    /// Off only for an explicit "NO"/"0"/"false"; a missing or unexpanded value (`$(PLAYSCRIBE_OUTER_COVER)`) leaves it on, as in the
    /// simulator and unit-test host.
    static func enabled(plistValue: Any?) -> Bool {
        switch plistValue {
        case let b as Bool: return b
        case let s as String: return !["no", "0", "false"].contains(s.lowercased())
        default: return true
        }
    }
}
