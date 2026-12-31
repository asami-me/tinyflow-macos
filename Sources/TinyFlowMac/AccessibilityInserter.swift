// SPDX-License-Identifier: GPL-3.0-or-later
// Fail-closed Accessibility insertion. Reads only role/subrole/editability, never surrounding text.

import ApplicationServices
import Foundation
import TinyFlowCore

public enum InsertionMethod: String {
    case accessibility
    case clipboard
}

public struct InsertionOutcome {
    public let method: InsertionMethod?
    public let rejectedReason: String?
    public let targetDescription: String

    public var succeeded: Bool { method != nil }
}

public enum AccessibilityBridge {
    public static func isTrusted(prompt: Bool = false) -> Bool {
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    private static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return error == .success ? value : nil
    }

    public static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
        guard error == .success, let value else { return nil }
        return (value as! AXUIElement)
    }

    public struct FocusedTarget {
        public let element: AXUIElement
        public let role: String?
        public let subrole: String?
        public let editable: Bool?
        public let kind: InsertionTargetKind

        public var description: String {
            "role=\(role ?? "nil") subrole=\(subrole ?? "nil") editable=\(editable.map(String.init) ?? "nil") kind=\(kind)"
        }
    }

    public static func inspectFocusedTarget() -> FocusedTarget? {
        guard let element = focusedElement() else { return nil }
        let role = copyAttribute(element, kAXRoleAttribute) as? String
        let subrole = copyAttribute(element, kAXSubroleAttribute) as? String
        let editable = copyAttribute(element, "AXIsEditable") as? Bool
        let kind = InsertionPolicy.classify(role: role, subrole: subrole, editable: editable)
        return FocusedTarget(element: element, role: role, subrole: subrole, editable: editable, kind: kind)
    }

    public static func setSelectedText(on element: AXUIElement, text: String) -> Bool {
        let error = AXUIElementSetAttributeValue(
            element, kAXSelectedTextAttribute as CFString, text as CFTypeRef)
        return error == .success
    }
}

public enum Inserter {
    public enum Mode {
        case automatic
        case clipboardOnly
    }

    /// Returns a human-readable outcome; no surrounding content is read and secure fields are rejected.
    public static func insert(_ text: String, mode: Mode = .automatic) -> InsertionOutcome {
        guard !text.isEmpty else {
            return InsertionOutcome(method: nil, rejectedReason: "empty text", targetDescription: "none")
        }
        guard AccessibilityBridge.isTrusted(prompt: false) else {
            return InsertionOutcome(
                method: nil, rejectedReason: "Accessibility permission not granted",
                targetDescription: "not inspected")
        }
        guard let target = AccessibilityBridge.inspectFocusedTarget() else {
            return InsertionOutcome(
                method: nil, rejectedReason: "no focused accessibility element",
                targetDescription: "none")
        }
        let description = target.description
        switch target.kind {
        case .secure:
            return InsertionOutcome(
                method: nil, rejectedReason: "secure text field rejected (fail closed)",
                targetDescription: description)
        case .notEditable:
            return InsertionOutcome(
                method: nil, rejectedReason: "focused element is not an editable text field",
                targetDescription: description)
        case .editable:
            if mode == .automatic {
                if AccessibilityBridge.setSelectedText(on: target.element, text: text) {
                    return InsertionOutcome(
                        method: .accessibility, rejectedReason: nil, targetDescription: description)
                }
                // AX insertion failed on a verified editable field: fall back to clipboard + ⌘V.
                if ClipboardInserter.insert(text: text) {
                    return InsertionOutcome(
                        method: .clipboard,
                        rejectedReason: "AX insertion failed; pasted clipboard fallback",
                        targetDescription: description)
                }
                return InsertionOutcome(
                    method: nil, rejectedReason: "AX insertion and clipboard fallback both failed",
                    targetDescription: description)
            } else {
                if ClipboardInserter.insert(text: text) {
                    return InsertionOutcome(
                        method: .clipboard, rejectedReason: nil, targetDescription: description)
                }
                return InsertionOutcome(
                    method: nil, rejectedReason: "clipboard paste failed",
                    targetDescription: description)
            }
        }
    }
}
