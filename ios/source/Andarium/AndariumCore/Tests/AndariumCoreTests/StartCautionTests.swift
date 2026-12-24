// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-23); not part of Andarium.

import AndariumCoreTestSupport
import Foundation
import GuestHostCore
import Testing
@testable import AndariumCore

/// What Home says of settings that may make Android unstable or slow.
struct StartCautionTests {
    private func host(free: UInt64 = 40_000_000_000, memory: MemoryPolicy? = nil) -> HostDevice {
        HostDevice(
            name: "iPhone", processorCount: 6,
            memory: memory ?? MemoryPolicy(
                maximumsMiB: Array(repeating: 3072, count: 6), defaultsMiB: Array(repeating: 2560, count: 6)),
            freeStorageBytes: free)
    }

    private func cautions(
        _ change: (inout Guest) -> Void = { _ in }, on host: HostDevice? = nil, pixels: Int? = 786 * 1704,
        rate: RefreshRate = .sixty, held: UInt64 = 0
    ) -> [StartCaution] {
        let host = host ?? self.host()
        var guest = Guest.fresh(on: host)
        change(&guest)
        return StartCaution.list(guest: guest, host: host, pixels: pixels, rate: rate, heldBytes: held)
    }

    /// A new machine, and each of the three profiles, is warned about nothing.
    @Test func aNewMachineAndTheThreeProfilesHaveNone() {
        #expect(cautions().isEmpty)
        #expect(cautions(pixels: nil).isEmpty, "the size is not known yet")
        let host = host()
        for preset in StartPreset.allCases {
            let settings = preset.settings(
                on: host, choices: ResolutionChoices(nativeScale: 3), standardScale: .factor(2),
                offersHighRefresh: { _ in false })
            let factor = settings.scale.resolved(nativeScale: 3) ?? 3
            let found = cautions({
                $0.cores = settings.cores
                $0.memoryMiB = settings.memoryMiB
            }, pixels: Int(393 * factor) * Int(852 * factor), rate: settings.rate)
            #expect(found.isEmpty, "\(preset): \(found)")
        }
    }

    @Test func oneProcessorAndLittleMemoryAreSaid() {
        #expect(cautions({ $0.cores = 1 }) == [.oneProcessor])
        #expect(cautions({ $0.memoryMiB = 2047 }) == [.littleMemory])
        #expect(cautions({ $0.memoryMiB = 2048 }).isEmpty)
    }

    /// The storage grows as Android writes: what counts is what it may still take, not its whole size.
    @Test func theStorageIsSaidWhereItMayStillGrowBeyondTheFreeSpace() {
        let gib = Limits.bytesPerGiB
        let host = host(free: 20 * gib)
        #expect(cautions({ $0.capacityGiB = 21 }, on: host) == [.storage])
        #expect(cautions({ $0.capacityGiB = 20 }, on: host).isEmpty)
        #expect(cautions({ $0.capacityGiB = 21 }, on: host, held: gib).isEmpty, "a gibibyte of it is there already")
        #expect(cautions({ $0.pendingCapacityGiB = 64 }, on: host) == [.storage], "a growth that waits for the start")
        #expect(cautions({ $0.capacityGiB = 8 }, on: host, held: 9 * gib).isEmpty, "it holds more than its size")
    }

    /// Between the line of the graphics memory and the size iOS is likely to end the application over, which Home says
    /// by itself.
    @Test func theGraphicsMemoryIsSaidBelowTheSizeTheOtherWarningIsAbout() {
        let memory = MemoryPolicy(
            processorCount: 6, bound: { _ in 6144 }, defaultMemory: { _ in 4096 }, safeMemory: { _ in 5120 },
            defaultHoldsGraphics: { _ in false }, graphicsMemory: { memory, _ in 5632 - memory })
        let host = host(memory: memory)
        let line = memory.graphicsLineMiB(vCPUs: 6)
        #expect(line < 5120)
        #expect(cautions({ $0.memoryMiB = line }, on: host).isEmpty)
        #expect(cautions({ $0.memoryMiB = line + 1 }, on: host) == [.graphicsMemory])
        #expect(cautions({ $0.memoryMiB = 5121 }, on: host).isEmpty, "the closing warning is the one shown")
    }

    /// 60 frames a second at the iPhone's native resolution are too many pixels, and 30 are not.
    @Test func thePixelsOfASecondAreWhatCounts() {
        let native = 1179 * 2556
        #expect(cautions(pixels: native, rate: .sixty) == [.pixels])
        #expect(cautions(pixels: native, rate: .thirty).isEmpty)
        #expect(cautions(pixels: 786 * 1704, rate: .oneTwenty) == [.pixels])
    }

    @Test func whatMattersMostComesFirst() {
        #expect(cautions({
            $0.cores = 1
            $0.memoryMiB = 1024
            $0.capacityGiB = 256
        }, pixels: 1179 * 2556) == [.storage, .oneProcessor, .littleMemory, .pixels])
    }
}
