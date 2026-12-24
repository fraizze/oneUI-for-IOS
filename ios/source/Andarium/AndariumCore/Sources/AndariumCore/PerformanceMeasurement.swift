// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation
import GuestHostCore

/// A measurement of Android while the person uses it: the runtime's counters
/// read a few times a second, and what they say of how smooth it was.
///
/// Android draws a frame only when something on the screen changes, so the
/// frames of a second say nothing by themselves: a still screen has none. The
/// rates here are those of the moments in which something moved all along, a
/// moment being the time between two readings: the guest offered frames in it,
/// in the one before and in the one after.
public struct PerformanceMeasurement: Sendable {
    /// How long a measurement lasts, and how far apart its readings are.
    public static let duration = Duration.seconds(30)
    public static let interval = Duration.milliseconds(250)
    /// Under this, there is nothing to say of a measurement that was cut short.
    public static let leastSeconds = 5.0
    /// A longer time between two readings is a pause, and not measured.
    static let longestMoment = 1.0
    /// The fewest frames a second a moment in motion has the guest offer.
    static let leastMotionRate = 8.0

    struct Moment: Equatable, Sendable {
        var seconds: Double
        var offered: UInt64
        var presented: UInt64
        /// The share of the guest's vCPUs that computed, 0 to 1.
        var processor: Double

        var offeredRate: Double { Double(offered) / seconds }
        var presentedRate: Double { Double(presented) / seconds }
    }

    private(set) var moments: [Moment] = []
    private var last: StatsSample?
    private var ramHeld: UInt64 = 0
    private var graphics: UInt64 = 0
    private var refusals: UInt64 = 0

    public init() {}

    public mutating func record(_ sample: StatsSample) {
        ramHeld = max(ramHeld, sample.ramHeldBytes)
        graphics = max(graphics, sample.gpuMemoryUsedBytes)
        defer { last = sample }
        guard let before = last, before.bootIndex == sample.bootIndex,
              sample.timestampNanoseconds > before.timestampNanoseconds,
              sample.processorTimeNanoseconds >= before.processorTimeNanoseconds,
              sample.presentedFrames >= before.presentedFrames, sample.offeredFrames >= before.offeredFrames,
              sample.graphicsRefusals >= before.graphicsRefusals, sample.processorCount > 0
        else { return }
        let seconds = Double(sample.timestampNanoseconds - before.timestampNanoseconds) / 1e9
        guard seconds <= Self.longestMoment else { return }
        let busy = Double(sample.processorTimeNanoseconds - before.processorTimeNanoseconds) / 1e9
        refusals += sample.graphicsRefusals - before.graphicsRefusals
        moments.append(Moment(
            seconds: seconds, offered: sample.offeredFrames - before.offeredFrames,
            presented: sample.presentedFrames - before.presentedFrames,
            processor: min(busy / (seconds * Double(sample.processorCount)), 1)))
    }

    public var seconds: Double { moments.reduce(0) { $0 + $1.seconds } }

    /// What the readings say, for a display of `rate` frames a second; nil
    /// where the measurement is too short to say anything.
    public func figures(rate: RefreshRate) -> PerformanceFigures? {
        guard seconds >= Self.leastSeconds else { return nil }
        let motion = moments.indices.filter { index in
            index > moments.startIndex && index < moments.endIndex - 1
                && [index - 1, index, index + 1].allSatisfy { moments[$0].offeredRate >= Self.leastMotionRate }
        }.map { moments[$0] }
        // The rates of the moments in motion, the slowest first. A moment is
        // no whole number of frames long, so the count is held to the display's.
        let rates = motion.map { min($0.presentedRate, Double(rate.rawValue)) }.sorted()
        // Smooth: at least nine frames of ten reached the screen in their time.
        let smooth = rates.filter { $0 >= Double(rate.rawValue) * 0.9 }.count
        let processor = moments.reduce(0) { $0 + $1.processor * $1.seconds } / seconds
        let offered = moments.reduce(0) { $0 + $1.offered }
        let presented = moments.reduce(0) { $0 + $1.presented }
        return PerformanceFigures(
            seconds: seconds, motionSeconds: motion.reduce(0) { $0 + $1.seconds },
            medianRate: Self.value(at: 0.5, of: rates), slowRate: Self.value(at: 0.1, of: rates),
            smoothShare: rates.isEmpty ? nil : Double(smooth) / Double(rates.count),
            offeredFrames: offered, unshownFrames: offered > presented ? offered - presented : 0,
            processorShare: processor, processorPeak: moments.map(\.processor).max() ?? 0,
            ramHeldBytes: ramHeld, graphicsBytes: graphics, graphicsRefusals: refusals)
    }

    private static func value(at share: Double, of sorted: [Double]) -> Int? {
        guard !sorted.isEmpty else { return nil }
        let index = Int((Double(sorted.count - 1) * share).rounded())
        return Int(sorted[index].rounded())
    }
}

