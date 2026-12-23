// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import AndariumCore
import GuestHostCore
import SwiftUI

/// What Home's performance profiles say.
enum PresetWords {
    static let note = String(
        localized: "A profile sets the vCPUs, the memory, the resolution and the refresh rate of the next start. Your apps and files stay as they are.")
    static let custom = String(localized: "Your own settings: they are none of the three profiles.")

    static func name(of preset: StartPreset) -> String {
        switch preset {
        case .eco: String(localized: "Power saving")
        case .balanced: String(localized: "Balanced")
        case .performance: String(localized: "Performance")
        }
    }

    /// What the profile also sets inside Android, which has one of the same
    /// name.
    static func line(of preset: StartPreset) -> String {
        switch preset {
        case .eco: String(localized: "Short animations and Android\u{2019}s battery saver.")
        case .balanced: String(localized: "The rate falls while nothing moves.")
        case .performance: String(localized: "The rate never falls, and animations are quicker.")
        }
    }

    static func symbol(of preset: StartPreset) -> String {
        switch preset {
        case .eco: "leaf.fill"
        case .balanced: "scalemass.fill"
        case .performance: "bolt.fill"
        }
    }

    static func color(of preset: StartPreset) -> Color {
        switch preset {
        case .eco: .green
        case .balanced: .blue
        case .performance: .orange
        }
    }

    /// "3 vCPUs · 2 GiB · 590 × 1278 · 30 Hz": what the profile sets on this
    /// device, the pixels once Home has read the window.
    static func values(of settings: StartPreset.Settings, layout: GuestDisplayLayout?) -> String {
        let parts: [String?] = [
            CountWords.vcpus(settings.cores), Formats.size(mib: settings.memoryMiB),
            layout.map { ResolutionWords.pixels($0) }, RefreshRateWords.name(of: settings.rate),
        ]
        return ResolutionWords.joined(parts.compactMap { $0?.replacingOccurrences(of: " ", with: "\u{00A0}") })
    }

    /// What VoiceOver reads for a profile.
    static func spoken(_ preset: StartPreset, settings: StartPreset.Settings, layout: GuestDisplayLayout?) -> String {
        let parts: [String?] = [
            name(of: preset), CountWords.vcpus(settings.cores), Formats.size(mib: settings.memoryMiB),
            layout.map { ResolutionWords.spokenPixels($0) }, RefreshRateWords.name(of: settings.rate), line(of: preset),
        ]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}

/// Home's performance profile: three sets of settings, each with what it is on
/// this device, and a tick on the one in force (`AppModel.presetInForce`). A
/// tap applies it to the rows of Virtual machine above, which can still be
/// changed one by one; no row is ticked then. It takes effect at the next
/// start, as those rows do.
struct PresetSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.guest != nil {
            let inForce = model.presetInForce
            HomeSection(title: "Performance profile") {
                ForEach(StartPreset.allCases, id: \.self) { preset in
                    if preset != StartPreset.allCases.first { RowDivider() }
                    row(preset, selected: preset == inForce)
                }
            } footer: {
                SectionNote(inForce == nil ? PresetWords.custom : PresetWords.note)
            }
            .id("preset")
        }
    }

    private func row(_ preset: StartPreset, selected: Bool) -> some View {
        let settings = model.settings(of: preset)
        let layout = model.resolutionLayout(of: settings.scale, points: model.displayPoints)
        return Button { model.apply(preset) } label: {
            HStack(spacing: 12) {
                IconTile(symbol: PresetWords.symbol(of: preset), color: PresetWords.color(of: preset))
                VStack(alignment: .leading, spacing: 1) {
                    Text(PresetWords.name(of: preset))
                    Text(PresetWords.values(of: settings, layout: layout))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(PresetWords.line(of: preset))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PresetWords.spoken(preset, settings: settings, layout: layout))
        // Voice Control matches the name alone, as it is on the screen.
        .accessibilityInputLabels([PresetWords.name(of: preset)])
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("home-preset-\(preset.rawValue)")
    }
}
