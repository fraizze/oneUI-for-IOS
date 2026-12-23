// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import Foundation
import Testing
@testable import AndariumCore

/// The folder a start reads the release from when it adds words to the kernel's
/// command line (`StartFolder`).
struct StartFolderTests {
    private static let own = "console=hvc0 androidboot.boot_devices=virtio androidboot.hardware=uml\n"

    /// A release and a library folder of the test's own.
    private func withRelease(root: Bool = true, _ body: (_ release: URL, _ library: URL) throws -> Void) throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("orbe-start-\(UUID().uuidString)")
        defer { try? files.removeItem(at: base) }
        let release = base.appendingPathComponent("App/andarium-system")
        let library = base.appendingPathComponent("Library")
        for folder in ["boot", "guest"] + (root ? ["root"] : []) {
            try files.createDirectory(at: release.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try files.createDirectory(at: library, withIntermediateDirectories: true)
        try Data("{\"release_id\": \"r\"}\n".utf8).write(to: release.appendingPathComponent(StartFolder.manifestFile))
        try Data(Self.own.utf8).write(to: release.appendingPathComponent(StartFolder.commandLineFile))
        try Data("disk".utf8).write(to: release.appendingPathComponent("guest/system.img"))
        if root { try Data("ramdisk".utf8).write(to: release.appendingPathComponent(StartFolder.rootImageFile)) }
        try body(release, library)
    }

    private func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

    @Test func theWordsSayTheRateAndTheProfileWhereOneIsInForce() {
        #expect(StartFolder.words(preset: nil, rate: .thirty) == ["androidboot.orbe.refresh=30"])
        #expect(StartFolder.words(preset: .performance, rate: .sixty) == [
            "androidboot.orbe.profile=performance", "androidboot.orbe.refresh=60",
        ])
        for preset in StartPreset.allCases {
            for rate in RefreshRate.allCases {
                #expect(StartFolder.words(preset: preset, rate: rate).allSatisfy(StartFolder.isAdmitted))
            }
        }
    }

    @Test func theFolderHasTheManifestAsItIsTheWordsAfterTheReleasesOwnAndTheDiskThroughALink() throws {
        try withRelease { release, library in
            let words = StartFolder.words(preset: .eco, rate: .thirty)
            let folder = try StartFolder.make(
                from: release, at: library.appendingPathComponent(StartFolder.name), adding: words)
            #expect(
                try Data(contentsOf: folder.appendingPathComponent(StartFolder.manifestFile))
                    == Data(contentsOf: release.appendingPathComponent(StartFolder.manifestFile)))
            #expect(
                try text(folder.appendingPathComponent(StartFolder.commandLineFile))
                    == "console=hvc0 androidboot.boot_devices=virtio androidboot.hardware=uml "
                    + "androidboot.orbe.profile=eco androidboot.orbe.refresh=30\n")
            #expect(try text(folder.appendingPathComponent("guest/system.img")) == "disk")
            let kind = try FileManager.default.attributesOfItem(
                atPath: folder.appendingPathComponent("guest").path)[.type] as? FileAttributeType
            #expect(kind == .typeSymbolicLink, "the disk was copied")
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("root").path), "no root asked")
        }
    }

    @Test func aStartWithRootHasTheImageItselfAndNotALink() throws {
        try withRelease { release, library in
            let folder = try StartFolder.make(
                from: release, at: library.appendingPathComponent(StartFolder.name), adding: [], root: true)
            let image = folder.appendingPathComponent(StartFolder.rootImageFile)
            #expect(try text(image) == "ramdisk")
            let kind = try FileManager.default.attributesOfItem(atPath: image.path)[.type] as? FileAttributeType
            #expect(kind == .typeRegular)
            #expect(try text(folder.appendingPathComponent(StartFolder.commandLineFile)) == Self.own, "no word was added")
        }
        try withRelease(root: false) { release, library in
            #expect(throws: StartFolder.Problem.rootImage) {
                try StartFolder.make(
                    from: release, at: library.appendingPathComponent(StartFolder.name), adding: [], root: true)
            }
        }
    }

    /// The folder of the last start is replaced, whatever became of the release its link names, and the release is
    /// left as it was.
    @Test func theNextStartReplacesTheFolderAndTheReleaseIsNeverTouched() throws {
        try withRelease { release, library in
            let place = library.appendingPathComponent(StartFolder.name)
            try StartFolder.make(from: release, at: place, adding: ["androidboot.orbe.refresh=30"], root: true)
            // The application was updated: the bundle is somewhere else now, and the link names nothing.
            let moved = release.deletingLastPathComponent().appendingPathComponent("updated-system")
            try FileManager.default.moveItem(at: release, to: moved)
            try StartFolder.make(from: moved, at: place, adding: ["androidboot.orbe.refresh=60"])
            #expect(try text(place.appendingPathComponent(StartFolder.commandLineFile)).hasSuffix("androidboot.orbe.refresh=60\n"))
            #expect(!FileManager.default.fileExists(atPath: place.appendingPathComponent("root").path))
            #expect(try text(place.appendingPathComponent("guest/system.img")) == "disk")
            #expect(try text(moved.appendingPathComponent(StartFolder.commandLineFile)) == Self.own)
            #expect(try text(moved.appendingPathComponent("guest/system.img")) == "disk", "the bundle's disk went with the link")
        }
    }

    @Test func onlyAFolderOfItsOwnNameIsEverReplaced() throws {
        try withRelease { release, library in
            let guest = library.appendingPathComponent("Guest")
            try FileManager.default.createDirectory(at: guest, withIntermediateDirectories: true)
            for place in [guest, library, release] {
                #expect(throws: StartFolder.Problem.notAStartFolder) {
                    try StartFolder.make(from: release, at: place, adding: [])
                }
                #expect(FileManager.default.fileExists(atPath: place.path))
            }
        }
    }

    @Test func aWordThatIsNotOrbesOwnOrWouldChangeTheOthersIsRefused() throws {
        for word in [
            "", "quiet", "androidboot.serialno=1", "androidboot.boot_devices=x", "androidboot.orbe.", "androidboot.orbe.refresh",
            "androidboot.orbe.refresh=", "androidboot.orbe.=60", "androidboot.orbe.refresh=60 init=/bin/sh",
            "androidboot.orbe.refresh=\"60", "androidboot.orbe.refresh=60=1", "androidboot.orbe.refresh=60\n",
        ] {
            #expect(!StartFolder.isAdmitted(word), "\(word)")
            #expect(throws: StartFolder.Problem.word(word)) { try StartFolder.extended(Self.own, with: [word]) }
        }
        // The release's own words stay as they are, whatever ends them.
        for end in ["", "\n", " \n", "\n\n"] {
            #expect(try StartFolder.extended("a=1 b" + end, with: ["androidboot.orbe.refresh=60"]) == "a=1 b androidboot.orbe.refresh=60\n")
        }
    }

    @Test func aPathTheKernelsArgumentsCannotCarryIsRefused() throws {
        try withRelease { release, library in
            let place = library.appendingPathComponent("Application Support").appendingPathComponent(StartFolder.name)
            #expect(throws: StartFolder.Problem.path(place.path)) {
                try StartFolder.make(from: release, at: place, adding: [])
            }
        }
    }
}
