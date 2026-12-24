// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import AndariumCore
import GuestHostCore
import Observation
import SwiftUI
import UIKit

/// The performance report: a measurement the person starts in Settings, made
/// while they use Android, and the last ones it is compared with. Nothing is
/// read before they ask, except the battery's charge as a run begins.
@MainActor
@Observable
final class PerformanceReports {
    /// The last measurements, the newest first.
    private(set) var reports: [PerformanceReport]
    /// How long the measurement under way still lasts; nil while there is none.
    private(set) var secondsLeft: Int?
    /// The last measurement was cut short, and said nothing.
    private(set) var wasTooShort = false
    /// Settings, which comes back when a measurement ends, opens on the report.
    var opensReport = false

    @ObservationIgnored private let store: PerformanceReportStore
    @ObservationIgnored private var battery: BatteryUse?

    init(defaults: UserDefaults = .standard) {
        let kept = PerformanceReportStore(defaults: defaults)
        store = kept
        reports = kept.reports
    }

    var isMeasuring: Bool { secondsLeft != nil }

    /// A run begins: what it takes from the battery counts from here.
    func runBegan() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        battery = BatteryUse(
            level: Double(device.batteryLevel), charging: Self.isCharging(device),
            at: MonotonicClock.suspendingSeconds())
    }

    func canMeasure(in model: AppModel) -> Bool {
        !isMeasuring && model.capabilities.statistics && model.driver != nil && Self.runs(model)
    }

    /// Measures for `duration`, from a moment after Settings has gone, and then
    /// opens the report. The times are the application's; a test has its own.
    func measure(
        in model: AppModel, for duration: Duration = PerformanceMeasurement.duration,
        every interval: Duration = PerformanceMeasurement.interval, after settling: Duration = .seconds(1)
    ) {
        guard canMeasure(in: model) else { return }
        wasTooShort = false
        secondsLeft = Int(duration.components.seconds)
        model.sessionSettingsOpen = false
        Task { [weak model] in
            // Settings slides away first: its motion is none of Android's.
            try? await Task.sleep(for: settling)
            let heat = HostThermalState(ProcessInfo.processInfo.thermalState)
            var measurement = PerformanceMeasurement()
            let clock = ContinuousClock()
            let end = clock.now.advanced(by: duration)
            while clock.now < end, let model, Self.runs(model), let driver = model.driver {
                if let sample = await driver.readStatistics() { measurement.record(sample) }
                let left = max(Int((end - clock.now).components.seconds), 0)
                if secondsLeft != left { secondsLeft = left }
                try? await Task.sleep(for: interval)
            }
            await finish(measurement, heatBefore: heat, model: model)
        }
    }

    func remove(_ report: PerformanceReport) {
        reports.removeAll { $0.id == report.id }
        store.keep(reports)
    }

    private func finish(_ measurement: PerformanceMeasurement, heatBefore: HostThermalState, model: AppModel?) async {
        defer { secondsLeft = nil }
        guard let model else { return }
        let rate = model.chosenRefreshRate.shown(highRefreshOffered: model.runHasHighRefresh)
        guard let figures = measurement.figures(rate: rate), let settings = Self.settings(of: model, rate: rate) else {
            wasTooShort = true
            return
        }
        let memory = await model.driver?.readGuestMemory()
        let device = UIDevice.current
        let report = PerformanceReport(
            date: .now, version: model.system.appVersion, release: model.system.release, settings: settings,
            figures: figures, memoryInUseBytes: memory.flatMap { $0.totalBytes > 0 ? $0.inUseBytes : nil },
            startSeconds: model.startTimeline?.seconds[.ready], heatBefore: heatBefore,
            heatAfter: HostThermalState(ProcessInfo.processInfo.thermalState),
            batteryPerHour: battery?.perHour(
                level: Double(device.batteryLevel), charging: Self.isCharging(device),
                at: MonotonicClock.suspendingSeconds()))
        reports = Array(([report] + reports).prefix(PerformanceReportStore.most))
        store.keep(reports)
        guard Self.runs(model) else { return }
        opensReport = true
        model.sessionSettingsOpen = true
    }

    private static func runs(_ model: AppModel) -> Bool {
        if case .running(.normal) = model.phase { return true }
        return false
    }

    private static func isCharging(_ device: UIDevice) -> Bool {
        device.batteryState == .charging || device.batteryState == .full
    }

    private static func settings(of model: AppModel, rate: RefreshRate) -> PerformanceReport.Settings? {
        guard let guest = model.guest, let layout = model.resolutionLayout else { return nil }
        return PerformanceReport.Settings(
            cores: guest.cores, memoryMiB: guest.memoryMiB, width: layout.width, height: layout.height,
            dotsPerInch: model.shownDensity.applied(to: layout.dotsPerInch), rate: rate.rawValue,
            preset: model.ownPresetInForce ? PerformanceWords.ownPreset : model.presetInForce?.rawValue,
            jit: model.runOnJit)
    }
}

