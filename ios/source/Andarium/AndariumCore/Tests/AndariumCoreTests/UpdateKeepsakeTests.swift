// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import Foundation
import Testing
@testable import AndariumCore

/// The copy of the data that stays after an update of Android.
@Suite(.enabled(if: temporaryVolumeClones), .serialized)
struct UpdateKeepsakeTests {
    /// The releases of versions 1.1 and 1.2 of this app, as their manifests name them.
    private let before = snapshotRelease("20261214-los24-r39", build: 72)
    private let after = snapshotRelease("20261224-oneuiforios-r40", build: 73, sha: String(repeating: "b", count: 64))

    @Test func theDataOfTheEarlierVersionIsKeptOnceAndTheUpdateGoesOn() async throws {
        let fixture = try await SnapshotFixture.make(release: before, marker: 7)
        defer { fixture.cleanUp() }
        let newer = fixture.app(on: after)
        #expect(newer.startPlan() == .update(from: before.releaseID, to: after.releaseID))
        let kept = try #require(newer.keepBeforeUpdate(named: "Before 1.2"))
        #expect(kept.name == "Before 1.2" && kept.releaseID == before.releaseID)
        try await newer.prepareStart(fixture.guest)
        // The update has begun, and has its own copy: nothing more is kept.
        #expect(newer.keepBeforeUpdate(named: "Again") == nil)
        try newer.files.booted(release: after)
        #expect(newer.startPlan() == .normal)
        #expect(newer.keepBeforeUpdate(named: "Again") == nil)
        #expect(newer.snapshotListing().items.map(\.name) == ["Before 1.2"])
    }

    @Test func goingBackFromItGivesTheEarlierVersionItsDataAgain() async throws {
        let fixture = try await SnapshotFixture.make(release: before, marker: 7)
        defer { fixture.cleanUp() }
        let newer = fixture.app(on: after)
        let kept = try #require(newer.keepBeforeUpdate(named: "Before 1.2"))
        try await newer.prepareStart(fixture.guest)
        try newer.files.booted(release: after)
        try TestDisk.write(fixture.data, at: 0, count: 4096, value: 9)
        try newer.files.complete(release: after, now: Date().addingTimeInterval(60))
        // The earlier app refuses the data as it is now, and opens it once the copy is back.
        #expect(fixture.storage.startPlan()?.allowsStart != true)
        _ = try newer.restoreSnapshot(kept.id, guest: fixture.guest)
        #expect(fixture.storage.startPlan() == .normal)
        #expect(try TestDisk.read(fixture.data, at: 0) == [7])
    }

    @Test func dataAndroidDidNotCloseIsNotKeptAndDoesNotStopTheUpdate() async throws {
        let fixture = try await SnapshotFixture.make(release: before, shutDown: false)
        defer { fixture.cleanUp() }
        let newer = fixture.app(on: after)
        #expect(newer.keepBeforeUpdate(named: "Before 1.2") == nil)
        try await newer.prepareStart(fixture.guest)
        #expect(newer.snapshotListing().items.isEmpty)
    }
}
