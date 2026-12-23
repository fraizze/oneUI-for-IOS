// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import Foundation

/// The Display sheet's "Refresh rate": the most frames a second Android draws
/// from its next start. 120 is the 120 Hz display, which the engine gives a run
/// at its start (`HighRefresh`); 30 and 60 are what Android is told on the
/// 60 Hz display (`StartFolder`), where the image it carries reads it.
public enum RefreshRate: Int, CaseIterable, Equatable, Sendable {
    case thirty = 30
    case sixty = 60
    case oneTwenty = 120

    /// What a new installation starts with.
    public static let standard = RefreshRate.sixty

    /// The rates the sheet lists, the slowest first: 120 only where it is on
    /// offer (`HighRefresh.isOffered`), so that no rate is listed that the
    /// screen cannot show.
    public static func choices(highRefreshOffered: Bool) -> [RefreshRate] {
        highRefreshOffered ? [.thirty, .sixty, .oneTwenty] : [.thirty, .sixty]
    }

    /// The rate a display gets from this choice: 120 is 60 on a display that is
    /// not offered it, and the choice itself stays as it was made.
    public func shown(highRefreshOffered: Bool) -> RefreshRate {
        self == .oneTwenty && !highRefreshOffered ? .sixty : self
    }

    /// The choice from the two values that are kept: the 120 Hz setting and
    /// whether Android is held to 30, which the 120 Hz setting outranks.
    public static func chosen(highRefreshOn: Bool, heldToThirty: Bool) -> RefreshRate {
        if highRefreshOn { return .oneTwenty }
        return heldToThirty ? .thirty : .sixty
    }
}

/// Whether Android is held to 30 frames a second. The other two rates need no
/// value of their own: 120 is `HighRefreshPreference`, and 60 is neither.
public struct ThirtyFramesPreference {
    /// The stored value's key in the defaults database; a missing value is the
    /// default, off.
    public static let key = "orbe.thirtyFrames"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The last value kept; off until one is.
    public var isOn: Bool { defaults.object(forKey: Self.key) as? Bool ?? false }

    public func keep(_ on: Bool) {
        defaults.set(on, forKey: Self.key)
    }

    /// The value a launch begins with: the kept one on a launch of the
    /// person's own, and the default on a harness's, which keeps nothing.
    public func launch(automated: Bool) -> Bool { automated ? false : isOn }
}
