// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import AndariumCore
import SwiftUI

/// Home's "Prepared code", below Performance: a way out for a start that the
/// translated code would spoil (`PreparedCodePreference`). It is there where a
/// build carries the code, and applies at the next start.
struct PreparedCodeSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.guest != nil, model.translatedLibrariesAvailable {
            HomeSection(title: "Prepared code") {
                OptionRow(title: String(localized: "Use the prepared code"), symbol: "bolt.fill") {
                    Toggle("Use the prepared code", isOn: $model.preparedCodeOn)
                        .labelsHidden()
                        .accessibilityIdentifier("prepared-code")
                }
            } footer: {
                SectionNote(Self.note(isOn: model.preparedCodeOn))
            }
            .id("prepared-code")
        }
    }

    static func note(isOn: Bool) -> String {
        isOn
            ? String(localized: "Android\u{2019}s libraries and interface run as code prepared for this chip, which is much faster. Turn it off only if Android no longer starts or its screen misbehaves.")
            : String(localized: "Off: Android interprets everything and is much slower. Turn it on again once you know where the problem comes from.")
    }
}