/// What one measurement found.
public struct PerformanceFigures: Codable, Equatable, Sendable {
    public var seconds: Double
    /// How much of it something moved, which the three rates are of; they are
    /// nil where nothing did.
    public var motionSeconds: Double
    /// Frames a second on the screen: half of the time in motion was faster,
    /// and nine tenths of it were.
    public var medianRate: Int?
    public var slowRate: Int?
    /// The share of the time in motion at nine tenths of the display's rate or
    /// more, 0 to 1.
    public var smoothShare: Double?
    public var offeredFrames: UInt64
    /// Frames Android drew that never reached the screen.
    public var unshownFrames: UInt64
    /// The share of the guest's vCPUs that computed, 0 to 1, over the whole
    /// measurement and in its busiest moment.
    public var processorShare: Double
    public var processorPeak: Double
    /// The most of the guest's memory this device held, and the most graphics
    /// memory in use.
    public var ramHeldBytes: UInt64
    public var graphicsBytes: UInt64
    /// How many times an application was refused graphics memory.
    public var graphicsRefusals: UInt64
}

/// A measurement with the settings it was made with, as it is kept and shared.
public struct PerformanceReport: Codable, Equatable, Sendable, Identifiable {
    public struct Settings: Codable, Equatable, Sendable {
        public var cores: Int
        public var memoryMiB: Int
        public var width: Int
        public var height: Int
        public var dotsPerInch: Int
        public var rate: Int
        /// The profile in force, as `StartPreset` names it, "own" for the
        /// person's own; nil for settings of no profile.
        public var preset: String?
        /// Whether applications ran on the just-in-time engine; nil where there
        /// is none to run on.
        public var jit: Bool?

        public init(
            cores: Int, memoryMiB: Int, width: Int, height: Int, dotsPerInch: Int, rate: Int, preset: String?,
            jit: Bool?
        ) {
            self.cores = cores
            self.memoryMiB = memoryMiB
            self.width = width
            self.height = height
            self.dotsPerInch = dotsPerInch
            self.rate = rate
            self.preset = preset
            self.jit = jit
        }
    }

    public var id: UUID
    public var date: Date
    /// The application's version, and the release of Android it carries.
    public var version: String
    public var release: String
    public var settings: Settings
    public var figures: PerformanceFigures
    /// Android's own count of its memory in use.
    public var memoryInUseBytes: UInt64?
    /// From the tap on Start to Android being ready.
    public var startSeconds: Int?
    /// How hot iOS said the device was, when the measurement began and ended
    /// (`HostThermalState`).
    public var heatBefore: Int
    public var heatAfter: Int
    /// The battery the run used, in points of its charge for an hour; nil where
    /// the run is too short to say, or the device was charging.
    public var batteryPerHour: Double?

    public init(
        id: UUID = UUID(), date: Date, version: String, release: String, settings: Settings,
        figures: PerformanceFigures, memoryInUseBytes: UInt64?, startSeconds: Int?,
        heatBefore: HostThermalState, heatAfter: HostThermalState, batteryPerHour: Double?
    ) {
        self.id = id
        self.date = date
        self.version = version
        self.release = release
        self.settings = settings
        self.figures = figures
        self.memoryInUseBytes = memoryInUseBytes
        self.startSeconds = startSeconds
        self.heatBefore = heatBefore.rawValue
        self.heatAfter = heatAfter.rawValue
        self.batteryPerHour = batteryPerHour
    }
}

/// What a run took from the battery since it began.
public struct BatteryUse: Equatable, Sendable {
    /// iOS says the charge in steps of a point or more: under these, the steps
    /// weigh more than the use.
    public static let leastSeconds = 600.0
    public static let leastDrop = 0.02

    private let level: Double
    private let began: TimeInterval

    /// Nil where the device does not say its charge (-1) or is charging.
    public init?(level: Double, charging: Bool, at reading: TimeInterval) {
        guard level >= 0, !charging else { return nil }
        self.level = level
        began = reading
    }

    /// Points of the charge for an hour; nil while it is too early to say, and
    /// for a device that has been charged since.
    public func perHour(level now: Double, charging: Bool, at reading: TimeInterval) -> Double? {
        let seconds = reading - began
        guard now >= 0, !charging, seconds >= Self.leastSeconds, level - now >= Self.leastDrop else { return nil }
        return (level - now) * 100 * 3600 / seconds
    }
}

/// The last measurements, the newest first, kept for the install so that the
/// settings can be compared.
public struct PerformanceReportStore {
    public static let key = "orbe.performanceReports"
    public static let most = 10

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Empty where none was made, and where what is kept cannot be read.
    public var reports: [PerformanceReport] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([PerformanceReport].self, from: data)) ?? []
    }

    public func keep(_ reports: [PerformanceReport]) {
        let kept = Array(reports.prefix(Self.most))
        guard !kept.isEmpty, let data = try? JSONEncoder().encode(kept) else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        defaults.set(data, forKey: Self.key)
    }
}