/// What the report says.
enum PerformanceWords {
    /// How `PerformanceReport.Settings.preset` names the person's own profile.
    static let ownPreset = "own"

    static let title = String(localized: "Performance report")
    static let measure = String(localized: "Measure for 30 seconds")
    static let how = String(
        localized: "Settings closes: use Android as usual, scroll or play a video. The report comes up by itself.")
    static let tooShort = String(localized: "The measurement was cut short. Try again, and stay in Android.")
    static let last = String(localized: "Last measurement")
    static let earlier = String(localized: "Earlier measurements")
    static let share = String(localized: "Share the report")
    static let still = String(localized: "Nothing moved")
    static let note = String(
        localized: "Android draws only when something changes: the frame rates are those of the moments in which something moved all along.")

    static func measuring(_ seconds: Int) -> String {
        String(localized: "Measuring: \(seconds) s left")
    }

    struct Line: Identifiable, Equatable {
        let title: String
        let value: String
        var id: String { title }
    }

    static func lines(of report: PerformanceReport) -> [Line] {
        let figures = report.figures
        var lines = [
            Line(title: String(localized: "Smooth motion"), value: smooth(figures)),
            Line(title: String(localized: "Frame rate in motion"), value: rates(figures)),
            Line(
                title: String(localized: "Frames never shown"),
                value: String(localized: "\(number(figures.unshownFrames)) of \(number(figures.offeredFrames))")),
            Line(
                title: String(localized: "CPU"),
                value: String(
                    localized: "\(percent(figures.processorShare)), up to \(percent(figures.processorPeak))")),
            Line(
                title: String(localized: "Memory held by Android"), value: Formats.size(bytes: figures.ramHeldBytes)),
        ]
        if let used = report.memoryInUseBytes {
            lines.append(Line(title: String(localized: "Memory used in Android"), value: Formats.size(bytes: used)))
        }
        lines.append(Line(title: String(localized: "Graphics memory"), value: graphics(figures)))
        if let seconds = report.startSeconds {
            lines.append(Line(title: String(localized: "Start of Android"), value: String(localized: "\(seconds) s")))
        }
        lines.append(Line(title: String(localized: "Heat"), value: heat(report)))
        lines.append(Line(
            title: String(localized: "Battery"),
            value: report.batteryPerHour.map {
                String(localized: "\(percent($0 / 100)) an hour")
            } ?? String(localized: "Too early to say")))
        return lines
    }

    /// "4 vCPUs · 2.5 GiB · 786 × 1704 · 320 dpi · 60 Hz · Balanced · JIT".
    static func settings(_ settings: PerformanceReport.Settings) -> String {
        let preset: String? = settings.preset.flatMap { name in
            name == ownPreset ? PresetWords.own : StartPreset(rawValue: name).map { PresetWords.name(of: $0) }
        }
        let parts: [String?] = [
            CountWords.vcpus(settings.cores), Formats.size(mib: settings.memoryMiB),
            "\(settings.width)\u{00A0}\u{00D7}\u{00A0}\(settings.height)", ResolutionWords.dpi(settings.dotsPerInch),
            RefreshRate(rawValue: settings.rate).map { RefreshRateWords.name(of: $0) }, preset,
            settings.jit == true ? "JIT" : nil,
        ]
        return ResolutionWords.joined(parts.compactMap { $0 })
    }

    /// One line for a report among the earlier ones.
    static func summary(_ report: PerformanceReport) -> String {
        ResolutionWords.joined([smooth(report.figures), rates(report.figures)])
    }

