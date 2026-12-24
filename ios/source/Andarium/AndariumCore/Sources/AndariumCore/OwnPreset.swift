// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation
import GuestHostCore

/// Home's "My profile": the settings the person saved as their own, beside the
/// three that come with the application (`StartPreset`). It has everything the
/// next start is made of but the storage, which no profile touches.
public struct OwnPreset: Codable, Equatable, Sendable {
    public var cores: Int
    public var memoryMiB: Int
    public var scale: GuestDisplayScale
    public var rate: RefreshRate
    public var density: DisplayDensity
    public var orientation: StartOrientation

    public init(
        cores: Int, memoryMiB: Int, scale: GuestDisplayScale, rate: RefreshRate, density: DisplayDensity,
        orientation: StartOrientation
    ) {
        self.cores = cores
        self.memoryMiB = memoryMiB
        self.scale = scale
        self.rate = rate
        self.density = density
        self.orientation = orientation
    }

    /// The same settings as this device admits them: a profile can have been
    /// saved before the device's bounds changed (iOS lets the application hold
    /// less memory once it is signed another way).
    public func admitted(on host: HostDevice) -> OwnPreset {
        var admitted = self
        admitted.cores = min(max(cores, 1), max(host.processorCount, 1))
        admitted.memoryMiB = host.memory.clamped(memoryMiB, vCPUs: admitted.cores)
        return admitted
    }

    private enum CodingKeys: String, CodingKey {
        case cores, memoryMiB, scale, rate, density, orientation
    }

    /// A rate, a density or an orientation of no known name reads as the
    /// standard one, so that a profile is never lost over one of them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cores = try values.decode(Int.self, forKey: .cores)
        memoryMiB = try values.decode(Int.self, forKey: .memoryMiB)
        scale = try values.decode(GuestDisplayScale.self, forKey: .scale)
        rate = (try? values.decode(Int.self, forKey: .rate)).flatMap(RefreshRate.init(rawValue:)) ?? .standard
        density = (try? values.decode(String.self, forKey: .density)).flatMap(DisplayDensity.init(rawValue:)) ?? .standard
        orientation = (try? values.decode(String.self, forKey: .orientation))
            .flatMap(StartOrientation.init(rawValue:)) ?? .auto
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(cores, forKey: .cores)
        try values.encode(memoryMiB, forKey: .memoryMiB)
        try values.encode(scale, forKey: .scale)
        try values.encode(rate.rawValue, forKey: .rate)
        try values.encode(density.rawValue, forKey: .density)
        try values.encode(orientation.rawValue, forKey: .orientation)
    }
}

/// The profile the person saved; nil until they save one.
public struct OwnPresetPreference {
    /// The stored value's key in the defaults database: the profile as JSON.
    public static let key = "orbe.ownPreset"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var preset: OwnPreset? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(OwnPreset.self, from: $0) }
    }

    /// Nil takes the saved profile away.
    public func keep(_ preset: OwnPreset?) {
        guard let preset else { return defaults.removeObject(forKey: Self.key) }
        guard let data = try? JSONEncoder().encode(preset) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// The value a launch begins with: the saved one on a launch of the
    /// person's own, none on a harness's, which keeps nothing.
    public func launch(automated: Bool) -> OwnPreset? { automated ? nil : preset }
}
