// SPDX-License-Identifier: GPL-3.0-or-later
// Menu-bar-only AppKit shell (no Dock icon, no network). M1 adds settings, onboarding and pack manager.

import AppKit
import Foundation
import TinyFlowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusBar: StatusBarController?
    private var windowController: MainWindowController?
    private var bubbleController: BubbleController?
    private var hotKeyManager: HotKeyManager?
    private var probeArguments: [String: String] = [:]
    private var isProbe = false
    private var forcedSection: SettingsSection?

    private static func log(_ message: String) {
        let line = "[TinyFlowMac] \(message)\n"
        if let data = line.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
        if let path = ProcessInfo.processInfo.environment["TINYFLOW_LOG_FILE"] {
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                FileManager.default.createFile(atPath: path, contents: Data(line.utf8))
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let args = Array(CommandLine.arguments.dropFirst())
        if let idx = args.firstIndex(of: "--appearance"), idx + 1 < args.count {
            switch args[idx + 1].lowercased() {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
        }
        if let index = args.firstIndex(of: "--section"), index + 1 < args.count {
            switch args[index + 1].lowercased() {
            case "general": forcedSection = .general
            case "languages", "packs": forcedSection = .languages
            case "voice": forcedSection = .voice
            case "permissions": forcedSection = .permissions
            default: break
            }
        }
        if args.first == "--probe-auto" || args.first == "--probe-clipboard" {
            isProbe = true
            probeArguments["mode"] = args.first == "--probe-auto" ? "auto" : "clipboard"
            if args.count > 1 { probeArguments["text"] = args[1] }
            for i in stride(from: 2, to: args.count, by: 2) where i + 1 < args.count {
                probeArguments[String(args[i].drop(while: { $0 == "-" }))] = args[i + 1]
            }
        }

        model.dictationController.log = Self.log
        if let front = NSWorkspace.shared.frontmostApplication {
            prepareElectronAccessibility(front)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(screenLockedOrSlept(_:)),
            name: NSWorkspace.screensDidSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(screenLockedOrSlept(_:)),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        statusBar = StatusBarController(model: model, openWindow: { [weak self] section in
            self?.showWindow(section)
        }, log: Self.log)
        if !isProbe {
            bubbleController = BubbleController(model: model, log: Self.log)
            statusBar?.onToggleDictation = { [weak self] in self?.bubbleController?.toggleHandsFree() }
            statusBar?.onCancelDictation = { [weak self] in self?.bubbleController?.cancelDictation() }
            hotKeyManager = HotKeyManager(handler: { [weak self] in
                Task { @MainActor in self?.bubbleController?.toggleHandsFree() }
            }, log: Self.log)
        }
        let trusted = AccessibilityBridge.isTrusted(prompt: false)
        Self.log("menu-bar shell ready; accessibilityTrusted=\(trusted)")

        if isProbe {
            let delay = Double(probeArguments["delay"] ?? "1.5") ?? 1.5
            Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.runProbe() }
            }
        } else if let forcedSection {
            showWindow(forcedSection)
        } else if !model.preferences.hasOpenedBefore {
            model.preferences.hasOpenedBefore = true
            showWindow(.general)
        }
    }

    @objc private func applicationActivated(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            prepareElectronAccessibility(app)
        }
    }

    @objc private func screenLockedOrSlept(_ notification: Notification) {
        bubbleController?.cancelDictation()
        if model.activeLastDictation() != nil {
            model.clearLastDictation()
        }
    }

    private func prepareElectronAccessibility(_ app: NSRunningApplication) {
        guard AccessibilityBridge.isElectron(app) else { return }
        let pid = app.processIdentifier
        AccessibilityBridge.enableManualAccessibility(pid: pid)
        for delayMilliseconds in [350, 800, 1600] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delayMilliseconds) * 1_000_000)
                AccessibilityBridge.enableManualAccessibility(pid: pid)
            }
        }
    }

    func showWindow(_ section: SettingsSection) {
        if windowController == nil {
            windowController = MainWindowController(model: model)
        }
        windowController?.show(section: section)
    }

    private func runProbe() {
        let mode: Inserter.Mode = probeArguments["mode"] == "clipboard" ? .clipboardOnly : .automatic
        let text = probeArguments["text"] ?? StatusBarController.proofText
        let outcome = Inserter.insert(text, mode: mode, restoreSynchronously: true)
        let method = outcome.method?.rawValue ?? "rejected"
        if outcome.method == nil { model.setLastDictation(text) }
        let line = "PROBE_RESULT method=\(method) reason=\(outcome.rejectedReason ?? "-") target=\(outcome.targetDescription)"
        Self.log(line)
        print(line)
        fflush(stdout)
        if let path = probeArguments["result"] {
            try? (line + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
