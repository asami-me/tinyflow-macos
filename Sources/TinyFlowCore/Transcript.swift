// SPDX-License-Identifier: GPL-3.0-or-later
// Parser for TinyASR's JSON streaming events (commit / replace / partial / eou).

import Foundation

public enum TranscriptError: Error, CustomStringConvertible {
    case invalidJSON

    public var description: String { "TinyASR returned invalid event JSON" }
}

public struct Transcript: Sendable {
    private var committed: String = ""
    private var partialText: String = ""
    private var partialJoin: Bool = false
    private var eou: Float = 0

    public init() {}

    /// Apply one JSON event array. Returns the recognised event types in order.
    @discardableResult
    public mutating func accept(_ json: String) throws -> [String] {
        guard let data = json.data(using: .utf8),
              let events = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { throw TranscriptError.invalidJSON }

        var kinds: [String] = []
        for event in events {
            guard let type = event["type"] as? String else { continue }
            switch type {
            case "commit":
                _ = Self.appendWords(&committed, event["words"] as? [[String: Any]])
                clearPartial()
                kinds.append(type)
            case "replace":
                // TinyPar reflows the entire utterance when finishing.
                committed = ""
                _ = Self.appendWords(&committed, event["words"] as? [[String: Any]])
                clearPartial()
                kinds.append(type)
            case "partial":
                var preview = ""
                let openJoin = Self.appendWords(&preview, event["open"] as? [[String: Any]])
                let tailJoin = Self.appendWords(&preview, event["tail"] as? [[String: Any]])
                partialJoin = openJoin ?? tailJoin ?? false
                partialText = preview
                kinds.append(type)
            case "eou":
                let p = (event["p"] as? NSNumber)?.floatValue ?? 0
                if p > eou { eou = p }
                kinds.append(type)
            default:
                continue
            }
        }
        return kinds
    }

    private mutating func clearPartial() {
        partialText = ""
        partialJoin = false
    }

    /// Append words honoring TinyASR's join flag; returns the join flag of the first non-empty word.
    private static func appendWords(_ sb: inout String, _ words: [[String: Any]]?) -> Bool? {
        guard let words else { return nil }
        var firstJoin: Bool?
        for word in words {
            guard let part = word["text"] as? String, !part.isEmpty else { continue }
            let join = (word["join"] as? Bool) ?? false
            if firstJoin == nil { firstJoin = join }
            if !sb.isEmpty, !join,
               let last = sb.last, !last.isWhitespace,
               let first = part.first, !first.isWhitespace {
                sb.append(" ")
            }
            sb.append(part)
        }
        return firstJoin
    }

    /// Text shown while listening: finalized words plus the current in-progress guess.
    public func preview() -> String {
        if partialText.isEmpty { return committed }
        if committed.isEmpty { return partialText }
        let needsSpace = !partialJoin
            && !(committed.last?.isWhitespace ?? false)
            && !(partialText.first?.isWhitespace ?? false)
        return committed + (needsSpace ? " " : "") + partialText
    }

    /// Number of committed UTF-16 characters in `preview()`, used to color the live caption.
    public var committedLength: Int { committed.utf16.count }

    /// Highest end-of-turn probability in the last pushed events, consumed once.
    public mutating func takeEou() -> Float {
        let p = eou
        eou = 0
        return p
    }

    /// Final, full-context text suitable for insertion.
    public var finalText: String {
        committed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
