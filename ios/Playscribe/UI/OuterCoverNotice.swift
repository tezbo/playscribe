import AVFoundation
import SwiftUI

/// s-tour-b-05 (Iris, spec-05.md; also the sheet for s-outer-cover-honest-explainer): the notice before the outer cover's camera
/// goes on. Built once: the tour's last step and the first switch-on in Settings show the sheet, and the footer under the Settings
/// switch shows its three lines with no buttons. Words are Ezra's signed finals (24 Dec); "device", never "phone".
enum OuterCoverNoticeCopy {
    static let heading = "Before you turn on the outer cover"
    static let lines = [
        "People near you can see the game you’re reading about.",
        "It needs the camera to keep the cover on. Nothing is recorded or uploaded.",
        "Keeping the camera on uses battery and can warm the device.",
    ]
    static let turnOn = "Turn on the outer cover"
    static let notNow = "Not now"
    // The camera was refused (Ezra's finals, 24 Dec): two short lines, then Open Settings and Not now. The switch stays off.
    static let deniedLines = [
        "The outer cover needs the camera, which is off for Playscribe.",
        "You can allow it in Settings. Nothing is recorded or uploaded.",
    ]
    static let openSettings = "Open Settings"
}

/// Where the notice was opened from. The tour's ends with it; Settings' leaves the person in Settings.
enum OuterNoticeSource: Equatable { case tour, settings }

extension AppModel {
    /// The tour's last step offers the outer cover only where the system offers the outer display (the Settings row's condition)
    /// and the build has the camera switch. Otherwise the step is skipped silently and the tour ends before it.
    var offersOuterCoverStep: Bool { OuterCoverBuild.enabled && OuterCoverAvailability.shared.seen && OuterCoverScope.showsReadingSection }

    var outerNoticeAccepted: Bool { data.outerNoticeAccepted == true }

    /// "Turn on the outer cover": the switch goes on and iPhone's own camera prompt follows. A refusal turns the switch back off
    /// (the words for that state are Ezra's to write; none are invented here).
    func acceptOuterNotice() {
        data.outerNoticeAccepted = true
        let source = outerNotice
        if AVCaptureDevice.authorizationStatus(for: .video) == .denied { outerNoticeDenied = true; return }
        outerNotice = nil
        UserDefaults.standard.set(true, forKey: ReadingCamera.key)
        guard AVCaptureDevice.authorizationStatus(for: .video) != .authorized else { return }
        Task {
            if !(await AVCaptureDevice.requestAccess(for: .video)) {
                UserDefaults.standard.set(false, forKey: ReadingCamera.key)
                outerNotice = source
                outerNoticeDenied = true
            }
        }
    }

