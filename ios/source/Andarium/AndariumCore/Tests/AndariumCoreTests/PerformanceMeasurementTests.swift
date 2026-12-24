// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation
import GuestHostCore
import Testing
@testable import AndariumCore

/// The performance report's arithmetic: which moments count as motion, what the
/// rates are, and what is said of a measurement cut short.
struct PerformanceMeasurementTests {
    private static let start = StatsSample(
        bootIndex: 0, processorCount: 4, timestampNanoseconds: 1_000_000_000, processorTimeNanoseconds: 0,
        presentedFrames: 100, ramBytes: 2 << 30, ramHeldBytes: 1 << 30, gpuMemoryBudgetBytes: 1 << 30,
        gpuMemoryUsedBytes: 300 << 20, offeredFrames: 100)

    /// A measurement of `moments`, `step` milliseconds each: the frames the guest offered in it, those of them that
    /// were shown, and the share of the four vCPUs that computed.
    private func measured(
        _ moments: [(offered: UInt64, shown: UInt64)], step: UInt64 = 250, busy: (Int) -> Double = { _ in 0.5 }
    ) -> PerformanceMeasurement {
        var measurement = PerformanceMeasurement()
        var sample = Self.start
        measurement.record(sample)
        for (index, moment) in moments.enumerated() {
            sample.timestampNanoseconds += step * 1_000_000
            sample.processorTimeNanoseconds += UInt64(Double(step * 1_000_000) * 4 * busy(index))
            sample.offeredFrames += moment.offered
            sample.presentedFrames += moment.shown
            measurement.record(sample)
        }
        return measurement
    }

    private func steady(_ count: Int, _ frames: UInt64 = 15) -> [(offered: UInt64, shown: UInt64)] {
        Array(repeating: (frames, frames), count: count)
    }

    @Test func aStillScreenHasNoRateAndIsNotCalledSlow() throws {
        let figures = try #require(measured(steady(120, 0)).figures(rate: .sixty))
        #expect(figures.seconds == 30 && figures.motionSeconds == 0)
        #expect(figures.medianRate == nil && figures.slowRate == nil && figures.smoothShare == nil)
        #expect(abs(figures.processorShare - 0.5) < 0.001)
    }

    @Test func everyFrameInItsTimeIsTheDisplaysRateAndSmoothAllAlong() throws {
        let figures = try #require(measured(steady(40)).figures(rate: .sixty))
        #expect(figures.medianRate == 60 && figures.slowRate == 60 && figures.smoothShare == 1)
        // The first and the last moment have no neighbour on one side.
        #expect(figures.motionSeconds == 9.5)
        #expect(figures.offeredFrames == 600 && figures.unshownFrames == 0)
        // A quarter of a second is no whole number of frames: one more or one less is still smooth.
        let uneven = (0..<40).map { index -> (offered: UInt64, shown: UInt64) in index.isMultiple(of: 2) ? (16, 16) : (14, 14) }
        let other = try #require(measured(uneven).figures(rate: .sixty))
        #expect(other.smoothShare == 1 && other.medianRate == 60)
    }

    @Test func halfTheRateIsSmoothOnlyOnADisplayOfThatRate() throws {
        let half = measured(steady(20), step: 500)
        let sixty = try #require(half.figures(rate: .sixty))
        #expect(sixty.medianRate == 30 && sixty.smoothShare == 0)
        let thirty = try #require(half.figures(rate: .thirty))
        #expect(thirty.medianRate == 30 && thirty.smoothShare == 1)
    }

    /// Five moments of thirty-eight at 20 frames a second, in which Android drew the others for nothing.
    @Test func slowMomentsAreTheSlowestTenthAndTheirLostFramesAreCounted() throws {
        var moments = steady(40)
        for index in [8, 9, 20, 30, 31] { moments[index] = (15, 5) }
        let figures = try #require(measured(moments).figures(rate: .sixty))
        #expect(figures.medianRate == 60 && figures.slowRate == 20)
        #expect(abs((figures.smoothShare ?? 0) - 33.0 / 38) < 0.001)
        #expect(figures.unshownFrames == 50 && figures.offeredFrames == 600)
    }

    /// A caret that blinks or a clock that changes is no motion, nor is the moment in which one begins or ends.
    @Test func onlyAMomentBetweenTwoOthersInMotionCounts() throws {
        var moments = steady(24, 0)
        for index in 10...12 { moments[index] = (15, 15) }
        moments[4] = (1, 1)
        moments[18] = (15, 15)
        let figures = try #require(measured(moments).figures(rate: .sixty))
        #expect(figures.motionSeconds == 0.25 && figures.medianRate == 60)
    }

