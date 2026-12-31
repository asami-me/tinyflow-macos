// SPDX-License-Identifier: GPL-3.0-or-later
// Bare M0 menu-bar shell: status item with insertion-proof actions.

import AppKit
import TinyFlowCore

@MainActor
final class StatusBarController: NSObject {
    static let proofText = "TinyFlow insertion proof from the menu bar."

    private let statusItem: NSStatusItem
    private let resultItem: NSMenuItem
    private let trustItem: NSMenuItem
    private let log: (String) -> Void

    init(log: @escaping (String) -> Void) {
        self.log = log
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        resultItem = NSMenuItem(title: "Last: idle", action: nil, keyEquivalent: "")
        trustItem = NSMenuItem(title: "Accessibility permission…", action: nil, keyEquivalent: "")
        super.init()

        if let button = statusItem.button {
            if let image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "TinyFlow") {
                button.image = image
                button.imagePosition = .imageOnly
            } else {
                button.title = "TF"
            }
            button.toolTip = "TinyFlow M0 insertion proof"
        }

        let menu = NSMenu()
        let auto = NSMenuItem(
            title: "Insert test phrase (AX → clipboard fallback)",
            action: #selector(insertAutomatic), keyEquivalent: "")
        auto.target = self
        menu.addItem(auto)

        let clipboard = NSMenuItem(
            title: "Insert via clipboard + ⌘V only", action: #selector(insertClipboard), keyEquivalent: "")
        clipboard.target = self
        menu.addItem(clipboard)

        menu.addItem(.separator())
        resultItem.isEnabled = false
        menu.addItem(resultItem)
        trustItem.target = self
        trustItem.action = #selector(requestAccessibility)
        menu.addItem(trustItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit TinyFlow", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        refreshTrust()
    }

    func refreshTrust() {
        let trusted = AccessibilityBridge.isTrusted(prompt: false)
        trustItem.title = trusted
            ? "Accessibility: granted"
            : "Accessibility: not granted — click to request"
    }

    @objc private func requestAccessibility() {
        _ = AccessibilityBridge.isTrusted(prompt: true)
        refreshTrust()
    }

    @objc private func insertAutomatic() {
        run(mode: .automatic, text: Self.proofText)
    }

    @objc private func insertClipboard() {
        run(mode: .clipboardOnly, text: Self.proofText)
    }

    private func run(mode: Inserter.Mode, text: String) {
        refreshTrust()
        let outcome = Inserter.insert(text, mode: mode)
        let summary: String
        if let method = outcome.method {
            let note = outcome.rejectedReason.map { " (\($0))" } ?? ""
            summary = "\(method.rawValue) OK\(note)"
        } else {
            summary = "rejected: \(outcome.rejectedReason ?? "unknown")"
        }
        resultItem.title = "Last: \(summary) · \(outcome.targetDescription)"
        log("insert \(mode): \(summary) · \(outcome.targetDescription)")
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
