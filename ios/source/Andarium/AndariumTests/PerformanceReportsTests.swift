// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import AndariumCore
import AndariumCoreTestSupport
import GuestHostCore
import SwiftUI
import Testing
import UIKit
@testable import Andarium

/// The performance report in the application: a measurement from the button to
/// the page that shows it, against a scripted runtime (`PerformanceMeasurementTests`
/// has the arithmetic).
@MainActor
@Suite(.serialized)
struct PerformanceReportsTests {
    private let host = HostDevice(
        name: "iPhone", processorCount: 6, memory: MemoryPolicy(maximumsMiB: [4096]), freeStorageBytes: 40_000_000_000
    )

    /// A model whose guest runs, on a driver that answers `count` readings a quarter of a second apart with every
    /// frame of a 60 Hz display.
    private func running(_ count: Int) -> (AppModel, StubDriver) {
        let model = AppModel(
            guest: Guest.fresh(on: host), host: host,
            system: SystemInfo(version: "17", release: "r9", kernel: "Linux 6.18", architecture: "arm64", appVersion: "1.2"),
            capabilities: .device, createRequirementBytes: 1
        )
        let driver = StubDriver(plan: .normal)
        driver.samples = (0..<count).map { index in
            StatsSample(
                bootIndex: 0, processorCount: 4, timestampNanoseconds: 1_000_000_000 + UInt64(index) * 250_000_000,
                processorTimeNanoseconds: UInt64(index) * 500_000_000, presentedFrames: UInt64(index) * 15,
                ramBytes: 2 << 30, ramHeldBytes: 1 << 30, gpuMemoryBudgetBytes: 1 << 30, gpuMemoryUsedBytes: 512 << 20,
                offeredFrames: UInt64(index) * 16, graphicsRefusals: 0)
        }
        model.driver = driver
        model.screenDidChange(nativeScale: 3, maximumFramesPerSecond: 60)
        model.displayPointsDidChange(CGSize(width: 393, height: 852))
        model.chooseResolution(.factor(2))
        model.refreshPlan()
        model.start(.normal)
        model.finishBoot(.normal)
        return (model, driver)
    }

    private func reports(_ body: (PerformanceReports, UserDefaults) async throws -> Void) async throws {
        let name = "orbe-reports-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try await body(PerformanceReports(defaults: defaults), defaults)
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(15)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        return condition()
    }

    @Test func aMeasurementClosesSettingsAndComesBackWithItsReport() async throws {
        try await reports { performance, defaults in
            let (model, driver) = running(400)
            model.sessionSettingsOpen = true
            #expect(performance.canMeasure(in: model))
            performance.measure(in: model, for: .seconds(1), every: .milliseconds(1), after: .zero)
            #expect(performance.isMeasuring && !model.sessionSettingsOpen)
            #expect(!performance.canMeasure(in: model), "two measurements at once")
            #expect(await eventually { !performance.isMeasuring })
            let report = try #require(performance.reports.first)
            #expect(driver.statisticsAsked > 20)
            #expect(report.version == "1.2" && report.release == "r9")
            #expect(report.settings.width == 786 && report.settings.height == 1704 && report.settings.rate == 60)
            #expect(report.settings.dotsPerInch == 320 && report.settings.cores == 6)
            #expect(report.figures.medianRate == 60 && report.figures.smoothShare == 1)
            #expect(performance.opensReport && model.sessionSettingsOpen, "Settings did not come back")
            #expect(PerformanceReports(defaults: defaults).reports == performance.reports, "it was not kept")
            performance.remove(report)
            #expect(performance.reports.isEmpty && PerformanceReports(defaults: defaults).reports.isEmpty)
        }
    }

    @Test func aMeasurementCutShortSaysSoAndMakesNoReport() async throws {
        try await reports { performance, _ in
            let (model, _) = running(3)
            performance.measure(in: model, for: .milliseconds(200), every: .milliseconds(5), after: .zero)
            #expect(await eventually { !performance.isMeasuring })
            #expect(performance.wasTooShort && performance.reports.isEmpty && !performance.opensReport)
        }
    }

