// SPDX-License-Identifier: GPL-3.0-or-later
// Tracks only text TinyFlow itself inserted into the current editor, for spacing and edit commands.

import Foundation

public struct InsertedBuffer: Equatable, Sendable {
    public private(set) var text: String = ""
    private var lastChunk: String = ""

    public init() {}

    /// Record text TinyFlow just inserted (including any automatic leading space or newline).
    public mutating func track(_ value: String) {
        guard !value.isEmpty else { return }
        text += value
        if text.count > 8192 {
            text = String(text.suffix(4096))
        }
        lastChunk = value
    }

    /// Number of characters to delete for "delete that"/"undo that" (the last inserted chunk).
    public mutating func consumeUndoLast() -> Int {
        guard !lastChunk.isEmpty else { return 0 }
        let count = lastChunk.count
        if text.hasSuffix(lastChunk) {
            text.removeLast(lastChunk.count)
        } else if count <= text.count {
            text.removeLast(count)
        } else {
            text = ""
        }
        lastChunk = ""
        return count
    }

    /// Number of characters to delete for "delete word": the last word plus its trailing whitespace.
    public mutating func consumeDeleteWord() -> Int {
        let chars = Array(text)
        var trimmedCount = chars.count
        while trimmedCount > 0, chars[trimmedCount - 1].isWhitespace {
            trimmedCount -= 1
        }
        var wordStart = trimmedCount
        while wordStart > 0, !chars[wordStart - 1].isWhitespace {
            wordStart -= 1
        }
        let count = chars.count - wordStart
        guard count > 0 else { return 0 }
        text = String(chars[..<wordStart])
        lastChunk = ""
        return count
    }

    /// Delete one character of TinyFlow's own inserted text; returns 0 when there is nothing to delete.
    public mutating func consumeBackspace() -> Int {
        guard !text.isEmpty else { return 0 }
        text.removeLast()
        lastChunk = ""
        return 1
    }

    public mutating func clear() {
        text = ""
        lastChunk = ""
    }

    public func spacingBefore(_ next: String) -> String {
        Utterance.spacingBefore(previous: text, next: next)
    }
}
