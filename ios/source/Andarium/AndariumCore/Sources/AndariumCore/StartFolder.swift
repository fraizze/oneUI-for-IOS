// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-22); not part of Andarium.

import Foundation

/// The folder a start reads the Android release from when it has something of
/// its own to tell Android.
///
/// The engine takes a release as a folder and passes the words of
/// `boot/kernel-command-line.txt` to the kernel, where Android reads each
/// `androidboot.name=value` as the property `ro.boot.name`. The application's
/// own folder is part of its signed bundle and never changes, so a start that
/// adds words gets a small folder beside the guest's:
///
/// - `release-manifest.json`: a copy, byte for byte (the engine ties the
///   translated libraries to its digest);
/// - `boot/kernel-command-line.txt`: the release's words, then the added ones;
/// - `guest`: a link to the bundle's folder with the system disk and its
///   layout. The disk is not copied: it is over a gibibyte and is only read;
/// - `root/init_boot-magisk.img`: a copy where the start has root (the engine
///   refuses a link there), and nothing otherwise.
///
/// The folder is made anew at every start, since the bundle moves when the
/// application is updated, and holds nothing of the person's.
public enum StartFolder {
    /// The folder's name, in `Library`. Its path goes to Linux in a kernel
    /// argument that cannot carry a space, as the guest's does.
    public static let name = "OrbeStart"

    static let manifestFile = "release-manifest.json"
    static let commandLineFile = "boot/kernel-command-line.txt"
    static let guestFolder = "guest"
    static let rootImageFile = "root/init_boot-magisk.img"

    public enum Problem: Error, Equatable {
        /// The folder to replace is not one this type makes.
        case notAStartFolder
        /// A word the kernel or the engine would read as something else.
        case word(String)
        /// The release's command line is not text.
        case commandLine
        /// The start has root and the release carries no root image.
        case rootImage
        /// The path has a character a kernel argument cannot carry.
        case path(String)
    }

    /// What a start tells Android: the refresh rate, the profile where the
    /// settings in force are one's, and the orientation where it is not the
    /// automatic one, which is what Android takes a start for that says none.
    /// Android keeps what it was told and applies a value only when it
    /// changes, so what the person sets inside Android stays until something
    /// else is picked here.
    public static func words(
        preset: StartPreset?, rate: RefreshRate, orientation: StartOrientation = .auto
    ) -> [String] {
        var words: [String] = []
        if let preset { words.append("androidboot.orbe.profile=\(preset.rawValue)") }
        words.append("androidboot.orbe.refresh=\(rate.rawValue)")
        if orientation != .auto { words.append("androidboot.orbe.orientation=\(orientation.rawValue)") }
        return words
    }

    /// Whether `word` is one a start may add: a property of Orbe's own with a
    /// value of letters, digits and hyphens. The engine refuses a release that
    /// sets what it sets itself, or that names a disk, and quotes and spaces
    /// would change the words around it.
    static func isAdmitted(_ word: String) -> Bool {
        let prefix = "androidboot.orbe."
        guard word.hasPrefix(prefix) else { return false }
        let parts = word.dropFirst(prefix.count).split(separator: "=", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        return parts.allSatisfy { part in
            part.unicodeScalars.allSatisfy { scalar in
                switch scalar {
                case "a"..."z", "A"..."Z", "0"..."9", "-", "_": true
                default: false
                }
            }
        }
    }

    /// The release's command line with `words` after its own.
    static func extended(_ release: String, with words: [String]) throws -> String {
        for word in words where !isAdmitted(word) { throw Problem.word(word) }
        var text = release
        while let last = text.unicodeScalars.last, last == " " || last == "\n" || last == "\t" || last == "\r" {
            text.unicodeScalars.removeLast()
        }
        return (words.isEmpty ? text : text + " " + words.joined(separator: " ")) + "\n"
    }

    /// Makes the folder at `folder` for a start of `release` and returns it.
    /// Whatever it throws, the start can go on from `release` itself, which
    /// this never writes to: only what was to be added is lost.
    @discardableResult
    public static func make(
        from release: URL, at folder: URL, adding words: [String], root: Bool = false,
        files: FileManager = .default
    ) throws -> URL {
        // Only a folder of this name is ever removed.
        guard folder.lastPathComponent == name, folder.standardizedFileURL != release.standardizedFileURL else {
            throw Problem.notAStartFolder
        }
        guard folder.path.unicodeScalars.allSatisfy({ !" ,\t\n\"'".unicodeScalars.contains($0) }) else {
            throw Problem.path(folder.path)
        }
        let ownWords = try Data(contentsOf: release.appendingPathComponent(commandLineFile))
        guard let own = String(data: ownWords, encoding: .utf8) else { throw Problem.commandLine }
        let text = try extended(own, with: words)
        let manifest = try Data(contentsOf: release.appendingPathComponent(manifestFile))

        // Removing the folder removes the link in it and not what it names.
        if (try? files.attributesOfItem(atPath: folder.path)) != nil { try files.removeItem(at: folder) }
        let commandLine = folder.appendingPathComponent(commandLineFile)
        try files.createDirectory(at: commandLine.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manifest.write(to: folder.appendingPathComponent(manifestFile))
        try Data(text.utf8).write(to: commandLine)
        try files.createSymbolicLink(
            at: folder.appendingPathComponent(guestFolder),
            withDestinationURL: release.appendingPathComponent(guestFolder))
        if root {
            let image = release.appendingPathComponent(rootImageFile)
            guard files.fileExists(atPath: image.path) else { throw Problem.rootImage }
            let copy = folder.appendingPathComponent(rootImageFile)
            try files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: image, to: copy)
        }
        return folder
    }
}
