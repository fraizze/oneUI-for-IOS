// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation
import Testing
@testable import AndariumCore

/// The Display sheet's density and orientation: what each is worth, which ones
/// a display offers and what is kept.
struct DisplayChoicesTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "orbe-display-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func aDensityMultipliesTheResolutionsOwnAndTheStandardOneLeavesIt() {
        #expect(DisplayDensity.allCases.map { $0.applied(to: 320) } == [272, 320, 352, 384])
        #expect(DisplayDensity.allCases.map { $0.applied(to: 240) } == [204, 240, 264, 288])
        #expect(DisplayDensity.standard.applied(to: 419) == 419)
        // A larger density leaves fewer of Android's own pixels to a side.
        #expect(DisplayDensity.allCases.map { $0.width(points: 393) } == [462, 393, 357, 328])
    }

    /// Android's interface is made for 320 of its own pixels at least: a density that leaves less is not offered,
    /// and the standard one always is.
    @Test func aDisplayOffersTheDensitiesThatLeaveAndroidRoom() {
        #expect(DisplayDensity.choices(points: 393) == [.small, .standard, .large, .largest])
        #expect(DisplayDensity.choices(points: 375) == [.small, .standard, .large])
        #expect(DisplayDensity.choices(points: 320) == [.small, .standard])
        #expect(DisplayDensity.choices(points: 250) == [.standard])
        #expect(DisplayDensity.choices(points: nil) == DisplayDensity.allCases, "no size is known yet")
        for points in stride(from: 200.0, through: 1100, by: 1) {
            for density in DisplayDensity.choices(points: points) where density != .standard {
                #expect(points / density.factor >= DisplayDensity.leastWidth, "\(density) at \(points)")
            }
        }
    }

    @Test func aDensityTheDisplayDoesNotOfferIsShownAsTheLargestItDoes() {
        #expect(DisplayDensity.largest.shown(points: 393) == .largest)
        #expect(DisplayDensity.largest.shown(points: 375) == .large)
        #expect(DisplayDensity.large.shown(points: 320) == .standard)
        #expect(DisplayDensity.small.shown(points: 250) == .standard)
        #expect(DisplayDensity.largest.shown(points: nil) == .largest)
    }

    @Test func theDensityIsKeptAndAHarnessLaunchHasTheStandardOne() throws {
        try withDefaults { defaults in
            let kept = DisplayDensityPreference(defaults: defaults)
            #expect(kept.density == .standard, "nothing chosen")
            kept.keep(.large)
            #expect(kept.density == .large && kept.launch(automated: false) == .large)
            #expect(kept.launch(automated: true) == .standard)
            defaults.set("huge", forKey: DisplayDensityPreference.key)
            #expect(kept.density == .standard, "a word of no density is none")
        }
    }

    @Test func theOrientationIsKeptAndAHarnessLaunchHasTheAutomaticOne() throws {
        try withDefaults { defaults in
            let kept = StartOrientationPreference(defaults: defaults)
            #expect(kept.orientation == .auto, "nothing chosen")
            kept.keep(.landscape)
            #expect(kept.orientation == .landscape && kept.launch(automated: false) == .landscape)
            #expect(kept.launch(automated: true) == .auto)
            defaults.set("sideways", forKey: StartOrientationPreference.key)
            #expect(kept.orientation == .auto)
        }
    }

    /// Android is told the orientation only where one is chosen: with none it keeps what the person set inside it.
    @Test func theStartSaysAnOrientationOnlyWhereOneIsChosen() {
        #expect(StartFolder.words(preset: nil, rate: .sixty, orientation: .auto) == ["androidboot.orbe.refresh=60"])
        #expect(StartFolder.words(preset: .eco, rate: .thirty, orientation: .landscape) == [
            "androidboot.orbe.profile=eco", "androidboot.orbe.refresh=30", "androidboot.orbe.orientation=landscape",
        ])
        for orientation in StartOrientation.allCases {
            #expect(StartFolder.words(preset: .eco, rate: .sixty, orientation: orientation).allSatisfy(StartFolder.isAdmitted))
        }
    }
}
