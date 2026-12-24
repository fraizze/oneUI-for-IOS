// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import Foundation

/// What the settings in force may make of the next start, beyond the memory
/// that iOS is likely to end the application over, which Home already says
/// (`MemoryWarning`). None of them keeps a start from being made: each is a
/// setting the person may have good reasons for.
public enum StartCaution: Equatable, Sendable {
    /// One vCPU: Android waits for itself, and says that applications do not
    /// answer.
    case oneProcessor
    /// Less memory than Android and one large application need together.
    case littleMemory
    /// More memory than leaves the graphics theirs (`MemoryPolicy.graphicsLineMiB`).
    case graphicsMemory
    /// Android's storage may still grow by more than this device has free.
    case storage
    /// More pixels a second than the device draws without getting hot.
    case pixels

    /// Below this, Android closes the application behind the one in use.
    public static let comfortableMemoryMiB = 2048
    /// The pixels a second of a full-screen iPhone at a scale of 2 and 60
    /// frames a second, and a quarter more.
    public static let comfortablePixelsPerSecond = 786 * 1704 * 60 * 5 / 4

    /// The cautions of the settings in force, the one that matters most first.
    /// - `pixels` is the size of the guest's display; nil while it is not
    ///   known.
    /// - `heldBytes` is what the guest's storage takes on this device now.
    public static func list(
        guest: Guest, host: HostDevice, pixels: Int?, rate: RefreshRate, heldBytes: UInt64
    ) -> [StartCaution] {
        var cautions: [StartCaution] = []
        let capacity = UInt64(max(guest.pendingCapacityGiB ?? guest.capacityGiB, 0)) * Limits.bytesPerGiB
        let left = capacity > heldBytes ? capacity - heldBytes : 0
        if left > host.freeStorageBytes { cautions.append(.storage) }
        if guest.cores == 1 { cautions.append(.oneProcessor) }
        if guest.memoryMiB < comfortableMemoryMiB { cautions.append(.littleMemory) }
        if host.memory.isShortOfGraphicsMemory(guest.memoryMiB, vCPUs: guest.cores),
           !host.memory.isAboveSafe(guest.memoryMiB, vCPUs: guest.cores) {
            cautions.append(.graphicsMemory)
        }
        if let pixels, pixels * rate.rawValue > comfortablePixelsPerSecond { cautions.append(.pixels) }
        return cautions
    }
}