    @Test func nothingIsMeasuredOnHome() async throws {
        try await reports { performance, _ in
            let (model, driver) = running(400)
            model.phase = .home
            #expect(!performance.canMeasure(in: model))
            performance.measure(in: model)
            #expect(!performance.isMeasuring && driver.statisticsAsked == 0)
        }
    }

    /// The page and what is shared say the same, and a screen on which nothing moved is not called slow.
    @Test func theReportSaysItsFiguresInWords() async throws {
        func figures(_ frames: UInt64) throws -> PerformanceFigures {
            var measurement = PerformanceMeasurement()
            for index in UInt64(0)..<40 {
                measurement.record(StatsSample(
                    bootIndex: 0, processorCount: 4, timestampNanoseconds: 1_000_000_000 + index * 250_000_000,
                    processorTimeNanoseconds: index * 500_000_000, presentedFrames: index * frames,
                    ramHeldBytes: 1 << 30, gpuMemoryUsedBytes: 512 << 20, offeredFrames: index * frames))
            }
            return try #require(measurement.figures(rate: .sixty))
        }
        func report(_ frames: UInt64, preset: String?) throws -> PerformanceReport {
            PerformanceReport(
                date: .now, version: "1.2", release: "r9",
                settings: .init(
                    cores: 4, memoryMiB: 2560, width: 786, height: 1704, dotsPerInch: 320, rate: 60, preset: preset,
                    jit: true),
                figures: try figures(frames), memoryInUseBytes: 1_610_612_736, startSeconds: 41, heatBefore: .nominal,
                heatAfter: .fair, batteryPerHour: 14)
        }
        let moving = try report(15, preset: "balanced")
        #expect(PerformanceWords.lines(of: moving) == [
            .init(title: "Smooth motion", value: "100% of the time"),
            .init(title: "Frame rate in motion", value: "60 fps, 60 at the slowest"),
            .init(title: "Frames never shown", value: "0 of 585"),
            .init(title: "CPU", value: "50%, up to 50%"),
            .init(title: "Memory held by Android", value: "1 GiB"),
            .init(title: "Memory used in Android", value: "1.5 GiB"),
            .init(title: "Graphics memory", value: "512 MiB"),
            .init(title: "Start of Android", value: "41 s"),
            .init(title: "Heat", value: "Cool \u{2192} Warm"),
            .init(title: "Battery", value: "14% an hour"),
        ])
        let shared = PerformanceWords.text(of: moving)
        #expect(shared.hasPrefix("oneUI for iOS 1.2 (r9)\n"))
        #expect(shared.contains("Balanced") && shared.contains("JIT") && shared.contains("Smooth motion: 100% of the time"))
        let still = try report(0, preset: PerformanceWords.ownPreset)
        #expect(PerformanceWords.lines(of: still).first?.value == "Nothing moved")
        #expect(PerformanceWords.settings(still.settings).contains("My profile"))
    }

    /// The page draws the button that measures and says what will happen.
    @Test func thePageHasTheButtonAndSaysThatSettingsCloses() async throws {
        let (model, _) = running(400)
        let lease = try await HostWindow.take()
        defer { lease.give() }
        let controller = UIHostingController(
            rootView: NavigationStack { PerformanceReportPage() }.environment(model))
        lease.window.rootViewController = controller
        var labels: [String] = []
        let deadline = ContinuousClock.now + .seconds(10)
        while !labels.contains(where: { $0.contains(PerformanceWords.measure) }), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(150))
            controller.view.layoutIfNeeded()
            labels = ScreenTree.distinctNodes(in: controller.view).compactMap(\.accessibilityLabel)
        }
        #expect(labels.contains { $0.contains("Measure for 30 seconds") }, "\(labels)")
        #expect(labels.contains { $0.hasPrefix("Settings closes: ") }, "\(labels)")
    }
}
