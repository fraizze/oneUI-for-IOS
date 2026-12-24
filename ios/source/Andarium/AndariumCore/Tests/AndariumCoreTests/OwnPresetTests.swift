// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import AndariumCoreTestSupport
import Foundation
import GuestHostCore
import Testing
@testable import AndariumCore

/// "My profile": what it holds, what a device admits of it and what is kept.
struct OwnPresetTests {
    private let phone = HostDevice(
        name: "iPhone", processorCount: 6,
        memory: MemoryPolicy(
            maximumsMiB: Array(repeating: 3072, count: 6), defaultsMiB: Array(repeating: 2560, count: 6)),
        freeStorageBytes: 40_000_000_000)
    private let own = OwnPreset(
        cores: 4, memoryMiB: 2560, scale: .factor(1.5), rate: .sixty, density: .large, orientation: .landscape)

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "orbe-own-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test(arguments: [GuestDisplayScale.native, .factor(1), .factor(1.5), .factor(2)])
    func theProfileComesBackAsItWasSaved(_ scale: GuestDisplayScale) throws {
        try withDefaults { defaults in
            let kept = OwnPresetPreference(defaults: defaults)
            #expect(kept.preset == nil)
            for rate in RefreshRate.allCases {
                for density in DisplayDensity.allCases {
                    for orientation in GuestOrientation.allCases {
                        let profile = OwnPreset(
                            cores: 5, memoryMiB: 2304, scale: scale, rate: rate, density: density,
                            orientation: orientation)
                        kept.keep(profile)
                        #expect(kept.preset == profile)
                    }
                }
            }
            #expect(kept.launch(automated: false) != nil && kept.launch(automated: true) == nil)
            kept.keep(nil)
            #expect(kept.preset == nil && defaults.object(forKey: OwnPresetPreference.key) == nil)
        }
    }

    /// A later version may know a density this one does not: the rest of the profile is still the person's.
    @Test func aValueOfNoKnownNameReadsAsTheStandardOneAndTheProfileIsNotLost() throws {
        var fields = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(own)) as? [String: Any])
        fields["rate"] = 90
        fields["density"] = "huge"
        fields["orientation"] = nil
        let read = try JSONDecoder().decode(OwnPreset.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(read == OwnPreset(
            cores: 4, memoryMiB: 2560, scale: .factor(1.5), rate: .standard, density: .standard, orientation: .auto))
        try withDefaults { defaults in
            defaults.set(Data("no profile".utf8), forKey: OwnPresetPreference.key)
            #expect(OwnPresetPreference(defaults: defaults).preset == nil)
        }
    }

    /// The device can admit less than when the profile was saved: iOS lets the application hold less memory once it is
    /// signed another way.
    @Test func aProfileIsHeldToWhatTheDeviceAdmits() {
        #expect(own.admitted(on: phone) == own)
        var large = own
        large.cores = 10
        large.memoryMiB = 8192
        let admitted = large.admitted(on: phone)
        #expect(admitted.cores == 6)
        #expect(admitted.memoryMiB == phone.memory.maximumMiB(vCPUs: 6))
        #expect(admitted.scale == large.scale && admitted.density == large.density, "more than the bounds changed")
        large.cores = 0
        #expect(large.admitted(on: phone).cores == 1)
    }
}
