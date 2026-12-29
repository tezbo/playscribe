import Testing
import Foundation
@testable import Playscribe

/// t-081: the build outside players get is made with PLAYSCRIBE_OUTER_COVER=NO. With the switch off no outer cover control may show:
/// no tour step, no Settings rows, no scan-time or root cover registration, no reading camera.
@Suite(.serialized) struct OuterCoverBuildTests {
    @Test func theSwitchReadsTheBuildSettingAndFailsOpenOnlyWhenItIsMissing() {
        #expect(!OuterCoverBuild.enabled(plistValue: "NO"))
        #expect(!OuterCoverBuild.enabled(plistValue: "no"))
        #expect(!OuterCoverBuild.enabled(plistValue: "0"))
        #expect(!OuterCoverBuild.enabled(plistValue: false))
        #expect(OuterCoverBuild.enabled(plistValue: "YES"))
        #expect(OuterCoverBuild.enabled(plistValue: nil), "the simulator and unit-test host carry no value")
        #expect(OuterCoverBuild.enabled(plistValue: "$(PLAYSCRIBE_OUTER_COVER)"))
    }

    @Test func withTheSwitchOffNoOuterCoverControlShows() {
        OuterCoverBuild.override = false
        defer { OuterCoverBuild.override = nil }
        OuterCoverAvailability.shared.seen = true
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "outer-off-\(UUID().uuidString).json"))
        #expect(!m.offersOuterCoverStep, "no outer cover step ends the tour")
        #expect(!OuterCoverScope.showsReadingSection, "no Outer cover test rows or reading camera")
        #expect(!BuildChannel.showsOuterCoverCheck, "no Outer display check")
        #expect(!OuterCoverBuild.enabled)
    }

    @Test func withTheSwitchOnTheBuildKeepsEverythingItHad() {
        OuterCoverBuild.override = true
        defer { OuterCoverBuild.override = nil }
        OuterCoverAvailability.shared.seen = true
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "outer-on-\(UUID().uuidString).json"))
        #expect(m.offersOuterCoverStep == OuterCoverScope.showsReadingSection)
        #expect(OuterCoverBuild.enabled)
    }

    @Test func theOutsideBuildsCameraWordsNameScanningOnly() throws {
        let yml = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("project.yml"), encoding: .utf8)
        let line = try #require(yml.split(separator: "\n").first { $0.contains("PLAYSCRIBE_CAMERA_PURPOSE_OUTSIDE:") })
        #expect(!line.lowercased().contains("outer") && !line.lowercased().contains("test build"), "no outer cover words where the cover is off")
        #expect(line.contains("read game titles"))
        #expect(yml.contains("Set :NSCameraUsageDescription $PLAYSCRIBE_CAMERA_PURPOSE_OUTSIDE"))
    }

    @Test func theSourceGatesEveryOuterCoverSurfaceOnTheSwitch() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe")
        let cover = try String(contentsOf: root.appendingPathComponent("UI/OuterCover.swift"), encoding: .utf8)
        let settings = try String(contentsOf: root.appendingPathComponent("UI/SettingsView.swift"), encoding: .utf8)
        #expect(cover.contains("if !OuterCoverBuild.enabled {"), "the root cover registration")
        #expect(cover.contains("if OuterCoverBuild.enabled, OuterCoverScope.scannerKinds"), "the scan-time cover")
        #expect(settings.contains("outerAvail.seen && OuterCoverBuild.enabled"), "the Outer display row")
    }

    /// t-081: Video lab, Haptics check and Team alerts share `showsTeamAlerts`, Crash the app has `showsCrashTest`.
    @Test func theOutsideBuildShowsNoTeamOnlySection() {
        OuterCoverBuild.override = false
        defer { OuterCoverBuild.override = nil }
        #expect(!BuildChannel.showsTeamAlerts)
        #expect(!BuildChannel.showsCrashTest)
        OuterCoverBuild.override = true
        #expect(BuildChannel.isOutside == false)
    }
}
