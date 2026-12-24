// SPDX-License-Identifier: GPL-2.0-or-later
// Modified for oneUI for iOS, 2026-12-23: the refresh rates right below the screen area, in place of the 120 Hz switch; the display density and the orientation.

import AndariumCore
import SwiftUI
import UIKit

/// What Home's Display row and its sheet say of their own. The sheet's parts
/// keep their words (`ScreenAreaWords`, `RefreshRateWords`, `ResolutionWords`).
enum DisplayWords {
    static let title = String(localized: "Display")
    static let change = String(localized: "Change")
    static let changeAccessibility = String(localized: "Change display settings")
    static let footer = String(localized: "Takes effect at the next start.")

    /// The row's line under its title: "804 × 1748 · Whole screen · 60 Hz",
    /// the screen area only where the device offers the choice and the refresh
    /// rate the next start has (`AppModel.refreshRate`), then the density and
    /// the orientation where they are not the ones a new installation has.
    /// Nothing known: a blank that holds the line's height. A narrow line
    /// breaks after a dot, never inside a name.
    static func summary(
        layout: GuestDisplayLayout?, area: ScreenArea?, rate: RefreshRate?, density: DisplayDensity = .standard,
        orientation: GuestOrientation = .auto
    ) -> String {
        let names = names(area: area, rate: rate, density: density, orientation: orientation)
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
        let parts = [layout.map { ResolutionWords.pixels($0) }].compactMap { $0 } + names
        return parts.isEmpty ? "\u{00A0}" : ResolutionWords.joined(parts)
    }

    /// What VoiceOver reads for the row.
    static func spokenSummary(
        layout: GuestDisplayLayout?, area: ScreenArea?, rate: RefreshRate?, density: DisplayDensity = .standard,
        orientation: GuestOrientation = .auto
    ) -> String {
        ([title] + [layout.map { ResolutionWords.spokenPixels($0) }].compactMap { $0 }
            + names(area: area, rate: rate, density: density, orientation: orientation)).joined(separator: ", ")
    }

    private static func names(
        area: ScreenArea?, rate: RefreshRate?, density: DisplayDensity, orientation: GuestOrientation
    ) -> [String] {
        let all: [String?] = [
            area.map { ScreenAreaWords.name(of: $0) }, rate.map { RefreshRateWords.name(of: $0) },
            density == .standard ? nil : DensityWords.summary(of: density),
            orientation == .auto ? nil : OrientationWords.name(of: orientation),
        ]
        return all.compactMap { $0 }
    }
}

/// The guest's display, as a row of Virtual machine in the shape of its others:
/// the pixels the guest will get, where the device offers the choice
/// (`AppModel.offersScreenArea`) how much of the screen it takes, and the
/// refresh rate the next start has, with Change opening the sheet that changes
/// them (`DisplaySheet`). Every device has rates to choose from, so the capsule
/// never dims.
struct DisplayRow: View {
    static let symbol = "rectangle.inset.filled"

    @Environment(AppModel.self) private var model

    var body: some View {
        let layout = model.resolutionLayout
        let area = model.offersScreenArea ? model.screenAreaTicked : nil
        // Said with the pixels, once Home has read the window.
        let rate = layout == nil ? nil : model.refreshRate
        SystemRow(
            symbol: Self.symbol, title: DisplayWords.title,
            subtitle: DisplayWords.summary(
                layout: layout, area: area, rate: rate, density: model.shownDensity,
                orientation: model.guestOrientation),
            spoken: DisplayWords.spokenSummary(
                layout: layout, area: area, rate: rate, density: model.shownDensity,
                orientation: model.guestOrientation),
            button: SystemRowButton(
                title: DisplayWords.change, identifier: "home-display-change",
                accessibilityName: DisplayWords.changeAccessibility,
                inputLabels: [DisplayWords.change, DisplayWords.changeAccessibility],
                action: { model.sheet = .display }
            )
        )
        .id("display")
    }
}

