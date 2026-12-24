// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import Foundation

/// Home's "Use the prepared code": whether Android's libraries and interface
/// run from the machine code translated from them ahead of time
/// (`TranslatedLibrariesStart`). Andarium has no such switch: its list of
/// translated files was run on devices before it shipped. This version's list
/// is longer, so a person whose Android no longer comes up, or misbehaves, can
/// start without it, and tell whether it is the reason.
public struct PreparedCodePreference {
    /// The stored value's key in the defaults database: a Boolean, there only
    /// while the code is off.
    public static let key = "orbe.preparedCode"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// On until the person turns it off.
    public var isOn: Bool { defaults.object(forKey: Self.key) as? Bool ?? true }

    public func keep(_ on: Bool) {
        if on { defaults.removeObject(forKey: Self.key) } else { defaults.set(false, forKey: Self.key) }
    }

    /// The value a launch begins with: the kept one on a launch of the
    /// person's own, on on a harness's, which states its own (`ANDARIUM_AOT`).
    public func launch(automated: Bool) -> Bool { automated || isOn }
}