    static func date(_ report: PerformanceReport) -> String {
        report.date.formatted(date: .abbreviated, time: .shortened)
    }

    /// The report as it is shared: everything the page shows, in plain text.
    static func text(of report: PerformanceReport) -> String {
        let head = [
            "oneUI for iOS \(report.version) (\(report.release))", date(report), settings(report.settings),
            String(localized: "\(Int(report.figures.seconds.rounded())) s measured, \(Int(report.figures.motionSeconds.rounded())) s in motion"),
        ]
        return (head + lines(of: report).map { "\($0.title): \($0.value)" }).joined(separator: "\n")
    }

    private static func smooth(_ figures: PerformanceFigures) -> String {
        guard let share = figures.smoothShare else { return still }
        return String(localized: "\(percent(share)) of the time")
    }

    private static func rates(_ figures: PerformanceFigures) -> String {
        guard let median = figures.medianRate, let slow = figures.slowRate else { return "\u{2013}" }
        return String(localized: "\(median) fps, \(slow) at the slowest")
    }

    private static func graphics(_ figures: PerformanceFigures) -> String {
        let size = Formats.size(bytes: figures.graphicsBytes)
        guard figures.graphicsRefusals > 0 else { return size }
        return String(localized: "\(size), full \(number(figures.graphicsRefusals)) times")
    }

    private static func heat(_ report: PerformanceReport) -> String {
        let before = name(ofHeat: report.heatBefore)
        let after = name(ofHeat: report.heatAfter)
        return before == after ? after : "\(before) \u{2192} \(after)"
    }

    private static func name(ofHeat state: Int) -> String {
        switch HostThermalState(rawValue: state) {
        case .nominal, nil: String(localized: "Cool")
        case .fair: String(localized: "Warm")
        case .serious: String(localized: "Hot")
        case .critical: String(localized: "Too hot")
        }
    }

    private static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }

    private static func number(_ count: UInt64) -> String { count.formatted() }
}

/// The row of Settings that opens the report.
struct PerformanceReportRow: View {
    @Environment(AppModel.self) private var model
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                IconTile(symbol: "gauge.with.dots.needle.67percent")
                Text(PerformanceWords.title)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let left = model.performance.secondsLeft {
                    Text(PerformanceWords.measuring(left))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityIdentifier("settings-performance-report")
    }
}

/// The report: the button that measures, what the last measurement found with
/// a way to share it, and the earlier ones.
struct PerformanceReportPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let performance = model.performance
        List {
            Section {
                Button {
                    performance.measure(in: model)
                } label: {
                    HStack(spacing: 12) {
                        IconTile(symbol: "record.circle")
                        Text(performance.secondsLeft.map { PerformanceWords.measuring($0) } ?? PerformanceWords.measure)
                            .foregroundStyle(
                                performance.canMeasure(in: model) ? Color.accentColor : Color(.secondaryLabel))
                    }
                }
                .disabled(!performance.canMeasure(in: model))
                .accessibilityIdentifier("performance-measure")
            } footer: {
                Text(performance.wasTooShort ? PerformanceWords.tooShort : PerformanceWords.how)
            }
            if let last = performance.reports.first { latest(last) }
            if performance.reports.count > 1 { earlier(Array(performance.reports.dropFirst())) }
        }
        .navigationTitle(PerformanceWords.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func latest(_ report: PerformanceReport) -> some View {
        Section {
            ForEach(PerformanceWords.lines(of: report)) { line in
                LabeledContent {
                    Text(line.value)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                } label: {
                    Text(line.title)
                }
            }
            ShareLink(item: PerformanceWords.text(of: report)) {
                Label(PerformanceWords.share, systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("performance-share")
        } header: {
            Text(PerformanceWords.last)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(PerformanceWords.settings(report.settings))
                Text(PerformanceWords.date(report))
                Text(PerformanceWords.note)
            }
        }
    }

    private func earlier(_ reports: [PerformanceReport]) -> some View {
        Section(PerformanceWords.earlier) {
            ForEach(reports) { report in
                VStack(alignment: .leading, spacing: 2) {
                    Text(PerformanceWords.summary(report))
                        .monospacedDigit()
                    Text(PerformanceWords.settings(report.settings))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(PerformanceWords.date(report))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { model.performance.remove(report) }
                }
            }
        }
    }
}
