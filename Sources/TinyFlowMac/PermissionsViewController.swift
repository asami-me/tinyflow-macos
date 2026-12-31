// SPDX-License-Identifier: GPL-3.0-or-later
// Permissions onboarding: Microphone and Accessibility (Input Monitoring deferred).

import AppKit
import AVFoundation
import TinyFlowCore

@MainActor
final class PermissionsViewController: SectionViewController {
    private let microphoneStatusLabel = UI.label("")
    private let microphoneButton = UI.button("Request Access", target: nil, action: #selector(microphoneAction))
    private let accessibilityStatusLabel = UI.label("")
    private let accessibilityButton = UI.button("Request Accessibility", target: nil, action: #selector(accessibilityAction))

    override func buildUI() {
        let (root, stack) = UI.rootStackView()
        view = root

        UI.addFullWidth(UI.sectionTitle("Permissions"), to: stack)
        UI.addFullWidth(UI.note("TinyFlow needs these permissions only for local dictation. Nothing is uploaded."), to: stack)
        UI.addFullWidth(UI.divider(), to: stack)

        UI.addFullWidth(UI.label("Microphone", size: 13, weight: .semibold), to: stack)
        UI.addFullWidth(microphoneStatusLabel, to: stack)
        UI.addFullWidth(UI.note("Used only while recording; audio stays in memory and is discarded after decoding or cancel."), to: stack)
        let micRow = UI.horizontalStack()
        microphoneButton.target = self
        microphoneButton.action = #selector(microphoneAction)
        micRow.addArrangedSubview(microphoneButton)
        micRow.addArrangedSubview(UI.button("Open System Settings", target: self, action: #selector(openMicrophoneSettings)))
        stack.addArrangedSubview(micRow)

        UI.addFullWidth(UI.divider(), to: stack)

        UI.addFullWidth(UI.label("Accessibility", size: 13, weight: .semibold), to: stack)
        UI.addFullWidth(accessibilityStatusLabel, to: stack)
        UI.addFullWidth(UI.note("Needed to insert dictated text into the focused field and to send the clipboard ⌘V fallback. TinyFlow checks only the field role/editability and never reads surrounding editor contents; secure fields are rejected."), to: stack)
        let axRow = UI.horizontalStack()
        accessibilityButton.target = self
        accessibilityButton.action = #selector(accessibilityAction)
        axRow.addArrangedSubview(accessibilityButton)
        axRow.addArrangedSubview(UI.button("Open System Settings", target: self, action: #selector(openAccessibilitySettings)))
        stack.addArrangedSubview(axRow)

        UI.addFullWidth(UI.divider(), to: stack)
        UI.addFullWidth(UI.note("Input Monitoring is not requested. Keyboard hold-to-talk via an event tap is optional and not enabled; the menu-bar shell works without it."), to: stack)
    }

    override func reload() {
        let micStatus = MicrophonePermission.status
        microphoneStatusLabel.stringValue = "Status: \(MicrophonePermission.statusText)"
        switch micStatus {
        case .authorized:
            microphoneStatusLabel.textColor = .systemGreen
            microphoneButton.title = "Authorized"
            microphoneButton.isEnabled = false
        case .notDetermined:
            microphoneStatusLabel.textColor = .systemOrange
            microphoneButton.title = "Request Access"
            microphoneButton.isEnabled = true
        case .denied, .restricted:
            microphoneStatusLabel.textColor = .systemRed
            microphoneButton.title = "Open System Settings"
            microphoneButton.isEnabled = true
        @unknown default:
            microphoneStatusLabel.textColor = .secondaryLabelColor
            microphoneButton.title = "Request Access"
            microphoneButton.isEnabled = true
        }

        let axGranted = AccessibilityPermission.isGranted
        accessibilityStatusLabel.stringValue = "Status: \(AccessibilityPermission.statusText)"
        accessibilityStatusLabel.textColor = axGranted ? .systemGreen : .systemOrange
        accessibilityButton.title = axGranted ? "Granted" : "Request Accessibility"
        accessibilityButton.isEnabled = !axGranted
    }

    @objc private func microphoneAction() {
        switch MicrophonePermission.status {
        case .notDetermined:
            MicrophonePermission.request { [weak self] _ in
                self?.reload()
            }
        case .denied, .restricted:
            MicrophonePermission.openSettings()
        case .authorized:
            break
        @unknown default:
            MicrophonePermission.request { [weak self] _ in self?.reload() }
        }
    }

    @objc private func openMicrophoneSettings() {
        MicrophonePermission.openSettings()
    }

    @objc private func accessibilityAction() {
        AccessibilityPermission.requestPrompt()
        reload()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityPermission.openSettings()
    }
}
