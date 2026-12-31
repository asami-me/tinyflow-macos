// SPDX-License-Identifier: GPL-3.0-or-later
// Permissions tab matching TinyFlow mobile's Lime-check circular step rows.

import AppKit
import AVFoundation
import TinyFlowCore

@MainActor
final class PermissionsViewController: SectionViewController {
    private let micBadge = TFStepBadge()
    private let micStatus = UI.note("")
    private let micButton = TFPillButton("Allow", style: .primary, height: 30, horizontalPadding: 14)

    private let axBadge = TFStepBadge()
    private let axStatus = UI.note("")
    private let axButton = TFPillButton("Allow", style: .primary, height: 30, horizontalPadding: 14)
    private var pollTimer: Timer?
    private var lastMicGranted = false
    private var lastAxGranted = false

    override func buildUI() {
        let (scroll, stack) = UI.scrollableStackView(spacing: 14)
        view = scroll

        UI.addFullWidth(UI.heading("Permissions"), to: stack)
        UI.addFullWidth(
            UI.note("TinyFlow requests only the permissions required for offline dictation. Nothing leaves this Mac."),
            to: stack)

        // Grouped permissions card matching Android.
        let (card, inner) = UI.card(cornerRadius: 18, padding: 16, spacing: 14)

        micBadge.stepText = "1"
        micButton.target = self
        micButton.action = #selector(microphoneAction)
        let micSettings = TFPillButton("System Settings", style: .outline, height: 30, horizontalPadding: 13,
                                       target: self, action: #selector(openMicrophoneSettings))
        UI.addFullWidth(buildPermissionBlock(
            badge: micBadge,
            title: "Microphone",
            statusLabel: micStatus,
            detail: "Used only while dictating. Audio stays in memory and is discarded immediately after decoding or cancel.",
            primaryButton: micButton,
            settingsButton: micSettings
        ), to: inner)

        UI.addFullWidth(UI.hairline(), to: inner)

        axBadge.stepText = "2"
        axButton.target = self
        axButton.action = #selector(accessibilityAction)
        let axSettings = TFPillButton("System Settings", style: .outline, height: 30, horizontalPadding: 13,
                                      target: self, action: #selector(openAccessibilitySettings))
        UI.addFullWidth(buildPermissionBlock(
            badge: axBadge,
            title: "Accessibility",
            statusLabel: axStatus,
            detail: "Inserts dictated text into the focused field (and sends ⌘V fallback for web/Electron editors). TinyFlow checks only role/editability, never reads surrounding text, and skips secure password fields. If an older TinyFlow entry is already listed, remove it (−) and add TinyFlow from Applications (+).",
            primaryButton: axButton,
            settingsButton: axSettings
        ), to: inner)

        UI.addFullWidth(card, to: stack)

        let (privacyCard, privacyInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 6)
        UI.addFullWidth(UI.sectionTitle("No Input Monitoring"), to: privacyInner)
        UI.addFullWidth(
            UI.note("TinyFlow does not request Input Monitoring. Hold-to-talk on the floating bubble and the ⌃⌥Space hands-free shortcut work without global keystroke logging."),
            to: privacyInner)
        UI.addFullWidth(privacyCard, to: stack)
    }

    private func buildPermissionBlock(
        badge: TFStepBadge,
        title: String,
        statusLabel: NSTextField,
        detail: String,
        primaryButton: TFPillButton,
        settingsButton: TFPillButton
    ) -> NSView {
        let block = UI.verticalStack(spacing: 10)
        let header = UI.horizontalStack(spacing: 12)
        header.addArrangedSubview(badge)
        let titleCol = UI.verticalStack(spacing: 2)
        UI.addFullWidth(UI.label(title, size: 14, weight: .semibold), to: titleCol)
        UI.addFullWidth(statusLabel, to: titleCol)
        header.addArrangedSubview(titleCol)
        titleCol.setContentHuggingPriority(.defaultLow, for: .horizontal)
        UI.addFullWidth(header, to: block)
        UI.addFullWidth(UI.note(detail), to: block)
        let actions = UI.horizontalStack(spacing: 8)
        actions.addArrangedSubview(primaryButton)
        actions.addArrangedSubview(settingsButton)
        block.addArrangedSubview(actions)
        return block
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        reload()
        updatePolling()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        stopPolling()
    }

    private func updatePolling() {
        if MicrophonePermission.isAuthorized && AccessibilityPermission.isGranted {
            stopPolling()
            return
        }
        guard pollTimer == nil, view.window != nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollPermissions() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollPermissions() {
        let mic = MicrophonePermission.isAuthorized
        let ax = AccessibilityPermission.isGranted
        if mic != lastMicGranted || ax != lastAxGranted {
            reload()
            model.notify()
        }
        if mic && ax { stopPolling() }
    }

    override func reload() {
        let micStatusValue = MicrophonePermission.status
        let micGranted = micStatusValue == .authorized
        lastMicGranted = micGranted
        micBadge.granted = micGranted
        micStatus.stringValue = "Status: \(MicrophonePermission.statusText)"
        switch micStatusValue {
        case .authorized:
            micButton.title = "Authorized"
            micButton.style = .outline
            micButton.isEnabled = false
        case .notDetermined:
            micButton.title = "Allow Microphone"
            micButton.style = .primary
            micButton.isEnabled = true
        case .denied, .restricted:
            micButton.title = "Open Settings"
            micButton.style = .primary
            micButton.isEnabled = true
        @unknown default:
            micButton.title = "Allow Microphone"
            micButton.style = .primary
            micButton.isEnabled = true
        }

        let axGranted = AccessibilityPermission.isGranted
        lastAxGranted = axGranted
        axBadge.granted = axGranted
        axStatus.stringValue = "Status: \(AccessibilityPermission.statusText)"
        axButton.title = axGranted ? "Granted" : "Allow Accessibility"
        axButton.style = axGranted ? .outline : .primary
        axButton.isEnabled = !axGranted
        updatePolling()
    }

    @objc private func microphoneAction() {
        switch MicrophonePermission.status {
        case .notDetermined:
            MicrophonePermission.request { [weak self] _ in
                self?.reload()
                self?.model.notify()
            }
        case .denied, .restricted:
            MicrophonePermission.openSettings()
        case .authorized:
            break
        @unknown default:
            MicrophonePermission.request { [weak self] _ in
                self?.reload()
                self?.model.notify()
            }
        }
    }

    @objc private func openMicrophoneSettings() {
        MicrophonePermission.openSettings()
    }

    @objc private func accessibilityAction() {
        // Trigger TCC registration if possible, and always open the Accessibility pane because
        // macOS silently suppresses repeat prompts once recently denied or upgraded ad-hoc.
        AccessibilityPermission.requestPrompt()
        AccessibilityPermission.openSettings()
        reload()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityPermission.openSettings()
    }
}
