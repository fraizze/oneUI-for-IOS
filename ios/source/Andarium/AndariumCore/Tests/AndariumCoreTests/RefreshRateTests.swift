// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import Foundation
import Testing
@testable import AndariumCore

/// The Display sheet's refresh rates: which are listed, what a display that is
/// not offered 120 Hz makes of one, and what is kept.
struct RefreshRateTests {
    @Test func everyScreenHasThirtyAndSixtyAndOnlyAnOfferedOneHundredAndTwenty() {
        #expect(RefreshRate.choices(highRefreshOffered: false) == [.thirty, .sixty])
        #expect(RefreshRate.choices(highRefreshOffered: true) == [.thirty, .sixty, .oneTwenty])
        #expect(RefreshRate.standard == .sixty)
        // A rate that is ticked is always one that is listed.
        for offered in [false, true] {
            for rate in RefreshRate.allCases {
                #expect(RefreshRate.choices(highRefreshOffered: offered).contains(rate.shown(highRefreshOffered: offered)))
            }
        }
    }

    @Test func hundredAndTwentyIsSixtyWhereItIsNotOfferedAndTheOthersStay() {
        #expect(RefreshRate.oneTwenty.shown(highRefreshOffered: false) == .sixty)
        #expect(RefreshRate.oneTwenty.shown(highRefreshOffered: true) == .oneTwenty)
        for rate in [RefreshRate.thirty, .sixty] {
            #expect(rate.shown(highRefreshOffered: false) == rate && rate.shown(highRefreshOffered: true) == rate)
        }
    }

    @Test func theChoiceIsReadFromTheTwoValuesThatAreKept() {
        #expect(RefreshRate.chosen(highRefreshOn: false, heldToThirty: false) == .sixty)
        #expect(RefreshRate.chosen(highRefreshOn: false, heldToThirty: true) == .thirty)
        #expect(RefreshRate.chosen(highRefreshOn: true, heldToThirty: false) == .oneTwenty)
        // An install of Andarium that had 120 Hz on keeps it, whatever else is stored.
        #expect(RefreshRate.chosen(highRefreshOn: true, heldToThirty: true) == .oneTwenty)
    }

    @Test func thirtyIsOffUntilKeptAndAHarnessLaunchStartsWithoutIt() throws {
        let name = "orbe-rate-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let preference = ThirtyFramesPreference(defaults: defaults)
        #expect(!preference.isOn && !preference.launch(automated: false))
        preference.keep(true)
        #expect(ThirtyFramesPreference(defaults: defaults).launch(automated: false))
        #expect(!ThirtyFramesPreference(defaults: defaults).launch(automated: true))
        preference.keep(false)
        #expect(!ThirtyFramesPreference(defaults: defaults).isOn)
    }
}