    /// "Open Settings" on the refused-camera notice: iOS Settings, where the camera can be allowed. The switch stays off.
    func openCameraSettings() {
        outerNotice = nil; outerNoticeDenied = false
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    /// "Not now", a swipe down or the VoiceOver escape gesture: the switch stays off.
    func dismissOuterNotice() { outerNotice = nil; outerNoticeDenied = false }
}

/// The heading and the three lines, three separate paragraphs, no bullets and no icon that suggests a warning.
struct OuterCoverNoticeText: View {
    /// Which words to draw: all of them, only the first (heading, or the first refused-camera line), or the rest. Tabletop at accessibility
    /// sizes splits them: the view-only stage cannot scroll, so only the first fits there and the rest reads in the lower half.
    enum Part { case all, head, rest }
    var heading = true
    var onStage = false
    var denied = false
    var part: Part = .all
    private var primary: Color { onStage ? .white : PlayscribeRole.textPrimary }
    private var secondary: Color { onStage ? .white.opacity(0.85) : PlayscribeRole.textSecondary }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if denied {
                let lines = OuterCoverNoticeCopy.deniedLines
                let shown: [String] = part == .head ? Array(lines.prefix(1)) : part == .rest ? Array(lines.dropFirst()) : lines
                ForEach(shown, id: \.self) { line in
                    Text(line).font(PlayscribeFont.body).foregroundStyle(primary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if heading, part != .rest {
                    Text(OuterCoverNoticeCopy.heading).font(PlayscribeFont.title3.weight(.bold)).foregroundStyle(primary)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                }
                if part != .head {
                    ForEach(Array(OuterCoverNoticeCopy.lines.enumerated()), id: \.offset) { i, line in
                        Text(line).font(PlayscribeFont.body).foregroundStyle(heading ? primary : secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("outerNoticeLine\(i)")   // the tour gate reads them before Turn on (bug-226)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OuterCoverNoticeButtons: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 8) {
            Button { if model.outerNoticeDenied { model.openCameraSettings() } else { model.acceptOuterNotice() } } label: {
                Text(model.outerNoticeDenied ? OuterCoverNoticeCopy.openSettings : OuterCoverNoticeCopy.turnOn).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14))
            .foregroundStyle(PlayscribeRole.onAction)
            .accessibilityIdentifier("outerNoticeTurnOn")
            .accessibilityShowsLargeContentViewer()
            Button { model.dismissOuterNotice() } label: {
                Text(OuterCoverNoticeCopy.notNow).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("outerNoticeNotNow")
            .accessibilityShowsLargeContentViewer()
        }
    }
}

/// The sheet, by pose (spec-05): drawn over the app from the container and its reserved regions, never from the device.
struct OuterCoverNoticePanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var duo: DuoContext

    private var trailingInset: CGFloat { duo.safeArea.trailing + 16 }
    /// Book: the page gap right of the division, the right page only. Open: centred, or the trailing pane if a division is active.
    private var pageLeading: CGFloat? { duo.division.map { $0.maxX + DuoContext.hingeGap } }

    var body: some View {
        if model.outerNotice != nil {
            ZStack {
                // The dimmer takes no touches in Tabletop, where the stage stays view only (G-4); elsewhere it only dims.
                Color.black.opacity(0.4).ignoresSafeArea().allowsHitTesting(duo.pose != .tabletop)
                layout
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { model.dismissOuterNotice() }
            .transition(.opacity)
            .zIndex(7)
        }
    }

    @ViewBuilder private var layout: some View {
        switch duo.pose {
        case .tabletop where duo.division != nil: tabletop(fold: duo.division!)
        case .book where pageLeading != nil: rightPage(leading: pageLeading!)
        case .flat:
            if let leading = pageLeading { rightPage(leading: leading) } else { centred }
        default:
            if duo.isLandscape { closedLandscape } else { bottomSheet }
        }
    }

    private var scrollText: some View {
        ScrollView { OuterCoverNoticeText(denied: model.outerNoticeDenied).padding(.bottom, 8) }.scrollIndicators(.hidden)
    }

    /// bug-226: at accessibility sizes the words and the two buttons are one scroll, the words first, so all three warnings are read before
    /// either button can be reached (and VoiceOver reads them first). At standard sizes the text scrolls over buttons that stay pinned.
    @ViewBuilder private var textAndButtons: some View {
        if splitsWords {
            ScrollView {
                VStack(spacing: 16) { OuterCoverNoticeText(denied: model.outerNoticeDenied); OuterCoverNoticeButtons() }.padding(.bottom, 8)
            }.scrollIndicators(.hidden)
        } else {
            VStack(spacing: 12) { scrollText; OuterCoverNoticeButtons() }
        }
    }

    private func card<C: View>(_ content: C) -> some View {
        content
            .padding(20)
            .background(PlayscribeRole.bg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .dynamicTypeSize(...DynamicTypeSize.accessibility5)
    }

    /// Closed portrait: the medium detent, large at AX3 and up. The text scrolls, the buttons stay pinned and stacked.
    private var bottomSheet: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            card(textAndButtons)
                .frame(maxHeight: duo.size.height * (typeSize >= .accessibility3 ? 0.9 : 0.58))
                .padding(.horizontal, 8).padding(.bottom, 8)
        }
    }

    /// Closed landscape: the text scrolls on the leading side, the buttons stack in a trailing column clear of the rail.
    private var closedLandscape: some View {
        card(Group {
            if splitsWords { textAndButtons } else {
                HStack(alignment: .top, spacing: 20) {
                    scrollText
                    OuterCoverNoticeButtons().frame(width: 240)
                }
            }
        })
        .frame(maxHeight: duo.size.height - 24)
        .padding(.leading, 16).padding(.trailing, trailingInset)
    }

    private func rightPage(leading: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0).frame(width: leading)
            card(textAndButtons)
                .frame(maxHeight: duo.size.height * 0.8)
                .padding(.trailing, trailingInset)
        }
    }

    private var centred: some View {
        card(textAndButtons)
            .frame(maxWidth: 540, maxHeight: duo.size.height * 0.8)
            .padding(.horizontal, 16)
    }

    private var splitsWords: Bool { typeSize.isAccessibilitySize }

    /// Tabletop: the heading and lines on the stage (view only, over a scrim for 4.5:1), both buttons stacked in the lower half.
    private func tabletop(fold: CGRect) -> some View {
        ZStack {
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [.black.opacity(0.98), .black.opacity(0.98)], startPoint: .top, endPoint: .bottom)
                    ScrollView { OuterCoverNoticeText(onStage: true, denied: model.outerNoticeDenied, part: splitsWords ? .head : .all).padding(20) }.scrollIndicators(.hidden)
                        // The stage runs under the status bar (ignoresSafeArea), so the words start below it, never under the clock (AX5 still, 53d7565a run).
                        .padding(.top, duo.safeArea.top)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                .frame(height: fold.minY)
                .allowsHitTesting(false)
                .accessibilityElement(children: .contain)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    VStack(spacing: 8) {
                        // Accessibility sizes: the stage cut the explainer, so everything after its first words reads here, scrolling,
                        // with the buttons pinned under it (Quinn, AX5 Tabletop).
                        if splitsWords {
                            // bug-226: the buttons end the same scroll, so the warnings are read before either can be tapped.
                            ScrollView {
                                VStack(spacing: 16) {
                                    OuterCoverNoticeText(heading: false, denied: model.outerNoticeDenied, part: .rest)
                                    OuterCoverNoticeButtons()
                                }
                            }.scrollIndicators(.hidden)
                        } else {
                            OuterCoverNoticeButtons()
                        }
                    }
                    .padding(16)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    Spacer(minLength: 0).frame(width: TabletopRail.width)
                }
                .frame(height: max(0, duo.size.height - fold.maxY), alignment: .center)
                .background(PlayscribeRole.bg.ignoresSafeArea(edges: .bottom))
            }
        }
    }
}
