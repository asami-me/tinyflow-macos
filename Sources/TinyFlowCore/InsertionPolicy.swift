// SPDX-License-Identifier: GPL-3.0-or-later
// Pure fail-closed insertion target classification shared by the app and unit tests.

import Foundation

public enum InsertionTargetKind: Equatable, Sendable {
    case editable
    case secure
    case notEditable
}

public enum InsertionPolicy {
    /// Roles that accept text insertion even when kAXEditableAttribute is unavailable.
    public static let textRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField",
    ]

    /// Classify a focused element without reading its contents.
    /// Secure fields always win, even if they claim to be editable.
    public static func classify(role: String?, subrole: String?, editable: Bool?) -> InsertionTargetKind {
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
            return .secure
        }
        if editable == true { return .editable }
        if let role, textRoles.contains(role) { return .editable }
        return .notEditable
    }

    /// Clipboard + ⌘V fallback is only allowed for an identified editable target whose AX insertion failed.
    /// A secure or unrecognised target must never be pasted into.
    public static func shouldFallbackToClipboard(role: String?, subrole: String?,
                                                 editable: Bool?, axInsertionSucceeded: Bool) -> Bool {
        guard !axInsertionSucceeded else { return false }
        return classify(role: role, subrole: subrole, editable: editable) == .editable
    }
}