/// The Display sheet as Home presents it. It places itself on a folding
/// display. While VoiceOver runs it has the full height alone, as Settings
/// over a session has.
struct PresentedDisplaySheet: View {
    let model: AppModel
    /// Read when the sheet comes up and whenever VoiceOver turns on or off
    /// while it is up.
    @State private var voiceOver: Bool

    init(model: AppModel) {
        self.model = model
        _voiceOver = State(initialValue: model.voiceOverRunning())
    }

    var body: some View {
        DisplaySheet(voiceOver: voiceOver)
            .environment(model)
            .foldSheet(model, fullHeight: voiceOver)
            .onReceive(NotificationCenter.default.publisher(
                for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
                voiceOver = model.voiceOverRunning()
            }
            // A change between reading it in `init` and listening above is not heard.
            .onAppear { voiceOver = model.voiceOverRunning() }
    }
}

/// What the sheet's "120 Hz" row says: the name and the note under it.
enum HighRefreshWords {
    static let title = String(localized: "120 Hz")
    static let note = String(localized: "Smoother motion, more battery use.")
}

/// What the sheet says of the refresh rates: the heading, a rate's name and the
/// line under it, and the note that says why no faster rate is listed.
enum RefreshRateWords {
    static let title = String(localized: "Refresh rate")
    static let screenShowsSixty = String(localized: "This screen shows at most 60 frames a second.")

    static func name(of rate: RefreshRate) -> String {
        switch rate {
        case .thirty: String(localized: "30 Hz")
        case .sixty: String(localized: "60 Hz")
        case .oneTwenty: HighRefreshWords.title
        }
    }

    static func line(of rate: RefreshRate) -> String {
        switch rate {
        case .thirty: String(localized: "Less heat, and the battery lasts longer.")
        case .sixty: String(localized: "Smooth motion, for everyday use.")
        case .oneTwenty: HighRefreshWords.note
        }
    }

    /// What VoiceOver reads for a choice.
    static func spokenChoice(_ rate: RefreshRate) -> String { [name(of: rate), line(of: rate)].joined(separator: ", ") }
}

/// What the sheet says of the display density: the heading, a density's name
/// and the line under it.
enum DensityWords {
    static let title = String(localized: "Display density")
    static let note = String(
        localized: "A display size chosen inside Android stays as it is, whatever is chosen here.")

    static func name(of density: DisplayDensity) -> String {
        switch density {
        case .small: String(localized: "Small")
        case .standard: String(localized: "Standard")
        case .large: String(localized: "Large")
        case .largest: String(localized: "Largest")
        }
    }

    /// How Home's row names it, where the word alone would not say of what.
    static func summary(of density: DisplayDensity) -> String {
        String(localized: "Density: \(name(of: density))")
    }

    static func line(of density: DisplayDensity) -> String {
        switch density {
        case .small: String(localized: "More fits on the screen.")
        case .standard: String(localized: "The size this screen is made for.")
        case .large: String(localized: "Close to the size of a large Android phone.")
        case .largest: String(localized: "Easier to read and to touch.")
        }
    }

    /// "272 dpi · 462 dp wide · More fits on the screen."
    static func caption(of density: DisplayDensity, dotsPerInch: Int?, width: Int?) -> String {
        let parts: [String?] = [
            dotsPerInch.map { ResolutionWords.dpi($0) }, width.map { String(localized: "\($0) dp wide") },
            line(of: density),
        ]
        return ResolutionWords.joined(parts.compactMap { $0 })
    }
}

/// What the sheet says of the orientation.
enum OrientationWords {
    static let title = String(localized: "Screen orientation")

    static func name(of orientation: GuestOrientation) -> String {
        switch orientation {
        case .auto: String(localized: "Automatic")
        case .portrait: String(localized: "Portrait")
        case .landscape: String(localized: "Landscape")
        }
    }

