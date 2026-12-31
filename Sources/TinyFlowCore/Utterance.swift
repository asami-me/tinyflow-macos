// SPDX-License-Identifier: GPL-3.0-or-later
// Final transcript post-processing: replacements, conservative filler cleanup, whole-utterance commands.

import Foundation

public enum VoiceAction: Equatable, Sendable {
    case text(String)
    case undoLast
    case deleteWord
    case backspace
    case clearField
    case selectAll
    case copy
    case cut
    case paste
    case enter
}

private func makeRegex(_ pattern: String, ignoreCase: Bool = false) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
}

public struct ReplacementRule: Equatable, @unchecked Sendable {
    public let pattern: String
    public let replacement: String
    private let regex: NSRegularExpression?

    private init(pattern: String, replacement: String, regex: NSRegularExpression?) {
        self.pattern = pattern
        self.replacement = replacement
        self.regex = regex
    }

    public func apply(to input: String) -> String {
        guard let regex else { return input }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: replacement)
    }

    /// One rule per line: `phrase => replacement`, or `re:pattern => replacement` for a regular expression.
    public static func parse(_ text: String) -> [ReplacementRule] {
        var rules: [ReplacementRule] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let arrow = line.range(of: "=>"), arrow.lowerBound > line.startIndex else { continue }
            let patternText = String(line[..<arrow.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rawReplacement = String(line[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)
            let replacement = unescape(rawReplacement)
            if patternText.isEmpty { continue }
            let isRegex = patternText.hasPrefix("re:")
            let expression: NSRegularExpression?
            let template: String
            if isRegex {
                let body = String(patternText.dropFirst(3))
                expression = makeRegex(body, ignoreCase: true)
                template = replacement
            } else {
                expression = makeRegex("\\b\(NSRegularExpression.escapedPattern(for: patternText))\\b", ignoreCase: true)
                template = NSRegularExpression.escapedTemplate(for: replacement)
            }
            guard let expression else { continue }
            rules.append(ReplacementRule(pattern: patternText, replacement: template, regex: expression))
        }
        return rules
    }

    private static func unescape(_ raw: String) -> String {
        guard raw.contains("\\") else { return raw }
        var out = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            let char = raw[index]
            let next = raw.index(after: index)
            if char == "\\", next < raw.endIndex {
                switch raw[next] {
                case "n": out.append("\n"); index = raw.index(after: next); continue
                case "t": out.append("\t"); index = raw.index(after: next); continue
                case "\\": out.append("\\"); index = raw.index(after: next); continue
                default: break
                }
            }
            out.append(char)
            index = next
        }
        return out
    }

    public static func == (lhs: ReplacementRule, rhs: ReplacementRule) -> Bool {
        lhs.pattern == rhs.pattern && lhs.replacement == rhs.replacement
    }
}

public enum Utterance {
    private static let trailingPunctuation = makeRegex("[.?!,;:。？！，；：]+$")!
    private static let trailingOtherPunctuation = makeRegex("[?!,;:。？！，；：]+$")!
    private static let trailingWordDots = makeRegex("(?<=[\\p{L}\\p{N}])\\.+$")!
    private static let literalPrefix = makeRegex("^literal\\s+(.+)$", ignoreCase: true)!

    // Conservative hesitation sounds only. Ambiguous Arabic discourse words ("يعني", "طب", "بص", "آه")
    // stay untouched so meaning is never changed; add those as replacement rules if desired.
    private static let latinFiller = "(?:um+|uh+|erm+|hmm+|a+h+|e+h+)"
    private static let arabicFiller = "[اأإآ]ممم+"
    private static let fillerToken = "(?:\(latinFiller)|\(arabicFiller))"
    private static let latinOrArabicFiller = "(?:\(latinFiller)|[اأإآ]مم+)"
    private static let fillerBoundary = "(?<![\\p{L}\\p{N}\\p{M}])"
    private static let fillerEnd = "(?![\\p{L}\\p{N}\\p{M}])"
    private static let sentencePrefix = makeRegex("(?:^|[.!?؟…]\\s+)$")!
    private static let sentenceWord = makeRegex("([.!?؟…]\\s+)(\\p{Ll})")!
    private static let spaces = makeRegex("[ \\t]{2,}")!
    private static let fillerSentenceStart = makeRegex(
        "(^|[.!?؟…]\\s+)\(fillerToken)\\s*[.!?؟]+\\s*", ignoreCase: true)!
    private static let fillerFollowedByComma = makeRegex(
        "\(fillerBoundary)\(latinOrArabicFiller)\\s*[,،]\\s*", ignoreCase: true)!
    private static let fillerPrecededByComma = makeRegex(
        "\\s*[,،]\\s*\(fillerBoundary)\(latinOrArabicFiller)\(fillerEnd)", ignoreCase: true)!
    private static let fillerBeforePunctuation = makeRegex(
        "\\s*\(fillerBoundary)\(fillerToken)\\s*([.!?;:؟…])", ignoreCase: true)!
    private static let fillerTokenRegex = makeRegex(
        "\(fillerBoundary)\(fillerToken)\(fillerEnd)", ignoreCase: true)!

