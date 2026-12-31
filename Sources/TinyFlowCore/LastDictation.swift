// SPDX-License-Identifier: GPL-3.0-or-later
// Memory-only Last dictation recovery (2 minute expiry, never persisted or written to disk).

import Foundation

public struct LastDictation: Sendable {
    public static let lifetime: TimeInterval = 120

    public private(set) var text: String?
    public private(set) var expiresAt: Date?

    public init() {}

    public mutating func set(_ text: String, now: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clear()
            return
        }
        self.text = trimmed
        self.expiresAt = now.addingTimeInterval(Self.lifetime)
    }

    public mutating func clear() {
        text = nil
        expiresAt = nil
    }

    /// Returns the current text if still within its 2 minute lifetime, otherwise clears and returns nil.
    public mutating func activeText(now: Date = Date()) -> String? {
        guard let text, let expiresAt, now < expiresAt else {
            clear()
            return nil
        }
        return text
    }

    public func remaining(now: Date = Date()) -> TimeInterval {
        guard let expiresAt else { return 0 }
        return max(0, expiresAt.timeIntervalSince(now))
    }
}
