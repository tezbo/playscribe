import Testing
import UIKit
@testable import Playscribe

/// s-06-01-tokens: Iris's 0.6 light values (design/tokens-0.6-light-values.md). Ratios are the ones in her table.
struct RoleTokenTests {
    private func light(_ s: PlayscribeRole.Spec) -> UIColor { PlayscribeRole.resolved(s, light: true) }
    private func dark(_ s: PlayscribeRole.Spec) -> UIColor { PlayscribeRole.resolved(s, light: false) }
    private func ratio(_ a: PlayscribeRole.Spec, _ b: PlayscribeRole.Spec) -> Double { Contrast.ratio(light(a), light(b)) }

    @Test func lightHexValuesAreIrissTable() {
        let expected: [String: UInt32] = [
            "bg": 0xFBF4E6, "card": 0xF4EEE3, "chipFill": 0xEAE1D0, "textPrimary": 0x1B1822, "textSecondary": 0x5A5260,
            "textTertiary": 0x665E6B, "newText": 0xA04E0D, "newGraphic": 0xB45A12, "action": 0xA04E0D, "onAction": 0xFBF4E6,
            "link": 0xA04E0D, "selectedChipFill": 0xE3D2B3, "selectedChipText": 0x1B1822, "controlBorder": 0x857A68, "hairline": 0xCFC4B0,
        ]
        for (name, hex) in expected {
            let spec = PlayscribeRole.all.first { $0.name == name }
            #expect(spec?.light == hex, "\(name)")
        }
    }