    static func line(of orientation: GuestOrientation) -> String {
        switch orientation {
        case .auto: String(localized: "Android turns with the device.")
        case .portrait: String(localized: "Android stays upright.")
        case .landscape: String(localized: "Android stays on its side, for videos and games.")
        }
    }
}

/// Change on the Display row: the screen area's choices for the display, each
/// with a picture of where Android goes and a line, then right below them the
/// refresh rates, with 120 Hz where the screen can show it at the display the
/// ticked choices give (`AppModel.highRefreshOffered(displaySize:)`), then
/// every resolution, the sharpest first, with its pixels for the area ticked
/// and its density. One Save keeps what was
/// changed and nothing else; all take effect when the guest next starts (the
/// sheet opens from Home, which shows only while no guest runs).
struct DisplaySheet: View {
    let voiceOver: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The screen area picked; nil until a row is.
    @State private var area: ScreenArea?
    /// The tick the display showed when the first screen area was picked. A pick is a change from it, whatever
    /// display the sheet is on by then (a phone that unfolds while the sheet is open ticks another row for the same
    /// stored value, and a pick made before is still a pick).
    @State private var baseline: ScreenArea?
    /// The resolution picked; nil until a row is. A scale and not a row, as the screen's choices can change under
    /// the sheet (a phone that unfolds).
    @State private var resolution: GuestDisplayScale?
    /// The refresh rate picked; nil until a row is.
    @State private var rate: RefreshRate?
    /// The density and the orientation picked; nil until a row is.
    @State private var density: DisplayDensity?
    @State private var orientation: GuestOrientation?
    @State private var detent = PresentationDetent.large
    /// VoiceOver has run with the sheet up.
    @State private var voiceOverRan = false

    /// The screen area ticked in the sheet; nil where the device offers no choice of it. A pick that the display
    /// in use does not list (Extend to bottom, picked on a display with a housing, and the phone unfolds) is shown
    /// as the row that stands for it there.
    private var shownArea: ScreenArea? {
        guard model.offersScreenArea, let display = model.screenAreaDisplay, let current = model.screenAreaTicked
        else { return nil }
        return area.map { $0.ticked(on: display, releaseHasHelper: model.displayEdges >= 1) } ?? current
    }

    /// The resolution ticked in the sheet, an index of the screen's choices.
    private var shownResolution: Int {
        resolution.map { model.resolutionChoices.index(nearest: $0) } ?? model.resolutionIndex
    }

    /// The refresh rate ticked in the sheet: the one picked, else the stored one, as the display the ticked choices
    /// give can show it. A 120 Hz that display cannot have reads as 60, and as 120 again once another display can.
    private var shownRate: RefreshRate {
        (rate ?? model.chosenRefreshRate).shown(highRefreshOffered: highRefreshOffered)
    }

    private var areaChanged: Bool { area != nil && area != baseline }
    private var resolutionChanged: Bool { shownResolution != model.resolutionIndex }
    /// The size in points of the display the ticked choices give, which the pixels of a row and the offer follow.
    private var shownPoints: CGSize? { shownArea.map { model.displayPoints(for: $0) } ?? model.displayPoints }
    /// Whether the 120 Hz row is drawn: it is on offer for the display the ticked choices give. A 12.9- or 13-inch
    /// iPad Pro has it at 1.5 and not at its native size, so ticking either shows or takes away the row.
    private var highRefreshOffered: Bool {
        let layout = model.resolutionLayout(of: model.resolutionChoices.scale(at: shownResolution), points: shownPoints)
        return model.highRefreshOffered(displaySize: layout.map { ($0.width, $0.height) })
    }
    /// A stored 120 Hz whose row is not drawn (the ticked choices give a display that cannot show it, or the screen
    /// changed under the sheet) reads as 60 and stays stored: 60 is then no change from it.
    private var rateChanged: Bool {
        shownRate != model.chosenRefreshRate.shown(highRefreshOffered: highRefreshOffered)
    }
    /// Why the list ends at 60 Hz, where the reason is the screen.
    private var saysScreenShowsSixty: Bool {
        !highRefreshOffered && model.screenMaximumFramesPerSecond < HighRefresh.minimumFramesPerSecond
    }
    /// The display's shorter side as the ticked choices give it, which the densities on offer follow.
    private var shownShorterSide: Double? { shownPoints.map { Double(min($0.width, $0.height)) } }
    private var shownDensity: DisplayDensity { (density ?? model.density).shown(points: shownShorterSide) }
    private var shownOrientation: GuestOrientation { orientation ?? model.guestOrientation }
    /// As for the rate: a stored density whose row is not drawn reads as the largest that is, and stays stored.
    private var densityChanged: Bool { shownDensity != model.density.shown(points: shownShorterSide) }
    private var orientationChanged: Bool { shownOrientation != model.guestOrientation }
    private var changed: Bool {
        areaChanged || resolutionChanged || rateChanged || densityChanged || orientationChanged
    }

