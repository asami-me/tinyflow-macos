// SPDX-License-Identifier: GPL-3.0-or-later
// Menu-bar status item and shell menu actions.

import AppKit
import Foundation
import TinyFlowCore

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    static let proofText = "TinyFlow insertion proof from the menu bar."

    private let model: AppModel
    private let openWindow: (SettingsSection) -> Void
    private let log: (String) -> Void
    private let statusItem: NSStatusItem
    private let enabledItem: NSMenuItem
    private let copyLastItem: NSMenuItem
    private let clearLastItem: NSMenuItem
    private let permissionSummaryItem: NSMenuItem
    private let resultItem: NSMenuItem
    var onToggleDictation: (() -> Void)?
    var onCancelDictation: (() -> Void)?

    init(model: AppModel, openWindow: @escaping (SettingsSection) -> Void,
         log: @escaping (String) -> Void) {
        self.model = model
        self.openWindow = openWindow
        self.log = log
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        enabledItem = NSMenuItem(title: "TinyFlow Enabled", action: nil, keyEquivalent: "")
        copyLastItem = NSMenuItem(title: "Copy Last Dictation", action: nil, keyEquivalent: "")
        clearLastItem = NSMenuItem(title: "Dismiss Last Dictation", action: nil, keyEquivalent: "")
        permissionSummaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        resultItem = NSMenuItem(title: "Last action: idle", action: nil, keyEquivalent: "")
        super.init()

        if let button = statusItem.button {
            button.toolTip = "TinyFlow"
        }

        let menu = NSMenu()
        menu.delegate = self

        let openItem = NSMenuItem(title: "Open TinyFlow…", action: #selector(openTinyFlow), keyEquivalent: ",")
        openItem.target = self
        menu.addItem(openItem)

        enabledItem.target = self
        enabledItem.action = #selector(toggleEnabled)
        menu.addItem(enabledItem)

        let dictationItem = NSMenuItem(
            title: "Toggle Dictation (⌃⌥Space)", action: #selector(toggleDictation), keyEquivalent: "")
        dictationItem.target = self
        menu.addItem(dictationItem)
        let cancelItem = NSMenuItem(
            title: "Cancel Dictation", action: #selector(cancelDictation), keyEquivalent: "")
        cancelItem.target = self
        menu.addItem(cancelItem)

        menu.addItem(.separator())

        copyLastItem.target = self
        copyLastItem.action = #selector(copyLastDictation)
        menu.addItem(copyLastItem)
        clearLastItem.target = self
        clearLastItem.action = #selector(clearLastDictation)
        menu.addItem(clearLastItem)

        menu.addItem(.separator())

        permissionSummaryItem.isEnabled = false
        menu.addItem(permissionSummaryItem)
        let permissionsItem = NSMenuItem(
            title: "Permissions & Onboarding…", action: #selector(openPermissions), keyEquivalent: "")
        permissionsItem.target = self
        menu.addItem(permissionsItem)

        let testItem = NSMenuItem(title: "Insertion Test", action: nil, keyEquivalent: "")
        let testMenu = NSMenu()
        let autoTest = NSMenuItem(
            title: "Insert Test Phrase (AX → clipboard fallback)",
            action: #selector(testAutoInsert), keyEquivalent: "")
        autoTest.target = self
        testMenu.addItem(autoTest)
        let clipboardTest = NSMenuItem(
            title: "Insert Test Phrase (clipboard + ⌘V only)",
            action: #selector(testClipboardInsert), keyEquivalent: "")
        clipboardTest.target = self
        testMenu.addItem(clipboardTest)
        testItem.submenu = testMenu
        menu.addItem(testItem)

        resultItem.isEnabled = false
        menu.addItem(resultItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit TinyFlow", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        _ = model.observe { [weak self] in self?.refresh() }
        refresh()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    func refresh() {
        let enabled = model.preferences.enabled
        enabledItem.state = enabled ? .on : .off
        if let button = statusItem.button {
            let symbol = enabled ? "waveform" : "waveform.slash"
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "TinyFlow") {
                button.image = image
                button.imagePosition = .imageOnly
            } else {
                button.title = enabled ? "TF" : "TF̸"
            }
            button.toolTip = enabled ? "TinyFlow — enabled" : "TinyFlow — disabled"
        }
        let hasLast = model.activeLastDictation() != nil
        copyLastItem.isEnabled = hasLast
        clearLastItem.isEnabled = hasLast
        permissionSummaryItem.title =
            "Mic: \(MicrophonePermission.statusText) · Accessibility: \(AccessibilityPermission.statusText)"
    }

    @objc private func openTinyFlow() {
        openWindow(.general)
    }

    @objc private func openPermissions() {
        openWindow(.permissions)
    }

    @objc private func toggleEnabled() {
        model.preferences.enabled.toggle()
        model.notify()
        log("TinyFlow enabled=\(model.preferences.enabled)")
    }

    @objc private func toggleDictation() {
        onToggleDictation?()
    }

    @objc private func cancelDictation() {
        onCancelDictation?()
    }

    @objc private func copyLastDictation() {
        model.copyLastDictation()
        log("copied last dictation")
    }

    @objc private func clearLastDictation() {
        model.clearLastDictation()
        log("dismissed last dictation")
    }

    @objc private func testAutoInsert() {
        run(mode: .automatic, text: Self.proofText)
    }

    @objc private func testClipboardInsert() {
        run(mode: .clipboardOnly, text: Self.proofText)
    }

    private func run(mode: Inserter.Mode, text: String) {
        let outcome = Inserter.insert(text, mode: mode)
        let summary: String
        if let method = outcome.method {
            let note = outcome.rejectedReason.map { " (\($0))" } ?? ""
            summary = "\(method.rawValue) OK\(note)"
        } else {
            summary = "rejected: \(outcome.rejectedReason ?? "unknown")"
            model.setLastDictation(text)
        }
        resultItem.title = "Last action: \(summary)"
        log("insert \(mode): \(summary) · \(outcome.targetDescription)")
        refresh()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