    @Test func textMeetsFourPointFiveOnItsSurfaces() {
        let bg = PlayscribeRole.bgSpec, card = PlayscribeRole.cardSpec, chip = PlayscribeRole.chipFillSpec
        #expect(ratio(PlayscribeRole.textPrimarySpec, bg) >= 15.9)
        #expect(ratio(PlayscribeRole.textPrimarySpec, card) >= 15.1)
        for surface in [bg, card, chip] { #expect(ratio(PlayscribeRole.textSecondarySpec, surface) >= 5.7) }
        for surface in [bg, card] { #expect(ratio(PlayscribeRole.textTertiarySpec, surface) >= 4.9) }
        // #594 (Iris): tertiary is #665E6B in light so hint text on a chip clears 4.5:1 too (4.79:1 on chipFill).
        #expect(ratio(PlayscribeRole.textTertiarySpec, chip) >= 4.7)
        for surface in [bg, card, chip] { #expect(ratio(PlayscribeRole.newTextSpec, surface) >= 4.5) }
        #expect(ratio(PlayscribeRole.linkSpec, bg) >= 5.3)
        #expect(ratio(PlayscribeRole.selectedChipTextSpec, PlayscribeRole.selectedChipFillSpec) >= 11.7)
    }

    @Test func actionLabelAndGraphicsMeetTheirFloors() {
        #expect(ratio(PlayscribeRole.onActionSpec, PlayscribeRole.actionSpec) >= 5.3)
        // The unread star and dot are graphics: 3:1 is the floor, not 4.5:1.
        #expect(ratio(PlayscribeRole.newGraphicSpec, PlayscribeRole.bgSpec) >= 3)
        // Control boundaries need 3:1 against the surfaces they sit on.
        #expect(ratio(PlayscribeRole.controlBorderSpec, PlayscribeRole.bgSpec) >= 3.8)
        #expect(ratio(PlayscribeRole.controlBorderSpec, PlayscribeRole.cardSpec) >= 3.6)
    }

    /// #583, Iris 22 Nov: the tour ring was tan #CDB68D on cream, about 1.7:1. In light it is the action brown (as Skip tour),
    /// at least 3:1 as a graphic on every surface it can ring; dark keeps the tan.
    @Test func tourRingIsVisibleOnLight() {
        #expect(PlayscribeRole.tourRingSpec.light == PlayscribeRole.actionSpec.light)
        for surface in [PlayscribeRole.bgSpec, PlayscribeRole.cardSpec, PlayscribeRole.chipFillSpec] {
            #expect(ratio(PlayscribeRole.tourRingSpec, surface) >= 3, "\(surface.name)")
        }
        #expect(Contrast.ratio(dark(PlayscribeRole.tourRingSpec), UIColor(PlayscribeColor.vellum500)) == 1)
    }

    /// bug-290 (Iris): the chosen genre's name was the action brown on the selected fill, 3.94:1 in light. Every word on a chosen chip is
    /// 4.5:1 or better in both appearances, and the button with nothing chosen keeps the action colour.
    @Test func wordsOnAChosenChipAreReadable() {
        #expect(LibraryListControls.valueSpec(selected: false).name == PlayscribeRole.actionSpec.name)
        let fill = PlayscribeRole.selectedChipFillSpec
        #expect(ratio(PlayscribeRole.actionSpec, fill) < 4.5, "why the action brown is never text on this fill")
        // In dark the fill is ember at 22% over the page.
        let darkFill = over(dark(fill), dark(PlayscribeRole.bgSpec))
        for spec in [LibraryListControls.valueSpec(selected: true), PlayscribeRole.textSecondarySpec] {
            #expect(ratio(spec, fill) >= 4.5, "\(spec.name) in light")
            #expect(Contrast.ratio(dark(spec), darkFill) >= 4.5, "\(spec.name) in dark")
        }
    }

    /// `top` drawn over an opaque `under`.
    private func over(_ top: UIColor, _ under: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        top.getRed(&r, green: &g, blue: &b, alpha: &a)
        under.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r * a + r2 * (1 - a), green: g * a + g2 * (1 - a), blue: b * a + b2 * (1 - a), alpha: 1)
    }

    /// bug-292: a tag's words ("Announced") on the tag's own tint, on the page and on a card, in both appearances.
    /// bug-293: also the Library list's three status tags, and "Simulated".
    @MainActor @Test func tagWordsAreReadableOnTheirOwnTint() {
        let roles = OwnershipStatus.allCases.map { $0.tagRole } + [PlayscribeRole.tagTextSpec, PlayscribeRole.tagSimulatedSpec, PlayscribeRole.textSecondarySpec]
        for role in roles {
            for ground in [PlayscribeRole.bgSpec, PlayscribeRole.cardSpec] {
                for (words, page) in [(light(role), light(ground)), (dark(role), dark(ground))] {
                    #expect(Contrast.ratio(words, over(words.withAlphaComponent(0.16), page)) >= 4.5, "\(role.name) on \(ground.name)")
                }
            }
        }
    }

    /// bug-294 (Iris): the red row in the rail's list is readable in light and is still the system red in dark.
    @Test func theRailListsRedIsReadableInLight() {
        let red = UIColor(PlayscribeRole.destructive)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light), darkTraits = UITraitCollection(userInterfaceStyle: .dark)
        for ground in [PlayscribeRole.bgSpec, PlayscribeRole.cardSpec] {
            #expect(Contrast.ratio(red.resolvedColor(with: lightTraits), light(ground)) >= 4.5, "\(ground.name)")
        }
        #expect(Contrast.ratio(red.resolvedColor(with: darkTraits), UIColor.systemRed.resolvedColor(with: darkTraits)) == 1)
    }

    /// The day-one line on the update page ("Install this before you first play.") drew the raw ember on cream, 1.66:1 in light.
    @Test func theUpdatePageUsesNoRawEmber() throws {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Playscribe/UI/JournalView.swift")
        #expect(try !String(contentsOf: ui, encoding: .utf8).contains("PlayscribeColor.accent"))
    }

    @Test func emberIsNeverTextOnLight() {
        // #FFB04F on the light ground is about 1.7:1; no light role may be it.
        let ember = UIColor(hex: 0xFFB04F)
        #expect(Contrast.ratio(ember, light(PlayscribeRole.bgSpec)) < 2)
        for spec in PlayscribeRole.all { #expect(spec.light != 0xFFB04F, "\(spec.name)") }
    }

    @Test func newAndActionAreSeparateRolesThatShareDark() {
        #expect(PlayscribeRole.newTextSpec.name != PlayscribeRole.actionSpec.name)
        let a = dark(PlayscribeRole.newTextSpec), b = dark(PlayscribeRole.actionSpec), g = dark(PlayscribeRole.newGraphicSpec)
        #expect(Contrast.ratio(a, b) == 1 && Contrast.ratio(a, g) == 1)
    }

    @Test func darkValuesAreTheOldColours() {
        func rgb(_ c: UIColor) -> [Int] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b, a].map { Int(($0 * 1000).rounded()) }
        }
        #expect(rgb(dark(PlayscribeRole.bgSpec)) == rgb(UIColor(PlayscribeColor.ink950)))
        #expect(rgb(dark(PlayscribeRole.surfaceSpec)) == rgb(UIColor(PlayscribeColor.ink900)))
        #expect(rgb(dark(PlayscribeRole.cardSpec)) == rgb(UIColor(PlayscribeColor.ink800)))
        #expect(rgb(dark(PlayscribeRole.chipFillSpec)) == rgb(UIColor(PlayscribeColor.ink700)))
        #expect(rgb(dark(PlayscribeRole.textPrimarySpec)) == rgb(UIColor(PlayscribeColor.textPrimary)))
        #expect(rgb(dark(PlayscribeRole.actionSpec)) == rgb(UIColor(PlayscribeColor.accent)))
        #expect(rgb(dark(PlayscribeRole.onActionSpec)) == rgb(UIColor(PlayscribeColor.onAccent)))
        // The 0.5 dark checks: secondary on ink 7.91, ember on ink 10.59, button label on ember 9.45.
        let ink = dark(PlayscribeRole.bgSpec)
        #expect(Contrast.ratio(dark(PlayscribeRole.textSecondarySpec), ink) > 7)
        #expect(Contrast.ratio(dark(PlayscribeRole.actionSpec), ink) > 10)
        #expect(Contrast.ratio(dark(PlayscribeRole.onActionSpec), dark(PlayscribeRole.actionSpec)) > 9)
    }

