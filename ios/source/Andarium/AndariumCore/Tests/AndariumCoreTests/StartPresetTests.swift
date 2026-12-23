// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import AndariumCoreTestSupport
import Foundation
import Testing
@testable import AndariumCore

/// Home's performance profiles: each sets real values, and every value is one
/// the device admits.
struct StartPresetTests {
    /// A phone with six cores and a 60 Hz screen whose memory allows 3 GiB,
    /// with a new guest at 2.5 GiB, as an iPhone 15 may have it.
    private let phone = HostDevice(
        name: "iPhone", processorCount: 6,
        memory: MemoryPolicy(
            maximumsMiB: Array(repeating: 3072, count: 6), defaultsMiB: Array(repeating: 2560, count: 6),
            safeMiB: Array(repeating: 2560, count: 6)),
        freeStorageBytes: 40_000_000_000)
    private let threeTimes = ResolutionChoices(nativeScale: 3)

    private func settings(
        _ preset: StartPreset, on host: HostDevice? = nil, choices: ResolutionChoices? = nil,
        standard: GuestDisplayScale = .factor(2), fast: Bool = false
    ) -> StartPreset.Settings {
        preset.settings(
            on: host ?? phone, choices: choices ?? threeTimes, standardScale: standard, offersHighRefresh: { _ in fast })
    }

    @Test func theThreeProfilesOnAPhoneWithASixtyHertzScreen() {
        #expect(settings(.eco) == StartPreset.Settings(cores: 3, memoryMiB: 2048, scale: .factor(1.5), rate: .thirty))
        #expect(settings(.balanced) == StartPreset.Settings(cores: 6, memoryMiB: 2560, scale: .factor(2), rate: .sixty))
        #expect(settings(.performance) == StartPreset.Settings(cores: 6, memoryMiB: 2560, scale: .factor(1.5), rate: .sixty))
    }

    @Test func onlyThePerformanceProfileTakesHundredAndTwentyAndOnlyWhereItsDisplayIsOfferedIt() {
        #expect(settings(.performance, fast: true).rate == .oneTwenty)
        #expect(settings(.balanced, fast: true).rate == .sixty)
        #expect(settings(.eco, fast: true).rate == .thirty)
        // The offer is asked for the resolution the profile sets, not for the one in force.
        var asked: [GuestDisplayScale] = []
        _ = StartPreset.performance.settings(
            on: phone, choices: threeTimes, standardScale: .factor(2),
            offersHighRefresh: { scale in
                asked.append(scale)
                return true
            })
        #expect(asked == [.factor(1.5)])
    }

    /// No profile draws more pixels than the standard resolution, on a screen of any native scale.
    @Test(arguments: [1.0, 2.0, 2.61, 3.0])
    func aLightResolutionIsNeverAboveTheStandardOne(_ native: Double) {
        let choices = ResolutionChoices(nativeScale: native)
        for limit in [UInt64(2867) << 20, UInt64(8) << 30] {
            let standard = DisplayOptions.defaultScale(memoryLimitBytes: limit, choices: choices)
            for preset in StartPreset.allCases {
                let scale = settings(preset, choices: choices, standard: standard).scale
                #expect(choices.resolve(scale) == scale, "\(preset) at \(native): \(scale) is no choice")
                #expect(choices.index(nearest: scale) <= choices.index(nearest: standard), "\(preset) at \(native)")
            }
        }
    }

    /// Whatever the device, a profile asks for a vCPU count it has and for a memory size its policy admits, with no
    /// warning about iOS closing the application or about graphics memory.
    @Test func everyValueIsOneTheDeviceAdmits() {
        let policies = [
            MemoryPolicy(maximumsMiB: [2048, 1920, 1728, 1536]),
            MemoryPolicy(maximumsMiB: Array(repeating: 4096, count: 8)),
            MemoryPolicy(maximumsMiB: [1024, 1024], defaultsMiB: [1024, 1024]),
            MemoryPolicy(
                processorCount: 6, bound: { _ in 6144 }, defaultMemory: { _ in 4096 }, safeMemory: { _ in 5120 },
                defaultHoldsGraphics: { _ in false }, graphicsMemory: { memory, _ in 6144 - memory }),
        ]
        for (memory, cores) in zip(policies, [4, 8, 2, 6]) {
            let host = HostDevice(name: "x", processorCount: cores, memory: memory, freeStorageBytes: 40_000_000_000)
            for preset in StartPreset.allCases {
                let settings = settings(preset, on: host)
                #expect((1...cores).contains(settings.cores), "\(preset), \(cores)")
                #expect(
                    memory.stops(vCPUs: settings.cores).contains(settings.memoryMiB)
                        || settings.memoryMiB == memory.maximumMiB(vCPUs: settings.cores), "\(preset): \(settings)")
                #expect(memory.risk(settings.memoryMiB, vCPUs: settings.cores) == .none, "\(preset): \(settings)")
            }
        }
    }

    /// Where more memory still leaves the graphics theirs, the performance profile takes it.
    @Test func thePerformanceProfileTakesTheMostMemoryThatLeavesTheGraphicsTheirs() {
        let memory = MemoryPolicy(
            processorCount: 6, bound: { _ in 6144 }, defaultMemory: { _ in 4096 }, safeMemory: { _ in 5120 },
            defaultHoldsGraphics: { _ in false }, graphicsMemory: { memory, _ in 6144 - memory })
        let host = HostDevice(name: "x", processorCount: 6, memory: memory, freeStorageBytes: 40_000_000_000)
        #expect(settings(.performance, on: host).memoryMiB == memory.graphicsLineMiB(vCPUs: 6))
        #expect(settings(.performance, on: host).memoryMiB >= settings(.balanced, on: host).memoryMiB)
        #expect(settings(.eco, on: host).memoryMiB == StartPreset.ecoMemoryMiB)
    }

    @Test func aDeviceWithNoRoomGetsZeroAndTheStartRefusesIt() {
        let host = HostDevice(
            name: "x", processorCount: 2, memory: MemoryPolicy(maximumsMiB: [0, 0]), freeStorageBytes: 40_000_000_000)
        for preset in StartPreset.allCases { #expect(settings(preset, on: host).memoryMiB == 0) }
    }

    @Test func theProfileInForceIsTheOnePickedWhereSeveralMatch() {
        #expect(StartPreset.inForce(picked: .performance, matches: { $0 != .eco }) == .performance)
        #expect(StartPreset.inForce(picked: nil, matches: { $0 != .eco }) == .balanced)
        // The one picked no longer matches: the one that does, or none.
        #expect(StartPreset.inForce(picked: .eco, matches: { $0 == .balanced }) == .balanced)
        #expect(StartPreset.inForce(picked: .eco, matches: { _ in false }) == nil)
    }

    @Test func thePickIsKeptAndAHarnessLaunchStartsWithout() throws {
        let name = "orbe-preset-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(StartPresetPreference(defaults: defaults).preset == nil)
        StartPresetPreference(defaults: defaults).keep(.performance)
        #expect(StartPresetPreference(defaults: defaults).launch(automated: false) == .performance)
        #expect(StartPresetPreference(defaults: defaults).launch(automated: true) == nil)
        defaults.set("turbo", forKey: StartPresetPreference.key)
        #expect(StartPresetPreference(defaults: defaults).preset == nil, "a value of no profile is none")
    }
}