    var body: some View {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let areas = model.offersScreenArea ? model.screenAreaDisplay.map(ScreenArea.choices(on:)) ?? [] : []
        // An iPad's sheet keeps the whole screen once VoiceOver ran with it up, as a phone's stays at full height.
        let page = voiceOver || (isPad && voiceOverRan)
        let rates = RefreshRate.choices(highRefreshOffered: highRefreshOffered)
        let densities = DisplayDensity.choices(points: shownShorterSide)
        let height = Self.height(
            areas: areas.count, rates: rates.count, rateNote: saysScreenShowsSixty,
            resolutions: model.resolutionChoices.count, others: densities.count + GuestOrientation.allCases.count)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let display = model.screenAreaDisplay, let shown = shownArea {
                        heading(ScreenAreaWords.title)
                        group { areaRows(areas, on: display, shown: shown) }
                            .padding(.bottom, 14)
                    }
                    heading(RefreshRateWords.title)
                    group { rateRows(rates) }
                        .padding(.bottom, saysScreenShowsSixty ? 0 : 14)
                    if saysScreenShowsSixty {
                        Text(RefreshRateWords.screenShowsSixty)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    }
                    heading(ResolutionWords.title)
                    group { resolutionRows() }
                        .padding(.bottom, 14)
                    heading(DensityWords.title)
                    group { densityRows(densities) }
                    Text(DensityWords.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                    heading(OrientationWords.title)
                    group { orientationRows() }
                    Text(DisplayWords.footer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(DisplayWords.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!changed)
                    .accessibilityIdentifier("display-save")
                }
            }
        }
        // A form sheet of its own height on an iPad. The system applies a new sizing to a sheet that is up only
        // when its detents change too.
        .presentationDetents(page ? [.large] : isPad ? [.height(height)] : [.medium, .large], selection: $detent)
        .presentationSizing(DisplaySheetSizing(page: page, height: height))
        // A stray swipe down loses nothing: Cancel is what drops the picks.
        .interactiveDismissDisabled(changed)
        // VoiceOver runs as the sheet opens or turns on with it up. A phone's sheet stays at the full height when
        // VoiceOver turns off again, until it is dragged down.
        .onChange(of: voiceOver, initial: true) { _, on in
            if on {
                detent = .large
                voiceOverRan = true
            }
        }
    }

    private func save() {
        // Read before any is kept: keeping one changes what is shown.
        let choices = model.resolutionChoices
        let picked = resolutionChanged ? choices.scale(at: shownResolution) : nil
        let refresh = rateChanged ? shownRate : nil
        let newDensity = densityChanged ? shownDensity : nil
        let newOrientation = orientationChanged ? shownOrientation : nil
        if let area, let baseline, let stored = ScreenArea.stored(picked: area, opened: baseline) {
            model.setScreenArea(stored)
        }
        if let picked { model.chooseResolution(picked) }
        if let refresh { model.setRefreshRate(refresh) }
        if let newDensity { model.density = newDensity }
        if let newOrientation { model.guestOrientation = newOrientation }
    }