    /// Known macOS terminal emulators: these fields get command-friendly text (lowercase, no trailing punctuation).
    public static let terminalBundleIdentifiers: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        "com.vercel.hyper",
    ]

    public static func isTerminalBundle(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return terminalBundleIdentifiers.contains(identifier)
    }

    /// Filler removal targets English and Arabic only (base language code).
    public static func supportsFillerRemoval(languageCode: String?) -> Bool {
        guard let code = languageCode?.lowercased(), !code.isEmpty else { return false }
        let base = code.split(separator: "-").first?.split(separator: "_").first.map(String.init) ?? code
        return base == "en" || base == "ar"
    }

    public static func normalizeForCommand(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        let stripped = trailingPunctuation.stringByReplacingMatches(in: trimmed, options: [], range: range, withTemplate: "")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Leading separator for consecutive dictations into the same editor, using only what TinyFlow
    /// itself inserted. Never reads editor contents; commands and punctuation attach as spoken.
    public static func spacingBefore(previous: String, next: String) -> String {
        guard let last = previous.last, let first = next.first else { return "" }
        if last.isWhitespace || first.isWhitespace { return "" }
        if first.isLetter || first.isNumber || "\"'\u{201c}\u{2018}(@#".contains(first) {
            return " "
        }
        return ""
    }

    /// Lowercase and drop trailing sentence punctuation, keeping command dot tokens like `.` and `..`.
    public static func terminalText(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = trailingOtherPunctuation.stringByReplacingMatches(
            in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: "")
        text = trailingWordDots.stringByReplacingMatches(
            in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: "")
        text = trailingOtherPunctuation.stringByReplacingMatches(
            in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func replaceMatches(
        _ regex: NSRegularExpression,
        in text: String,
        transform: (NSTextCheckingResult, NSString) -> String
    ) -> String {
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var result = ""
        var cursor = 0
        for match in matches {
            let prefixRange = NSRange(location: cursor, length: match.range.location - cursor)
            result += ns.substring(with: prefixRange)
            result += transform(match, ns)
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }

    private static func matchesSentencePrefix(_ source: String, index: Int) -> Bool {
        if index == 0 { return true }
        let ns = source as NSString
        let prefix = ns.substring(to: index)
        return sentencePrefix.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) != nil
    }

    /// Drops hesitation sounds and the commas/spaces around them without rewording the rest.
    public static func removeFillers(_ text: String, capitalize: Bool = true) -> String {
        var out = text
        var changed = false
        var guardCount = 0
        var removedAtSentenceStart = false

        func track(_ source: String, index: Int) {
            if matchesSentencePrefix(source, index: index) { removedAtSentenceStart = true }
        }

        while true {
            let before = out
            out = replaceMatches(fillerSentenceStart, in: out) { match, ns in
                changed = true
                removedAtSentenceStart = true
                return ns.substring(with: match.range(at: 1))
            }
            let sourceA = out
            out = replaceMatches(fillerFollowedByComma, in: sourceA) { match, _ in
                track(sourceA, index: match.range.location)
                changed = true
                return ""
            }
            let sourceB = out
            out = replaceMatches(fillerPrecededByComma, in: sourceB) { match, _ in
                track(sourceB, index: match.range.location)
                changed = true
                return ""
            }
            let sourceC = out
            out = replaceMatches(fillerBeforePunctuation, in: sourceC) { match, ns in
                track(sourceC, index: match.range.location)
                changed = true
                return ns.substring(with: match.range(at: 1))
            }
            let sourceD = out
            out = replaceMatches(fillerTokenRegex, in: sourceD) { match, _ in
                track(sourceD, index: match.range.location)
                changed = true
                return ""
            }
            guardCount += 1
            if out == before || guardCount >= 6 { break }
        }

        if !changed { return text }
        out = spaces.stringByReplacingMatches(
            in: out, options: [], range: NSRange(out.startIndex..., in: out), withTemplate: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.contains(where: { $0.isLetter || $0.isNumber }) { return "" }

        if capitalize && removedAtSentenceStart {
            out = capitalizeFirst(out)
            out = replaceMatches(sentenceWord, in: out) { match, ns in
                ns.substring(with: match.range(at: 1))
                    + ns.substring(with: match.range(at: 2)).uppercased()
            }
        } else if capitalize {
            let start = text.drop(while: { $0.isWhitespace })
            if start.first?.isUppercase == true, out.first?.isLowercase == true {
                out = capitalizeFirst(out)
            }
        }
        return out
    }

    private static func capitalizeFirst(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        return String(first).uppercased() + text.dropFirst()
    }

    /// Returns nil when nothing should be inserted or executed.
    public static func process(
        raw: String,
        commands: Bool,
        replacements: [ReplacementRule] = [],
        terminal: Bool = false,
        fillers: Bool = true
    ) -> VoiceAction? {
        var text = terminal ? terminalText(raw) : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for rule in replacements {
            text = rule.apply(to: text).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.isEmpty { return nil }
        if commands {
            let ns = text as NSString
            let full = NSRange(location: 0, length: ns.length)
            if let match = literalPrefix.firstMatch(in: text, range: full), match.range == full {
                let literal = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                return .text(literal)
            }
        }
        if fillers {
            text = removeFillers(text, capitalize: !terminal)
            if text.isEmpty { return nil }
        }
        if !commands { return .text(text) }

        switch normalizeForCommand(text) {
        case "new line", "next line": return .text("\n")
        case "new paragraph", "next paragraph": return .text("\n\n")
        case "delete that", "scratch that", "undo that", "undo": return .undoLast
        case "delete word", "delete last word": return .deleteWord
        case "backspace", "back space": return .backspace
        case "clear all", "delete everything": return .clearField
        case "select all": return .selectAll
        case "copy", "copy that": return .copy
        case "cut", "cut that": return .cut
        case "paste", "paste that": return .paste
        case "press enter", "send that", "submit": return .enter
        case "period", "full stop": return .text(".")
        case "comma": return .text(",")
        case "question mark": return .text("?")
        case "exclamation mark", "exclamation point": return .text("!")
        default: return .text(text)
        }
    }
}
