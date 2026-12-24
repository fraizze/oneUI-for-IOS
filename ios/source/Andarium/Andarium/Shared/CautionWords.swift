// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import AndariumCore
import Foundation

/// What Home says of the settings that may make Android unstable or slow
/// (`StartCaution`): one card with a line for each.
enum CautionWords {
    static let title = String(localized: "Check these settings")

    @MainActor
    static func text(of cautions: [StartCaution], model: AppModel) -> String {
        cautions.map { line(of: $0, model: model) }.joined(separator: "\n")
    }

    @MainActor
    private static func line(of caution: StartCaution, model: AppModel) -> String {
        let guest = model.guest
        switch caution {
        case .storage:
            let capacity = Formats.size(gib: guest?.pendingCapacityGiB ?? guest?.capacityGiB ?? 0)
            let free = Formats.size(bytes: model.host.freeStorageBytes)
            return String(
                localized: "Storage: Android may grow to \(capacity) and only \(free) are free here. If this device fills up, Android stops and can lose data.")
        case .oneProcessor:
            return String(localized: "Processor: with one vCPU, Android is slow and says that apps are not responding.")
        case .littleMemory:
            let comfortable = Formats.size(mib: StartCaution.comfortableMemoryMiB)
            return String(
                localized: "Memory: below \(comfortable), Android closes apps by itself and large ones may not open.")
        case .graphicsMemory:
            let line = Formats.size(mib: model.host.memory.graphicsLineMiB(vCPUs: guest?.cores ?? 1))
            return String(localized: "Memory: above \(line), little is left for graphics, and games or videos may close.")
        case .pixels:
            return String(
                localized: "Resolution: this many pixels at this refresh rate heat the device, and motion may be less smooth.")
        }
    }
}
