// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import Foundation
import Testing
@testable import AndariumCore

/// Home's "Use the prepared code": on until the person turns it off.
struct PreparedCodeTests {
    @Test func itIsOnUntilThePersonTurnsItOffAndNothingIsStoredWhileOn() throws {
        let name = "orbe-prepared-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let kept = PreparedCodePreference(defaults: defaults)
        #expect(kept.isOn)
        kept.keep(true)
        #expect(defaults.object(forKey: PreparedCodePreference.key) == nil)
        kept.keep(false)
        #expect(!PreparedCodePreference(defaults: defaults).isOn)
        #expect(!kept.launch(automated: false))
        // A harness's launch says itself what it wants.
        #expect(kept.launch(automated: true))
        kept.keep(true)
        #expect(PreparedCodePreference(defaults: defaults).isOn)
        #expect(defaults.object(forKey: PreparedCodePreference.key) == nil)
    }
}
