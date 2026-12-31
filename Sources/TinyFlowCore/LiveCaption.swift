// SPDX-License-Identifier: GPL-3.0-or-later
// Tail formatting for the two-line live caption (newest words stay visible).

import Foundation

public enum LiveCaption {
    public struct Output: Equatable, Sendable {
        public let text: String
        public let committedLength: Int

        public init(text: String, committedLength: Int) {
            self.text = text
            self.committedLength = committedLength
        }
    }

    /// Keep at most `maxCharacters` characters from the end of the preview, preferring a word boundary,
    /// and adjust the committed UTF-16 length so two-tone coloring stays aligned.
    public static func tail(preview: String, committedLength: Int, maxCharacters: Int = 110) -> Output {
        let total = preview.count
        let committed = min(max(committedLength, 0), preview.utf16.count)
        guard maxCharacters > 0, total > maxCharacters else {
            return Output(text: preview, committedLength: committed)
        }
        let chars = Array(preview)
        var start = total - maxCharacters
        if start < total, !chars[start].isWhitespace {
            var probe = start
            while probe < total, !chars[probe].isWhitespace { probe += 1 }
            if probe < total { start = probe + 1 }
        }
        while start < total, chars[start].isWhitespace { start += 1 }
        let droppedUTF16 = String(chars[0..<start]).utf16.count
        let text = String(chars[start..<total])
        let adjusted = max(0, min(committed - droppedUTF16, text.utf16.count))
        return Output(text: text, committedLength: adjusted)
    }
}