    @Test func rolesFollowTheColourScheme() {
        let c = PlayscribeRole.uiColor(PlayscribeRole.bgSpec)
        let l = c.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let d = c.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        #expect(Contrast.ratio(l, d) > 10)
    }

    /// bug-084 (Iris): "Add to library" used the raw dark `PlayscribeColor.onAccent` on the light ember action fill, 2.96:1. A
    /// filled button follows the action role, so its label must be `PlayscribeRole.onAction` (cream on ember in light, 5.34:1;
    /// dark on accent in dark, 9.54:1), and the raw dark-on-accent colour is used only through a role.
    @Test func filledButtonsUseTheActionLabelRole() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Playscribe")
        let files = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        #expect(files.count > 50, "read the app sources")
        var unlabelled: [String] = [], rawOnAccent: [String] = []
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let code = line.components(separatedBy: "//").first ?? ""
                if code.contains(".borderedProminent"),
                   !lines[i..<min(lines.count, i + 4)].contains(where: { $0.contains("PlayscribeRole.onAction") }) {
                    unlabelled.append("\(file.lastPathComponent):\(i + 1)")
                }
                if code.contains("PlayscribeColor.onAccent"), !["Roles.swift", "PlayscribeBrand.swift"].contains(file.lastPathComponent) {
                    rawOnAccent.append("\(file.lastPathComponent):\(i + 1)")
                }
            }
        }
        #expect(unlabelled.isEmpty, "a filled button's label is PlayscribeRole.onAction: \(unlabelled)")
        #expect(rawOnAccent.isEmpty, "use PlayscribeRole.onAction, not the raw dark colour: \(rawOnAccent)")
        #expect(Contrast.ratio(light(PlayscribeRole.onActionSpec), light(PlayscribeRole.actionSpec)) >= 4.5)
        #expect(Contrast.ratio(dark(PlayscribeRole.onActionSpec), dark(PlayscribeRole.actionSpec)) >= 4.5)
    }
}
