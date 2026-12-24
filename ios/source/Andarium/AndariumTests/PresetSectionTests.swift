// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22), with the person's own profile since 2026-12-23; not part of Andarium.

import AndariumCore
import AndariumCoreTestSupport
import GuestHostCore
import SwiftUI
import Testing
import UIKit
@testable import Andarium

/// Home's performance profiles and the refresh rate in the model: what a
/// profile applies, which one is in force, what a start tells Android and what
/// is kept (`StartPresetTests` has the values, `DisplaySheetTests` the sheet).
@MainActor
@Suite(.serialized)
struct PresetSectionTests {
    private let host = HostDevice(
        name: "iPhone", processorCount: 6,
        memory: MemoryPolicy(
            maximumsMiB: Array(repeating: 3072, count: 6), defaultsMiB: Array(repeating: 2560, count: 6)),
        freeStorageBytes: 40_000_000_000
    )

    private func model(limit: UInt64 = UInt64(8) << 30, screen: Int = 60) -> AppModel {
        let model = AppModel(
            guest: Guest.fresh(on: host), host: host,
            system: SystemInfo(version: "17", release: "r2", kernel: "Linux 6.18", architecture: "arm64", appVersion: "1"),
            capabilities: .device, createRequirementBytes: 1
        )
        model.driver = StubDriver(plan: .normal)
        model.phase = .home
        model.memoryLimitBytes = limit
        model.screenDidChange(nativeScale: 3, maximumFramesPerSecond: screen)
        model.displayPointsDidChange(CGSize(width: 393, height: 852))
        return model
    }

    @Test func aNewMachineIsBalancedAndAProfileAppliesEverySettingOfItsOwn() throws {
        let model = model()
        let capacity = try #require(model.guest?.capacityGiB)
        #expect(model.presetInForce == .balanced)
        model.apply(.eco)
        #expect(model.guest?.cores == 3 && model.guest?.memoryMiB == 2048)
        #expect(model.chosenScale == .factor(1.5) && model.refreshRate == .thirty)
        #expect(model.presetInForce == .eco)
        #expect(model.startWords(asksForHighRefresh: false) == ["androidboot.orbe.profile=eco", "androidboot.orbe.refresh=30"])
        model.apply(.performance)
        #expect(model.guest?.cores == 6 && model.guest?.memoryMiB == 2560 && model.refreshRate == .sixty)
        #expect(model.presetInForce == .performance)
        model.apply(.balanced)
        #expect(model.chosenScale == .factor(2) && model.presetInForce == .balanced)
        #expect(model.guest?.capacityGiB == capacity, "a profile changed the storage")
    }

    /// On a device held to 4 GiB or less, the balanced and the performance profiles set the same values: the one
    /// picked is the one in force, and the one Android is told.
    @Test func whereTwoProfilesHaveTheSameValuesTheOnePickedIsInForce() {
        let model = model(limit: UInt64(2867) << 20)
        #expect(model.settings(of: .balanced) == model.settings(of: .performance))
        model.apply(.performance)
        #expect(model.presetInForce == .performance)
        #expect(model.startWords(asksForHighRefresh: false).first == "androidboot.orbe.profile=performance")
        model.apply(.balanced)
        #expect(model.presetInForce == .balanced)
    }

    @Test func aSettingChangedByHandLeavesNoProfileInForceUntilItIsBack() {
        let model = model()
        model.apply(.performance)
        model.setRefreshRate(.thirty)
        #expect(model.presetInForce == nil)
        #expect(model.startWords(asksForHighRefresh: false) == ["androidboot.orbe.refresh=30"])
        model.setRefreshRate(.sixty)
        #expect(model.presetInForce == .performance)
        model.guest?.cores = 5
        #expect(model.presetInForce == nil)
    }

