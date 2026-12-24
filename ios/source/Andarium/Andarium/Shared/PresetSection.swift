// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22), with the person's own profile since 2026-12-23; not part of Andarium.

import AndariumCore
import GuestHostCore
import SwiftUI

/// What Home's performance profiles say.
enum PresetWords {
    static let note = String(
        localized: "A profile sets the vCPUs, the memory, the resolution and the refresh rate of the next start. Your apps and files stay as they are.")
    static let custom = String(localized: "Your own settings: they are none of the three profiles.")

    /// The person's own profile (`OwnPreset`).
    static let own = String(localized: "My profile")
    static let ownEmpty = String(localized: "Saves the settings in force, to come back to them with one tap.")
    static let ownSave = String(localized: "Save the current settings")
    static let ownReplace = String(localized: "Replace with the current settings")
    static let ownRemove = String(localized: "Delete my profile")
    static let ownOptions = String(localized: "Options of my profile")
    static let ownSymbol = "person.fill"

    /// "4 vCPUs · 3 GiB · 786 × 1704 · 60 Hz · Density: Large": what the
    /// profile sets, with the density and the orientation where they are not
    /// the ones a new installation has.
    static func values(of own: OwnPreset, layout: GuestDisplayLayout?) -> String {
        let settings = StartPreset.Settings(
            cores: own.cores, memoryMiB: own.memoryMiB, scale: own.scale, rate: own.rate)
        let more: [String?] = [
            own.density == .standard ? nil : DensityWords.summary(of: own.density),
            own.orientation == .auto ? nil : OrientationWords.name(of: own.orientation),
        ]
        return ResolutionWords.joined(
            [values(of: settings, layout: layout)]
                + more.compactMap { $0?.replacingOccurrences(of: " ", with: "\u{00A0}") })
    }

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
            let ownInForce = model.ownPresetInForce
            let inForce = ownInForce ? nil : model.presetInForce
            HomeSection(title: "Performance profile") {
                ForEach(StartPreset.allCases, id: \.self) { preset in
                    if preset != StartPreset.allCases.first { RowDivider() }
                    row(preset, selected: preset == inForce)
                }
                RowDivider()
                if let own = model.ownPreset {
                    ownRow(own.admitted(on: model.host), selected: ownInForce)
                } else {
                    emptyOwnRow
                }
            } footer: {
                SectionNote(inForce == nil && !ownInForce ? PresetWords.custom : PresetWords.note)
            }
            .id("preset")
        }
    }

    /// The person's own profile, and what can be done with it.
    private func ownRow(_ own: OwnPreset, selected: Bool) -> some View {
        let layout = model.resolutionLayout(of: own.scale, points: model.displayPoints)
        let values = PresetWords.values(of: own, layout: layout)
        return HStack(spacing: 0) {
            Button { model.applyOwnPreset() } label: {
                HStack(spacing: 12) {
                    IconTile(symbol: PresetWords.ownSymbol, color: .purple)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(PresetWords.own)
                        Text(values)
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
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(PresetWords.own), \(values)")
            .accessibilityInputLabels([PresetWords.own])
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("home-preset-own")
            Menu {
                Button(PresetWords.ownReplace, systemImage: "square.and.arrow.down") { model.saveOwnPreset() }
                    .disabled(selected)
                Button(PresetWords.ownRemove, systemImage: "trash", role: .destructive) { model.removeOwnPreset() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(PresetWords.ownOptions)
            .accessibilityIdentifier("home-preset-own-options")
            .padding(.trailing, 6)
        }
    }

    /// The place of the person's own profile while none is saved.
    private var emptyOwnRow: some View {
        Button { model.saveOwnPreset() } label: {
            HStack(spacing: 12) {
                IconTile(symbol: PresetWords.ownSymbol, color: .purple)
                VStack(alignment: .leading, spacing: 1) {
                    Text(PresetWords.own)
                    Text(PresetWords.ownEmpty)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(PresetWords.ownSave)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(PresetWords.own), \(PresetWords.ownSave)")
        .accessibilityInputLabels([PresetWords.own, PresetWords.ownSave])
        .accessibilityIdentifier("home-preset-own-save")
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
