// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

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
