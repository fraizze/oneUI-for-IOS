// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.

import Foundation

extension TwoDiskStorage {
    /// Before a newer Android first starts on the data: a snapshot of the
    /// data as it is, in the person's own list, where it stays until they
    /// delete it.
    ///
    /// The update's own copy (`InstanceFiles.snapshotPrefix`) puts the data
    /// back when Android never comes up, and goes as soon as it does. This one
    /// is for what shows later: with it the data returns to the state from
    /// before the update, which the earlier version of the app can open. It is
    /// a clone, so it takes no space until Android writes.
    ///
    /// It returns nil, and the update goes on, where no update is about to
    /// begin and where the data cannot be kept: Android was not shut down, or
    /// there is no room.
    @discardableResult
    public func keepBeforeUpdate(named name: String, now: Date = Date()) -> SnapshotSummary? {
        guard case .update = startPlan() else { return nil }
        return try? createSnapshot(named: name, now: now)
    }
}