    @Test func aPauseAnotherBootAndCountersThatStartOverAreNotMeasured() {
        var measurement = PerformanceMeasurement()
        var sample = Self.start
        measurement.record(sample)
        sample.timestampNanoseconds += 5_000_000_000
        measurement.record(sample)
        #expect(measurement.seconds == 0, "the application was in the background")
        sample.timestampNanoseconds += 250_000_000
        measurement.record(sample)
        #expect(measurement.seconds == 0.25)
        sample.timestampNanoseconds += 250_000_000
        sample.bootIndex = 1
        measurement.record(sample)
        #expect(measurement.seconds == 0.25, "Android restarted")
        sample.timestampNanoseconds += 250_000_000
        sample.presentedFrames = 0
        measurement.record(sample)
        #expect(measurement.seconds == 0.25, "the display was made again")
        sample.timestampNanoseconds += 250_000_000
        measurement.record(sample)
        #expect(measurement.seconds == 0.5)
    }

    @Test func aMeasurementCutShortSaysNothing() {
        #expect(measured(steady(19)).figures(rate: .sixty) == nil)
        #expect(measured(steady(20)).figures(rate: .sixty) != nil)
        #expect(PerformanceMeasurement().figures(rate: .sixty) == nil)
    }

    @Test func theProcessorHasItsMeanAndItsBusiestMoment() throws {
        let figures = try #require(measured(steady(40), busy: { $0 == 7 ? 0.9 : 0.3 }).figures(rate: .sixty))
        #expect(abs(figures.processorShare - (39 * 0.3 + 0.9) / 40) < 0.001)
        #expect(abs(figures.processorPeak - 0.9) < 0.001)
    }

    @Test func theMemoryIsTheMostThatWasHeldAndTheRefusalsAreThoseOfTheMeasurement() throws {
        var measurement = PerformanceMeasurement()
        var sample = Self.start
        sample.graphicsRefusals = 4
        measurement.record(sample)
        for index in 0..<40 {
            sample.timestampNanoseconds += 250_000_000
            sample.ramHeldBytes = index == 20 ? 3 << 30 : 1 << 30
            sample.gpuMemoryUsedBytes = index == 30 ? 700 << 20 : 200 << 20
            if index == 25 { sample.graphicsRefusals += 2 }
            measurement.record(sample)
        }
        let figures = try #require(measurement.figures(rate: .sixty))
        #expect(figures.ramHeldBytes == 3 << 30 && figures.graphicsBytes == 700 << 20)
        #expect(figures.graphicsRefusals == 2)
    }

    // MARK: The battery

    @Test func theBatteryIsPointsForAnHourOnceTheRunIsLongEnough() throws {
        let use = try #require(BatteryUse(level: 0.8, charging: false, at: 1000))
        let hour = try #require(use.perHour(level: 0.7, charging: false, at: 4600))
        #expect(abs(hour - 10) < 0.001)
        let half = try #require(use.perHour(level: 0.7, charging: false, at: 2800))
        #expect(abs(half - 20) < 0.001)
        #expect(use.perHour(level: 0.7, charging: false, at: 1500) == nil, "too early")
        #expect(use.perHour(level: 0.79, charging: false, at: 4600) == nil, "one step of the charge says little")
        #expect(use.perHour(level: 0.7, charging: true, at: 4600) == nil, "charging")
        #expect(use.perHour(level: 0.9, charging: false, at: 4600) == nil, "charged since")
        #expect(use.perHour(level: -1, charging: false, at: 4600) == nil, "not said")
        #expect(BatteryUse(level: -1, charging: false, at: 0) == nil)
        #expect(BatteryUse(level: 0.5, charging: true, at: 0) == nil)
    }

    // MARK: What is kept

    private func report(_ number: Int) throws -> PerformanceReport {
        PerformanceReport(
            date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number)), version: "1.2", release: "r1",
            settings: .init(
                cores: 4, memoryMiB: 2560, width: 786, height: 1704, dotsPerInch: 320, rate: 60, preset: "balanced",
                jit: number.isMultiple(of: 2) ? true : nil),
            figures: try #require(measured(steady(40)).figures(rate: .sixty)),
            memoryInUseBytes: number == 1 ? nil : 1_500_000_000, startSeconds: 41, heatBefore: .nominal,
            heatAfter: .serious, batteryPerHour: number == 1 ? 12.5 : nil)
    }

    @Test func theLastTenAreKeptTheNewestFirst() throws {
        let name = "orbe-report-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = PerformanceReportStore(defaults: defaults)
        #expect(store.reports.isEmpty)
        let made = try (0..<12).map(report)
        store.keep(made)
        #expect(store.reports == Array(made.prefix(PerformanceReportStore.most)))
        store.keep([])
        #expect(store.reports.isEmpty && defaults.object(forKey: PerformanceReportStore.key) == nil)
        defaults.set(Data("no report".utf8), forKey: PerformanceReportStore.key)
        #expect(store.reports.isEmpty)
    }
}
