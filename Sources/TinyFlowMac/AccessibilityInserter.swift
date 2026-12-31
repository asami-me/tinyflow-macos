// SPDX-License-Identifier: GPL-3.0-or-later
// Fail-closed Accessibility insertion. Reads only role/subrole/editability, never surrounding text.

import AppKit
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

public enum TargetCaptureError: Error, CustomStringConvertible {
    case accessibilityNotTrusted
    case noFocusedElement
    case notEditable
    case secureField

    public var description: String {
        switch self {
        case .accessibilityNotTrusted: return "Accessibility permission not granted"
        case .noFocusedElement: return "no focused accessibility element"
        case .notEditable: return "focused element is not an editable text field"
        case .secureField: return "secure text field rejected (fail closed)"
        }
    }

    public var userMessage: String {
        switch self {
        case .accessibilityNotTrusted:
            return "Accessibility permission required. Open TinyFlow → Permissions."
        case .noFocusedElement, .notEditable:
            return "Focus a text field first."
        case .secureField:
            return "Secure text fields are not supported."
        }
    }
}

public struct TargetFrame: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
}

/// A single-use snapshot of the focused editable field captured when dictation starts.
/// Never reads contents; equality uses AX element identity plus focus metadata (role/frame/identifier).
public struct CapturedTarget {
    public let element: AXUIElement
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let role: String?
    public let subrole: String?
    public let editable: Bool?
    public let identifier: String?
    public let frame: TargetFrame?
    public let kind: InsertionTargetKind

    public var description: String {
        var parts = ["role=\(role ?? "nil")", "subrole=\(subrole ?? "nil")",
                     "editable=\(editable.map(String.init) ?? "nil")", "kind=\(kind)"]
        if let identifier, !identifier.isEmpty { parts.append("id=\(identifier)") }
        if let frame { parts.append("frame=\(Int(frame.x)),\(Int(frame.y)),\(Int(frame.width))x\(Int(frame.height))") }
        return parts.joined(separator: " ")
    }

    public func matches(_ other: CapturedTarget) -> Bool {
        guard kind == .editable, other.kind == .editable,
              pid == other.pid,
              role == other.role,
              subrole == other.subrole,
              editable == other.editable,
              identifier == other.identifier,
              frame == other.frame else { return false }
        if CFEqual(element, other.element) { return true }
        // AppKit can return distinct AX wrappers for the same NSTextView/text area across lookups;
        // fall back to exact metadata identity (same process, role, identifier and on-screen frame).
        if let frame, frame.width > 0, frame.height > 0 {
            return true
        }
        return false
    }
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

    /// Capture the current focused editable target; fail closed on secure/non-text fields and missing AX trust.
    public static func captureTarget() -> Result<CapturedTarget, TargetCaptureError> {
        guard isTrusted(prompt: false) else { return .failure(.accessibilityNotTrusted) }
        guard let element = focusedElement() else { return .failure(.noFocusedElement) }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return .failure(.noFocusedElement) }
        let role = copyAttribute(element, kAXRoleAttribute) as? String
        let subrole = copyAttribute(element, kAXSubroleAttribute) as? String
        let editable = copyAttribute(element, "AXIsEditable") as? Bool
        let kind = InsertionPolicy.classify(role: role, subrole: subrole, editable: editable)
        switch kind {
        case .secure: return .failure(.secureField)
        case .notEditable: return .failure(.notEditable)
        case .editable: break
        }
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        let identifier = copyAttribute(element, "AXIdentifier") as? String
        let frame = copyFrame(of: element)
        return .success(CapturedTarget(
            element: element, pid: pid, bundleIdentifier: bundle,
            role: role, subrole: subrole, editable: editable,
            identifier: identifier, frame: frame, kind: kind))
    }

    private static func copyFrame(of element: AXUIElement) -> TargetFrame? {
        guard let rawPosition = copyAttribute(element, kAXPositionAttribute),
              let rawSize = copyAttribute(element, kAXSizeAttribute),
              CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        let positionValue = unsafeDowncast(rawPosition, to: AXValue.self)
        let sizeValue = unsafeDowncast(rawSize, to: AXValue.self)
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue, .cgPoint, &point),
              AXValueGetValue(sizeValue, .cgSize, &size) else { return nil }
        return TargetFrame(
            x: Double(point.x), y: Double(point.y),
            width: Double(size.width), height: Double(size.height))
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
        // Do not trust a bare .success: some custom AX elements claim a text role but ignore the
        // write and still return success. Require the attribute to be advertised as settable first.
        var settable = DarwinBoolean(false)
        let settableError = AXUIElementIsAttributeSettable(
            element, kAXSelectedTextAttribute as CFString, &settable)
        guard settableError == .success, settable.boolValue else { return false }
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

    /// Probe/menu action: inspect the current focus and insert with fail-closed policy.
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
        return insert(text, element: target.element, kind: target.kind,
                      description: target.description, mode: mode)
    }

    /// Dictation path: insert into the exact target validated by the single-use target guard.
    public static func insert(_ text: String, into target: CapturedTarget, mode: Mode = .automatic) -> InsertionOutcome {
        guard !text.isEmpty else {
            return InsertionOutcome(method: nil, rejectedReason: "empty text", targetDescription: "none")
        }
        return insert(text, element: target.element, kind: target.kind,
                      description: target.description, mode: mode)
    }

    private static func insert(
        _ text: String,
        element: AXUIElement,
        kind: InsertionTargetKind,
        description: String,
        mode: Mode
    ) -> InsertionOutcome {
        switch kind {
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
                if AccessibilityBridge.setSelectedText(on: element, text: text) {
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
