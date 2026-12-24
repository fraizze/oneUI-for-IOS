// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation
import GuestHostCore

/// The Display sheet's "Display density": how large Android draws text, icons
/// and buttons, whatever the resolution is. It multiplies the density the
/// engine tells Android for the resolution (160 dots an inch for each guest
/// pixel to a point), so it changes how much fits on the screen and not one
/// pixel of what is drawn. Android reads the density when it starts.
public enum DisplayDensity: String, CaseIterable, Equatable, Sendable {
    case small
    case standard
    case large
    case largest

    /// The narrowest display Android's interface is made for, in its own
    /// density-independent pixels: a density that leaves less is not offered.
    public static let leastWidth = 320.0

    /// What the density of the resolution is multiplied by.
    public var factor: Double {
        switch self {
        case .small: 0.85
        case .standard: 1
        case .large: 1.1
        case .largest: 1.2
        }
    }

    /// The density Android is told where the resolution's own is
    /// `dotsPerInch`.
    public func applied(to dotsPerInch: Int) -> Int {
        Int((Double(dotsPerInch) * factor).rounded())
    }

    /// How many density-independent pixels a side of `points` has.
    public func width(points: Double) -> Int {
        Int((points / factor).rounded())
    }

    /// The densities a display offers whose shorter side has `points`: those
    /// that leave Android's interface room, and the standard one always. With
    /// no size known yet, all of them.
    public static func choices(points: Double?) -> [DisplayDensity] {
        guard let points else { return allCases }
        return allCases.filter { $0 == .standard || points / $0.factor >= leastWidth }
    }

    /// The density a display gets from this choice: one it does not offer is
    /// the largest it does, and the choice itself stays as it was made.
    public func shown(points: Double?) -> DisplayDensity {
        let offered = Self.choices(points: points)
        return offered.contains(self) ? self : offered.last ?? .standard
    }
}

/// The density the person chose; the standard one until they do.
public struct DisplayDensityPreference {
    /// The stored value's key in the defaults database: a string, the raw
    /// value of a `DisplayDensity`.
    public static let key = "orbe.density"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var density: DisplayDensity {
        defaults.string(forKey: Self.key).flatMap(DisplayDensity.init(rawValue:)) ?? .standard
    }

    public func keep(_ density: DisplayDensity) {
        defaults.set(density.rawValue, forKey: Self.key)
    }

    /// The value a launch begins with: the kept one on a launch of the
    /// person's own, the standard one on a harness's, which keeps nothing.
    public func launch(automated: Bool) -> DisplayDensity { automated ? .standard : density }
}
