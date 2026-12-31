// SPDX-License-Identifier: GPL-3.0-or-later
// Crash sentinel for model loading; "Reset speech engine" clears these markers.

import Foundation

public struct EngineGuard: Sendable {
    public let directory: URL

    public init(directory: URL = EngineGuard.defaultDirectory()) {
        self.directory = directory
    }

    public static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TinyFlow", isDirectory: true)
    }

    public var loadingMarker: URL {
        directory.appendingPathComponent("engine_loading", isDirectory: false)
    }

    public var blockedMarker: URL {
        directory.appendingPathComponent("engine_blocked", isDirectory: false)
    }

    public var isLoading: Bool {
        FileManager.default.fileExists(atPath: loadingMarker.path)
    }

    public var isBlocked: Bool {
        FileManager.default.fileExists(atPath: blockedMarker.path)
    }

    private func touch(_ url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data())
    }

    public func markLoading() throws {
        try touch(loadingMarker)
    }

    public func clearLoading() {
        try? FileManager.default.removeItem(at: loadingMarker)
    }

    public func markBlocked() throws {
        try touch(blockedMarker)
    }

    public func reset() throws {
        let fm = FileManager.default
        try? fm.removeItem(at: loadingMarker)
        try? fm.removeItem(at: blockedMarker)
    }
}
