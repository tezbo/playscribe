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

    /// Each team section sits inside its gate, and the alert service hears about team alerts through the same one. What a gate that is off
    /// sends (team=false once, then nothing, even if Team alerts was on before) is `PushRegistrarTests`.
    @Test func everyTeamSectionAndTheTeamFlagReadTheGate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe")
        let settings = try String(contentsOf: root.appendingPathComponent("UI/SettingsView.swift"), encoding: .utf8)
        for title in ["Video lab (", "Haptics check (", "Team alerts ("] {
            let header = try #require(settings.range(of: "Text(\"\(title)"), "\(title) is gone or renamed")
            let before = settings[..<header.lowerBound]
            let gate = try #require(before.range(of: "if BuildChannel.showsTeamAlerts {", options: .backwards), "\(title) has no gate")
            // One section between the gate and its header: a second one would mean this header sits outside.
            #expect(before[gate.upperBound...].components(separatedBy: "Section {").count == 2, "\(title)")
        }
        #expect(settings.contains("if BuildChannel.showsCrashTest { CrashTestSection() }"))
        #expect(settings.components(separatedBy: "CrashTestSection()").count == 2, "shown in one place only")
        let service = try String(contentsOf: root.appendingPathComponent("Services/NotificationService.swift"), encoding: .utf8)
        #expect(service.contains("showsTeamForTests ?? BuildChannel.showsTeamAlerts }"))
        #expect(service.contains("private static var showsTeam: Bool { BuildChannel.showsTeamAlerts }"))
    }
}
