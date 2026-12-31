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
    public let isWebContent: Bool
    public let kind: InsertionTargetKind

    public var description: String {
        var parts = ["role=\(role ?? "nil")", "subrole=\(subrole ?? "nil")",
                     "editable=\(editable.map(String.init) ?? "nil")", "kind=\(kind)"]
        if let identifier, !identifier.isEmpty { parts.append("id=\(identifier)") }
        if let frame { parts.append("frame=\(Int(frame.x)),\(Int(frame.y)),\(Int(frame.width))x\(Int(frame.height))") }
        if isWebContent { parts.append("web=true") }
        return parts.joined(separator: " ")
    }

    public func matches(_ other: CapturedTarget) -> Bool {
        guard kind == .editable, other.kind == .editable,
              pid == other.pid,
              role == other.role,
              subrole == other.subrole,
              editable == other.editable,
              identifier == other.identifier,
              frame == other.frame,
              isWebContent == other.isWebContent else { return false }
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

    private static func copyFocusedElement(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &value)
        guard error == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    public static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        if let focused = copyFocusedElement(of: system) { return focused }
        // Chromium/Electron apps may expose the focused element only through the application element.
        var appRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            system, kAXFocusedApplicationAttribute as CFString, &appRef) == .success,
            let appRef, CFGetTypeID(appRef) == AXUIElementGetTypeID(),
            let focused = copyFocusedElement(of: unsafeDowncast(appRef, to: AXUIElement.self)) {
            return focused
        }
        if let front = NSWorkspace.shared.frontmostApplication {
            let app = AXUIElementCreateApplication(front.processIdentifier)
            if let focused = copyFocusedElement(of: app) { return focused }
        }
        return nil
    }

    /// Whether the element lives inside a web content area (Safari or Electron/Chromium).
    /// Web AX trees often accept kAXSelectedTextAttribute with .success while ignoring the write,
    /// so callers use clipboard paste for these targets. Walks parent roles only; reads no content.
    public static func isWebContent(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        var depth = 0
        while let node = current, depth < 24 {
            if let role = copyAttribute(node, kAXRoleAttribute) as? String, role == "AXWebArea" {
                return true
            }
            guard let parentRef = copyAttribute(node, kAXParentAttribute) else { break }
            guard CFGetTypeID(parentRef) == AXUIElementGetTypeID() else { break }
            current = unsafeDowncast(parentRef, to: AXUIElement.self)
            depth += 1
        }
        return false
    }

    public static func isElectron(_ application: NSRunningApplication) -> Bool {
        guard let url = application.bundleURL else { return false }
        let frameworks = url.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        let electron = frameworks.appendingPathComponent("Electron Framework.framework").path
        let cef = frameworks.appendingPathComponent("Chromium Embedded Framework.framework").path
        return FileManager.default.fileExists(atPath: electron)
            || FileManager.default.fileExists(atPath: cef)
    }

    /// Electron/Chromium apps only expose their web AX tree after AXManualAccessibility is set.
    /// Called when an Electron app activates (with short retries), before the user clicks into its
    /// editor, so the next focus event publishes a focused AX element. No editor content is read.
    public static func enableManualAccessibility(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    /// Ask Chromium/Electron apps to expose their accessibility tree (AXManualAccessibility).
    private static func requestManualAccessibility() {
        let system = AXUIElementCreateSystemWide()
        var appRef: CFTypeRef?
        var app: AXUIElement?
        let err = AXUIElementCopyAttributeValue(
            system, kAXFocusedApplicationAttribute as CFString, &appRef)
        if err == .success, let appRef, CFGetTypeID(appRef) == AXUIElementGetTypeID() {
            app = unsafeDowncast(appRef, to: AXUIElement.self)
        } else if let front = NSWorkspace.shared.frontmostApplication {
            app = AXUIElementCreateApplication(front.processIdentifier)
        }
        guard let app else { return }
        _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    /// Non-blocking variant of `captureTarget(retries:)` for main-actor UI callers.
    public static func captureTargetAsync(retries: Int = 3) async -> Result<CapturedTarget, TargetCaptureError> {
        var remaining = max(0, retries)
        while true {
            let result = captureTargetOnce()
            if case .failure(.noFocusedElement) = result, remaining > 0 {
                remaining -= 1
                requestManualAccessibility()
                try? await Task.sleep(nanoseconds: 120_000_000)
                if Task.isCancelled { return result }
                continue
            }
            return result
        }
    }

    /// Capture the current focused editable target; fail closed on secure/non-text fields and missing AX trust.
    /// `retries` re-checks briefly when no focused element is reported (browser/Electron lazy AX setup).
    public static func captureTarget(retries: Int = 0) -> Result<CapturedTarget, TargetCaptureError> {
        var remaining = max(0, retries)
        while true {
            let result = captureTargetOnce()
            if case .failure(.noFocusedElement) = result, remaining > 0 {
                remaining -= 1
                requestManualAccessibility()
                usleep(120_000)
                continue
            }
            return result
        }
    }

    private static func captureTargetOnce() -> Result<CapturedTarget, TargetCaptureError> {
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
        let web = isWebContent(element)
        return .success(CapturedTarget(
            element: element, pid: pid, bundleIdentifier: bundle,
            role: role, subrole: subrole, editable: editable,
            identifier: identifier, frame: frame, isWebContent: web, kind: kind))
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
    public static func insert(
        _ text: String,
        mode: Mode = .automatic,
        restoreSynchronously: Bool = false
    ) -> InsertionOutcome {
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
        let web = AccessibilityBridge.isWebContent(target.element)
        return insert(text, element: target.element, kind: target.kind,
                      description: target.description, mode: mode, preferClipboard: web,
                      restoreSynchronously: restoreSynchronously)
    }

    /// Dictation path: insert into the exact target validated by the single-use target guard.
    public static func insert(
        _ text: String,
        into target: CapturedTarget,
        mode: Mode = .automatic,
        restoreSynchronously: Bool = false
    ) -> InsertionOutcome {
        guard !text.isEmpty else {
            return InsertionOutcome(method: nil, rejectedReason: "empty text", targetDescription: "none")
        }
        return insert(text, element: target.element, kind: target.kind,
                      description: target.description, mode: mode,
                      preferClipboard: target.isWebContent,
                      restoreSynchronously: restoreSynchronously)
    }

    private static func insert(
        _ text: String,
        element: AXUIElement,
        kind: InsertionTargetKind,
        description: String,
        mode: Mode,
        preferClipboard: Bool,
        restoreSynchronously: Bool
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
                if !preferClipboard, AccessibilityBridge.setSelectedText(on: element, text: text) {
                    return InsertionOutcome(
                        method: .accessibility, rejectedReason: nil, targetDescription: description)
                }
                // AX is unreliable inside web content, or failed on a verified editable field:
                // fall back to clipboard + ⌘V (pasteboard is snapshotted and restored).
                if ClipboardInserter.insert(text: text, restoreSynchronously: restoreSynchronously) {
                    return InsertionOutcome(
                        method: .clipboard,
                        rejectedReason: preferClipboard
                            ? "web content: pasted via clipboard"
                            : "AX insertion failed; pasted clipboard fallback",
                        targetDescription: description)
                }
                return InsertionOutcome(
                    method: nil, rejectedReason: "AX insertion and clipboard fallback both failed",
                    targetDescription: description)
            } else {
                if ClipboardInserter.insert(text: text, restoreSynchronously: restoreSynchronously) {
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
