// SPDX-License-Identifier: GPL-3.0-or-later
// Permission status/request helpers for Microphone and Accessibility onboarding.

import AppKit
import AVFoundation
import Foundation

@MainActor
enum MicrophonePermission {
    static var status: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static var statusText: String {
        switch status {
        case .authorized: return "Authorized"
        case .notDetermined: return "Not requested yet"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        @unknown default: return "Unknown"
        }
    }

    static var isAuthorized: Bool {
        status == .authorized
    }

    static func request(completion: @escaping @MainActor (Bool) -> Void) {
        switch status {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in completion(granted) }
            }
        default:
            completion(false)
        }
    }

    static func openSettings() {
        openSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }
}

@MainActor
enum AccessibilityPermission {
    static var isGranted: Bool {
        AXIsProcessTrusted()
    }

    static var statusText: String {
        isGranted ? "Granted" : "Not granted"
    }

    @discardableResult
    static func requestPrompt() -> Bool {
        AccessibilityBridge.isTrusted(prompt: true)
    }

    static func openSettings() {
        openSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}

@MainActor
private func openSettingsURL(_ string: String) {
    guard let url = URL(string: string) else { return }
    NSWorkspace.shared.open(url)
}
