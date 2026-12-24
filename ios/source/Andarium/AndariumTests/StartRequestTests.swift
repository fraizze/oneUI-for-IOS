// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import AndariumCore
import AndariumCoreTestSupport
import Foundation
import GuestHostCore
import Testing
import UIKit
@testable import Andarium

/// The engine's stand-in in a build of the tests that has no Android
/// (`ios/build/engine-stand-in.c`): it starts nothing and keeps what each start
/// asked for.
private nonisolated enum StandIn {
    private typealias Start = @convention(c) (
        UnsafePointer<CChar>, UnsafeMutablePointer<kernarium_runtime_boot>, UnsafeMutablePointer<UnsafePointer<CChar>?>
    ) -> Int32

    private static func lookUp() -> Start? {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)     // RTLD_DEFAULT
        guard kernarium_runtime_loader_select(1) == 0, let symbol = dlsym(everywhere, "orbe_stand_in_start") else {
            return nil
        }
        return unsafeBitCast(symbol, to: Start.self)
    }

    static var isThere: Bool { lookUp() != nil }

    /// The start of the guest whose data disk is at `path`, as the engine
    /// received it, and the kernel's words in the release it was given.
    static func start(disk path: String) -> (boot: kernarium_runtime_boot, words: String)? {
        var boot = kernarium_runtime_boot()
        var words: UnsafePointer<CChar>?
        guard let start = lookUp(), start(path, &boot, &words) != 0, let text = words else { return nil }
        return (boot, String(cString: text))
    }
}

/// What the person sets is what the engine is asked for. The application's own
/// start runs, with nothing of it replaced but the preparation of the guest's
/// files, and the request is read where it arrives. The real engine would start
/// Android, so a build that has it skips these.
@MainActor
@Suite(.serialized, .enabled(if: StandIn.isThere, "the engine of this build is the real one"))
struct StartRequestTests {
    private let host = HostDevice(
        name: "iPhone", processorCount: 6,
        memory: MemoryPolicy(
            maximumsMiB: Array(repeating: 3072, count: 6), defaultsMiB: Array(repeating: 2560, count: 6)),
        freeStorageBytes: 120_000_000_000
    )
    private let points = CGSize(width: 393, height: 852)

    private func release() throws -> URL {
        try #require(Bundle.main.resourceURL).appendingPathComponent(SystemFolder.name)
    }

    /// Starts a new guest on an iPhone's screen once `set` has made the
    /// settings, and gives what the engine was asked for.
    private func start(_ set: (AppModel) -> Void) async throws -> (boot: kernarium_runtime_boot, words: String) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let carried = try SystemFolder.release(in: release())
        let storage = TwoDiskStorage(
            locations: GuestLocations(directory: directory), release: carried.identity, releaseDirectory: try release())
        let model = AppModel(
            guest: Guest.fresh(on: host), host: host,
            system: SystemInfo(version: "17", release: "r2", kernel: "Linux 6.18", architecture: "arm64", appVersion: "1"),
            capabilities: .device, createRequirementBytes: 1
        )
        model.launchApplied = true
        model.memoryLimitBytes = UInt64(8) << 30
        model.screenDidChange(nativeScale: 3, maximumFramesPerSecond: 60)
        model.displayPointsDidChange(points)
        model.rootAvailable = carried.root != nil
        let runtime = LiveRuntime(
            model: model, storage: storage, marker: PauseMarker(url: directory.appendingPathComponent("pause.json")))
        runtime.rootRelease = carried.root
        runtime.prepareFilesOverride = { _ in }
        model.driver = runtime
        model.snapshotDriver = runtime
        set(model)

        model.start(.normal)
        // What the guest's display says once it has its size (`GuestMetalView.reportLayout`).
        let layout = try #require(GuestDisplayLayout(scale: model.resolution, points: points, nativeScale: 3))
        let view = GuestMetalView(frame: .zero, device: nil)
        runtime.viewDidLayout(
            view, GuestDisplayGeometry(pixelSize: layout.pixelSize, dotsPerInch: UInt32(layout.dotsPerInch)))
        // The stand-in starts nothing, so the start ends as one that failed.
        let deadline = ContinuousClock.now + .seconds(20)
        while model.phase != .failed, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.phase == .failed)
        return try #require(StandIn.start(disk: storage.dataDiskPath), "the engine was asked for nothing")
    }

    @Test(arguments: StartPreset.allCases)
    func aProfileReachesTheEngine(_ preset: StartPreset) async throws {
        let (cores, memory, scale, rate): (UInt32, UInt32, Double, Int) = switch preset {
        case .eco: (3, 2048, 1.5, 30)
        case .balanced: (6, 2560, 2, 60)
        case .performance: (6, 2560, 1.5, 60)
        }
        let (boot, words) = try await start { $0.apply(preset) }
        #expect(boot.guest_processor_count == cores && boot.guest_memory_mib == memory)
        #expect(boot.width == UInt32(393 * scale) && boot.height == UInt32(852 * scale))
        #expect(boot.dots_per_inch == UInt32(160 * scale))
        #expect(words.hasSuffix(" androidboot.orbe.profile=\(preset.rawValue) androidboot.orbe.refresh=\(rate)\n"))
    }

    @Test func everySettingMadeByHandReachesTheEngine() async throws {
        let (boot, words) = try await start { model in
            model.guest?.cores = 4
            model.guest?.memoryMiB = 1536
            model.guest?.setCapacity(64)
            model.chooseResolution(.factor(2.5))
            model.density = .large
            model.guestOrientation = .landscape
            model.setRefreshRate(.thirty)
        }
        #expect(boot.guest_processor_count == 4 && boot.guest_memory_mib == 1536 && boot.android_data_gib == 64)
        #expect(boot.width == 982 && boot.height == 2130 && boot.dots_per_inch == 440)
        #expect(boot.android_boot_mode == 1 && boot.android_root == 0)
        // The release's own words first, then what this start adds.
        let own = try String(contentsOf: release().appendingPathComponent(SystemFolder.commandLine), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(words == own + " androidboot.orbe.refresh=30 androidboot.orbe.orientation=landscape\n")
    }

    /// The folder made for a start leads to the release's own system disk, and
    /// has the root image when the start has root.
    @Test func theFolderOfAStartHasWhatTheEngineLooksFor() async throws {
        let (boot, _) = try await start { $0.guest?.root.on = true }
        #expect(boot.android_root == 1 && boot.android_safe_mode == 0)
        let folder = URL(fileURLWithPath: boot.android_release_path.map { String(cString: $0) } ?? "")
        #expect(folder.lastPathComponent == StartFolder.name)
        let bundled = try release()
        let given = try SystemFolder.release(in: folder).identity
        let own = try SystemFolder.release(in: bundled).identity
        #expect(given == own)
        let image = "root/init_boot-magisk.img"
        let isCopied = FileManager.default.contentsEqual(
            atPath: folder.appendingPathComponent(image).path, andPath: bundled.appendingPathComponent(image).path)
        #expect(isCopied)
    }
}
