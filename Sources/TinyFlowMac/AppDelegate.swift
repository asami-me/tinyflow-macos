// SPDX-License-Identifier: GPL-3.0-or-later
// Menu-bar-only AppKit shell for the M0 insertion spike (no Dock icon, no network, no model loaded).

import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?
    private var probeArguments: [String: String] = [:]
    private var isProbe = false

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
        if args.first == "--probe-auto" || args.first == "--probe-clipboard" {
            isProbe = true
            probeArguments["mode"] = args.first == "--probe-auto" ? "auto" : "clipboard"
            if args.count > 1 { probeArguments["text"] = args[1] }
            for i in stride(from: 2, to: args.count, by: 2) where i + 1 < args.count {
                probeArguments[String(args[i].drop(while: { $0 == "-" }))] = args[i + 1]
            }
        }

        statusBar = StatusBarController(log: Self.log)
        let trusted = AccessibilityBridge.isTrusted(prompt: false)
        Self.log("menu-bar proof ready; accessibilityTrusted=\(trusted)")

        if isProbe {
            let delay = Double(probeArguments["delay"] ?? "1.5") ?? 1.5
            Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.runProbe() }
            }
        }
    }

    private func runProbe() {
        let mode: Inserter.Mode = probeArguments["mode"] == "clipboard" ? .clipboardOnly : .automatic
        let text = probeArguments["text"] ?? StatusBarController.proofText
        let outcome = Inserter.insert(text, mode: mode)
        let method = outcome.method?.rawValue ?? "rejected"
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
