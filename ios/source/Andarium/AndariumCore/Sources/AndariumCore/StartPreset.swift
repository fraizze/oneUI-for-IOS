// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import Foundation
import GuestHostCore

/// Home's "Performance profile": three sets of real settings, each applied to
/// the vCPUs, the memory, the resolution and the refresh rate of the next
/// start, and told to Android, which has a profile of the same name (its
/// animations, its own battery saver). Nothing here touches the storage.
public enum StartPreset: String, CaseIterable, Equatable, Sendable {
    /// Less heat and battery use: half of the vCPUs, the least memory that is
    /// comfortable, few pixels and 30 frames a second.
    case eco
    /// What a new virtual machine starts with, at 60 frames a second.
    case balanced
    /// Every vCPU, the most memory that still leaves the graphics theirs, few
    /// pixels to draw and the fastest rate the screen shows.
    case performance

    /// What a profile sets.
    public struct Settings: Equatable, Sendable {
        public var cores: Int
        public var memoryMiB: Int
        public var scale: GuestDisplayScale
        public var rate: RefreshRate

        public init(cores: Int, memoryMiB: Int, scale: GuestDisplayScale, rate: RefreshRate) {
            self.cores = cores
            self.memoryMiB = memoryMiB
            self.scale = scale
            self.rate = rate
        }
    }

    /// The most memory the power saving profile takes.
    public static let ecoMemoryMiB = 2048

    /// What the profile is on this device. Every figure is one the device
    /// admits: the vCPUs it offers, a memory size of its own policy at that
    /// count, never above the size over which games run short of graphics
    /// memory (`MemoryPolicy.graphicsLineMiB`, which is itself never above the
    /// one over which iOS is likely to close the application), a resolution of
    /// its screen and a rate its screen shows.
    /// - `standardScale` is the resolution of a person who never chose
    ///   (`DisplayOptions.defaultScale`).
    /// - `offersHighRefresh` answers for a resolution whether its display can
    ///   be 120 Hz.
    public func settings(
        on host: HostDevice, choices: ResolutionChoices, standardScale: GuestDisplayScale,
        offersHighRefresh: (GuestDisplayScale) -> Bool
    ) -> Settings {
        let every = max(host.processorCount, 1)
        // The fewest pixels that stay readable, and no more than the standard
        // resolution has.
        let light = choices.scale(at: min(
            choices.index(nearest: .factor(ResolutionChoices.lowMemoryDefault)), choices.index(nearest: standardScale)))
        switch self {
        case .eco:
            let cores = max(every / 2, 1)
            let memory = min(host.memory.defaultMemoryMiB(vCPUs: cores), Self.ecoMemoryMiB)
            return Settings(
                cores: cores, memoryMiB: Self.admitted(memory, cores: cores, on: host), scale: light, rate: .thirty)
        case .balanced:
            return Settings(
                cores: every, memoryMiB: Self.admitted(host.memory.defaultMemoryMiB(vCPUs: every), cores: every, on: host),
                scale: choices.resolve(standardScale), rate: .sixty)
        case .performance:
            return Settings(
                cores: every, memoryMiB: Self.admitted(host.memory.graphicsLineMiB(vCPUs: every), cores: every, on: host),
                scale: light, rate: offersHighRefresh(light) ? .oneTwenty : .sixty)
        }
    }

    /// The size on the device's own steps and inside its bounds; zero where no
    /// size can start there, which the start refuses with its own words.
    private static func admitted(_ mib: Int, cores: Int, on host: HostDevice) -> Int {
        host.memory.clamped(mib, vCPUs: cores)
    }

    /// The profile whose settings are the ones in force: the one that was
    /// picked where it is among those that match, else the first that matches,
    /// and nil where none does (the person set something else since).
    public static func inForce(
        picked: StartPreset?, matches: (StartPreset) -> Bool
    ) -> StartPreset? {
        if let picked, matches(picked) { return picked }
        return allCases.first(where: matches)
    }
}

/// The profile the person picked last; nil until one is.
public struct StartPresetPreference {
    /// The stored value's key in the defaults database: a string, the raw
    /// value of a `StartPreset`.
    public static let key = "orbe.preset"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var preset: StartPreset? { defaults.string(forKey: Self.key).flatMap(StartPreset.init(rawValue:)) }

    public func keep(_ preset: StartPreset) {
        defaults.set(preset.rawValue, forKey: Self.key)
    }

    /// The value a launch begins with: the kept one on a launch of the
    /// person's own, none on a harness's.
    public func launch(automated: Bool) -> StartPreset? { automated ? nil : preset }
}