    /// The person's own profile: every setting of the start comes back with one tap, and the storage never moves.
    @Test func theSettingsSavedAsMyProfileComeBackWithOneTap() throws {
        let model = model()
        #expect(model.ownPreset == nil && !model.ownPresetInForce)
        model.applyOwnPreset()
        #expect(model.presetInForce == .balanced, "a profile that is not there changed something")
        model.apply(.performance)
        model.guest?.cores = 4
        model.density = .large
        model.guestOrientation = .landscape
        model.saveOwnPreset()
        let capacity = model.guest?.capacityGiB
        #expect(model.ownPresetInForce && model.presetInForce == nil && model.pickedPreset == nil)
        #expect(model.startWords(asksForHighRefresh: false) == [
            "androidboot.orbe.refresh=60", "androidboot.orbe.orientation=landscape",
        ])
        model.apply(.eco)
        #expect(!model.ownPresetInForce && model.presetInForce == .eco)
        #expect(model.density == .large, "one of the three profiles changed the density")
        model.density = .standard
        model.guestOrientation = .auto
        model.applyOwnPreset()
        #expect(model.ownPresetInForce && model.guest?.cores == 4 && model.guest?.memoryMiB == 2560)
        #expect(model.chosenScale == .factor(1.5) && model.refreshRate == .sixty)
        #expect(model.density == .large && model.guestOrientation == .landscape)
        #expect(model.guest?.capacityGiB == capacity, "a profile changed the storage")
        model.removeOwnPreset()
        #expect(model.ownPreset == nil && !model.ownPresetInForce && model.guest?.cores == 4)
    }

    /// Settings that are both the person's and one of the three: the one that was picked last is ticked.
    @Test func whereMyProfileIsOneOfTheThreeTheOnePickedIsTicked() {
        let model = model()
        model.saveOwnPreset()
        #expect(model.ownPresetInForce && model.presetInForce == .balanced)
        model.apply(.balanced)
        #expect(!model.ownPresetInForce && model.presetInForce == .balanced)
        model.applyOwnPreset()
        #expect(model.ownPresetInForce)
    }

    @Test func theDensityTheOrientationAndMyProfileAreWrittenAndNotForAHarness() async throws {
        let name = "orbe-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = model()
        let keeper = PreferenceKeeper(model: model, defaults: defaults)
        keeper.start()
        model.density = .small
        model.guestOrientation = .portrait
        model.saveOwnPreset()
        await (try #require(keeper.pending, "nothing was queued")).value
        #expect(DisplayDensityPreference(defaults: defaults).density == .small)
        #expect(StartOrientationPreference(defaults: defaults).orientation == .portrait)
        #expect(OwnPresetPreference(defaults: defaults).preset == model.ownPreset)

        model.refreshRateDecidedByLaunch = true
        model.density = .large
        model.removeOwnPreset()
        keeper.keep()
        #expect(DisplayDensityPreference(defaults: defaults).density == .small, "a harness's choice was kept")
        #expect(OwnPresetPreference(defaults: defaults).preset != nil)
    }

    /// What may make Android unstable is said on Home, in one card, and a new machine is told nothing.
    @Test func homeSaysWhichSettingsToCheck() async throws {
        let model = model()
        #expect(model.startCautions.isEmpty)
        model.guest?.cores = 1
        model.guest?.capacityGiB = 256
        model.chooseResolution(.native)
        #expect(model.startCautions == [.storage, .oneProcessor, .pixels])
        let lines = CautionWords.text(of: model.startCautions, model: model).split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines.first == "Storage: Android may grow to 256 GiB and only 37.3 GiB are free here. If this device fills up, Android stops and can lose data.")
        model.setRefreshRate(.thirty)
        #expect(!model.startCautions.contains(.pixels))
    }

    /// 120 is told only by a start that asks for the 120 Hz display, at the size it boots at.
    @Test func aStartTellsHundredAndTwentyOnlyWithTheDisplayThatHasIt() {
        let model = model(screen: 120)
        model.apply(.performance)
        #expect(model.refreshRate == .oneTwenty && model.asksForHighRefresh)
        #expect(model.startWords(asksForHighRefresh: true).last == "androidboot.orbe.refresh=120")
        #expect(model.startWords(asksForHighRefresh: false).last == "androidboot.orbe.refresh=60")
    }

    @Test func theRateAndTheProfileAreWrittenWhenChosenAndNotForAHarness() async throws {
        let name = "orbe-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = model()
        let keeper = PreferenceKeeper(model: model, defaults: defaults)
        keeper.start()
        model.apply(.eco)
        await (try #require(keeper.pending, "the profile queued no write")).value
        #expect(StartPresetPreference(defaults: defaults).preset == .eco)
        #expect(ThirtyFramesPreference(defaults: defaults).isOn && !HighRefreshPreference(defaults: defaults).isOn)
        model.setRefreshRate(.sixty)
        await (try #require(keeper.pending)).value
        #expect(!ThirtyFramesPreference(defaults: defaults).isOn)

        model.refreshRateDecidedByLaunch = true
        model.setRefreshRate(.thirty)
        keeper.keep()
        #expect(!ThirtyFramesPreference(defaults: defaults).isOn, "a harness's choice was kept")
    }

    /// The three rows, the one in force ticked, as VoiceOver reads them.
    @Test func theSectionListsTheThreeProfilesWithTheirValues() async throws {
        let model = model()
        let lease = try await HostWindow.take()
        defer { lease.give() }
        let controller = UIHostingController(rootView: PresetSection().environment(model).frame(width: 390))
        lease.window.rootViewController = controller
        var rows: [NSObject] = []
        let deadline = ContinuousClock.now + .seconds(10)
        while rows.count < 3, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            controller.view.layoutIfNeeded()
            rows = ScreenTree.distinctNodes(in: controller.view).filter { $0.accessibilityLabel?.contains(" Hz, ") == true }
        }
        #expect(rows.compactMap(\.accessibilityLabel) == [
            "Power saving, 3 vCPUs, 2 GiB, 589 by 1278, 30 Hz, Short animations and Android\u{2019}s battery saver.",
            "Balanced, 6 vCPUs, 2.5 GiB, 786 by 1704, 60 Hz, The rate falls while nothing moves.",
            "Performance, 6 vCPUs, 2.5 GiB, 589 by 1278, 60 Hz, The rate never falls, and animations are quicker.",
        ])
        #expect(rows.map { $0.accessibilityTraits.contains(.selected) } == [false, true, false])
        #expect(rows.first?.accessibilityActivate() == true)
        #expect(model.pickedPreset == .eco && model.presetInForce == .eco)
    }

    /// The fourth row, the person's own: what it offers while nothing is saved, and its values once something is.
    @Test func theFourthRowSavesTheSettingsAndThenAppliesThem() async throws {
        let model = model()
        model.guest?.cores = 4
        let lease = try await HostWindow.take()
        defer { lease.give() }
        let controller = UIHostingController(rootView: PresetSection().environment(model).frame(width: 390))
        lease.window.rootViewController = controller
        func own() async throws -> NSObject? {
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(150))
                controller.view.layoutIfNeeded()
                let found = ScreenTree.distinctNodes(in: controller.view)
                    .first { $0.accessibilityLabel?.hasPrefix("My profile, ") == true }
                if let found { return found }
            }
            return nil
        }
        let empty = try #require(await own())
        #expect(empty.accessibilityLabel == "My profile, Save the current settings")
        #expect(empty.accessibilityActivate())
        #expect(model.ownPreset?.cores == 4)
        try await Task.sleep(for: .milliseconds(300))
        let saved = try #require(await own())
        #expect(saved.accessibilityLabel?.contains("4\u{00A0}vCPUs") == true, "\(String(describing: saved.accessibilityLabel))")
        #expect(saved.accessibilityTraits.contains(.selected))
        model.apply(.eco)
        #expect(saved.accessibilityActivate())
        #expect(model.guest?.cores == 4 && model.ownPresetInForce)
    }

    @Test func thereIsNoSectionWithoutAMachine() async throws {
        let model = model()
        model.guest = nil
        let lease = try await HostWindow.take()
        defer { lease.give() }
        let controller = UIHostingController(rootView: PresetSection().environment(model).frame(width: 390))
        lease.window.rootViewController = controller
        try await Task.sleep(for: .milliseconds(400))
        #expect(ScreenTree.distinctNodes(in: controller.view).allSatisfy { ($0.accessibilityLabel ?? "").isEmpty })
        model.apply(.eco)
        #expect(model.guest == nil && model.pickedPreset == nil)
    }
}