    /// The bar and the margins are 72 points, a heading 30, a screen area's row 84, a refresh rate's, a
    /// resolution's, a density's and an orientation's 61, the note under the rates and the one under the densities
    /// 26, and the footer with the bottom margin 50.
    private static func height(areas: Int, rates: Int, rateNote: Bool, resolutions: Int, others: Int) -> CGFloat {
        let areaPart: CGFloat = areas > 0 ? 30 + CGFloat(areas) * 84 + 14 + 8 : 0
        let ratePart: CGFloat = 30 + CGFloat(rates) * 61 + 14 + 8 + (rateNote ? 26 : 0)
        let otherPart: CGFloat = 2 * (30 + 14 + 8) + 26 + CGFloat(others) * 61
        return min(72 + areaPart + ratePart + 30 + CGFloat(resolutions) * 61 + otherPart + 50, 820)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func group(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }

    // MARK: The screen area

    private func areaRows(_ choices: [ScreenArea], on display: ScreenAreaDisplay, shown: ScreenArea) -> some View {
        let helper = model.displayEdges >= 1
        return ForEach(choices, id: \.self) { choice in
            if choice != choices.first { Divider().padding(.leading, 76) }
            let available = ScreenArea.isAvailable(choice, on: display, releaseHasHelper: helper)
            Button {
                // The row that is ticked for the display now shown is where the person already is.
                guard choice != shown else { return }
                if baseline == nil { baseline = model.screenAreaTicked }
                area = choice
            } label: {
                areaRow(choice, on: display, available: available, selected: choice == shown)
            }
            .modifier(AreaRowButtonStyle(available: available))
            .disabled(!available)
            .accessibilityLabel(
                "\(ScreenAreaWords.name(of: choice)), "
                    + (available ? ScreenAreaWords.line(of: choice, on: display) : ScreenAreaWords.unavailable))
            // Voice Control matches what is drawn: "Tap Safe area" finds the row.
            .accessibilityInputLabels([ScreenAreaWords.name(of: choice)])
            .accessibilityAddTraits(choice == shown ? .isSelected : [])
            .accessibilityIdentifier("screen-area-choice-\(choice.rawValue)")
        }
    }

    private func areaRow(_ choice: ScreenArea, on display: ScreenAreaDisplay, available: Bool, selected: Bool) -> some View {
        // A row that cannot be picked has its picture and name dimmed, and not the line that says why.
        let dimmed = available ? 1.0 : 0.25
        return HStack(spacing: 16) {
            ScreenAreaDiagram(device: ScreenAreaDiagram.Device(model: model), area: choice)
                .opacity(dimmed)
            VStack(alignment: .leading, spacing: 2) {
                Text(ScreenAreaWords.name(of: choice)).foregroundStyle(.primary).opacity(dimmed)
                Text(available ? ScreenAreaWords.line(of: choice, on: display) : ScreenAreaWords.unavailable)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(Color.accentColor)
                .opacity(selected ? 1 : 0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }

    // MARK: The refresh rate

    /// A rate is a pick like the others: Save keeps it, Cancel drops it.
    private func rateRows(_ choices: [RefreshRate]) -> some View {
        let chosen = shownRate
        return ForEach(choices, id: \.self) { choice in
            if choice != choices.first { Divider().padding(.leading, 54) }
            Button { rate = choice } label: {
                choiceRow(
                    title: RefreshRateWords.name(of: choice), caption: RefreshRateWords.line(of: choice),
                    selected: choice == chosen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RefreshRateWords.spokenChoice(choice))
            // Voice Control matches the name alone, as it is on the screen.
            .accessibilityInputLabels([RefreshRateWords.name(of: choice)])
            .accessibilityAddTraits(choice == chosen ? .isSelected : [])
            .accessibilityIdentifier("refresh-rate-choice-\(choice.rawValue)")
        }
    }

    // MARK: The resolution

    private func resolutionRows() -> some View {
        let choices = model.resolutionChoices
        let chosen = shownResolution
        let points = shownPoints
        let order = Array((0..<choices.count).reversed())
        // A row takes everything from `choices`: the screen's list can shrink while a row of the old one is drawn.
        return ForEach(order, id: \.self) { index in
            if index != order.first { Divider().padding(.leading, 54) }
            let layout = model.resolutionLayout(of: choices.scale(at: index), points: points)
            let dotsPerInch = GuestDisplayLayout.dotsPerInch(
                factor: choices.scale(at: index).resolved(nativeScale: choices.nativeScale) ?? 1)
            Button { resolution = choices.scale(at: index) } label: {
                choiceRow(
                    title: layout.map { ResolutionWords.pixels($0) } ?? "\u{2014}",
                    caption: ResolutionWords.caption(dotsPerInch: dotsPerInch, end: choices.end(at: index)),
                    selected: index == chosen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                ResolutionWords.spokenChoice(layout: layout, dotsPerInch: dotsPerInch, end: choices.end(at: index)))
            .accessibilityAddTraits(index == chosen ? .isSelected : [])
            .accessibilityIdentifier("resolution-choice-\(index)")
        }
    }

    // MARK: The density and the orientation

    private func densityRows(_ choices: [DisplayDensity]) -> some View {
        let chosen = shownDensity
        let screen = model.resolutionChoices
        // The density of the resolution ticked above, which these multiply.
        let own = GuestDisplayLayout.dotsPerInch(
            factor: screen.scale(at: shownResolution).resolved(nativeScale: screen.nativeScale) ?? 1)
        let side = shownShorterSide
        return ForEach(choices, id: \.self) { choice in
            if choice != choices.first { Divider().padding(.leading, 54) }
            Button { density = choice } label: {
                choiceRow(
                    title: DensityWords.name(of: choice),
                    caption: DensityWords.caption(
                        of: choice, dotsPerInch: choice.applied(to: own), width: side.map { choice.width(points: $0) }),
                    selected: choice == chosen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([DensityWords.name(of: choice), DensityWords.line(of: choice)].joined(separator: ", "))
            .accessibilityInputLabels([DensityWords.name(of: choice)])
            .accessibilityAddTraits(choice == chosen ? .isSelected : [])
            .accessibilityIdentifier("density-choice-\(choice.rawValue)")
        }
    }

    private func orientationRows() -> some View {
        let choices = GuestOrientation.allCases
        let chosen = shownOrientation
        return ForEach(choices, id: \.self) { choice in
            if choice != choices.first { Divider().padding(.leading, 54) }
            Button { orientation = choice } label: {
                choiceRow(
                    title: OrientationWords.name(of: choice), caption: OrientationWords.line(of: choice),
                    selected: choice == chosen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                [OrientationWords.name(of: choice), OrientationWords.line(of: choice)].joined(separator: ", "))
            .accessibilityInputLabels([OrientationWords.name(of: choice)])
            .accessibilityAddTraits(choice == chosen ? .isSelected : [])
            .accessibilityIdentifier("orientation-choice-\(choice.rawValue)")
        }
    }

    /// A row of one choice among several: the tick, the choice and a line under it.
    private func choiceRow(title: String, caption: String, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .monospacedDigit()
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(.rect)
    }
}

/// The plain style for a screen area that can be picked. The plain style dims
/// the whole of a disabled button, so a row that cannot be picked has a style
/// that draws it as it is, and dims its own parts.
private struct AreaRowButtonStyle: ViewModifier {
    let available: Bool

    func body(content: Content) -> some View {
        if available {
            content.buttonStyle(.plain)
        } else {
            content.buttonStyle(AsDrawn())
        }
    }

    private struct AsDrawn: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }
}

/// A form-width sheet of a set size on an iPad, and a page while VoiceOver
/// runs, where the sheet has the full height. On iPhone the detents decide.
nonisolated private struct DisplaySheetSizing: PresentationSizing {
    let page: Bool
    let height: CGFloat

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        page
            ? PagePresentationSizing.page.proposedSize(for: root, context: context)
            : FixedSheetSizing(width: 540, height: height).proposedSize(for: root, context: context)
    }
}
