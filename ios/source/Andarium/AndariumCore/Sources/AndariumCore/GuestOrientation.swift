// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation

/// The Display sheet's "Orientation": which way up Android starts. The engine
/// tells Android how the iPhone is held; what Android does with it is its own
/// setting, which the image this application carries sets from the start's
/// words (`StartFolder`) at every start. The person can still turn on
/// Auto-rotate inside Android, and has it until the next start.
public enum GuestOrientation: String, CaseIterable, Equatable, Sendable {
    /// Android turns with the device.
    case auto
    case portrait
    case landscape
}

/// The orientation the person chose; automatic until they do.
public struct GuestOrientationPreference {
    /// The stored value's key in the defaults database: a string, the raw
    /// value of a `GuestOrientation`.
    public static let key = "orbe.orientation"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var orientation: GuestOrientation {
        defaults.string(forKey: Self.key).flatMap(GuestOrientation.init(rawValue:)) ?? .auto
    }

    public func keep(_ orientation: GuestOrientation) {
        defaults.set(orientation.rawValue, forKey: Self.key)
    }

    /// The value a launch begins with: the kept one on a launch of the
    /// person's own, automatic on a harness's, which keeps nothing.
    public func launch(automated: Bool) -> GuestOrientation { automated ? .auto : orientation }
}
