// SPDX-License-Identifier: GPL-3.0-or-later
// Shared main-actor state for the menu-bar shell, window and status item.

import AppKit
import Foundation
import TinyFlowCore

@MainActor
final class AppModel {
    let preferences: Preferences
    let engineGuard: EngineGuard

    private var lastDictation = LastDictation()
    private var expiryTimer: Timer?
    private var observers: [UUID: () -> Void] = [:]

    lazy var dictationController = DictationController(preferences: preferences, engineGuard: engineGuard)

    init(preferences: Preferences = Preferences(), engineGuard: EngineGuard = EngineGuard()) {
        self.preferences = preferences
        self.engineGuard = engineGuard
        // A leftover loading marker at launch means a previous load died mid-way: pause until Reset Speech Engine.
        if engineGuard.isLoading {
            try? engineGuard.markBlocked()
            engineGuard.clearLoading()
        }
    }

    var store: PackStore { preferences.store }

    func observe(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    func notify() {
        for handler in observers.values { handler() }
    }

    // MARK: Last dictation (memory only, 2 minutes)

    func activeLastDictation() -> String? {
        let text = lastDictation.activeText()
        scheduleExpiryTimer()
        return text
    }

    func setLastDictation(_ text: String) {
        lastDictation.set(text)
        scheduleExpiryTimer()
        notify()
    }

    func clearLastDictation() {
        lastDictation.clear()
        expiryTimer?.invalidate()
        expiryTimer = nil
        notify()
    }

    func copyLastDictation() {
        guard let text = lastDictation.activeText() else {
            clearLastDictation()
            return
        }
        let pasteboard = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // ConcealedType tells clipboard history managers not to persist sensitive dictation text.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    private func scheduleExpiryTimer() {
        guard lastDictation.text != nil else {
            expiryTimer?.invalidate()
            expiryTimer = nil
            return
        }
        guard expiryTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickExpiry() }
        }
        RunLoop.main.add(timer, forMode: .common)
        expiryTimer = timer
    }

    private func tickExpiry() {
        _ = lastDictation.activeText()
        if lastDictation.text == nil {
            expiryTimer?.invalidate()
            expiryTimer = nil
            notify()
        }
    }

    // MARK: Runtime model staging

    /// Directory containing the three bundled runtime models (or a dev fallback).
    func bundledRuntimeModelsDirectory() -> URL? {
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent("models", isDirectory: true))
        }
        if let env = ProcessInfo.processInfo.environment["TINYFLOW_RUNTIME_SRC"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("build/runtime-models", isDirectory: true))
        for dir in candidates {
            let checker = PackStore(root: dir)
            let allPresent = Models.runtimeModels.allSatisfy {
                (try? checker.verifyRuntime($0, in: dir)) == true
            }
            if allPresent { return dir }
        }
        return nil
    }

    func resetSpeechEngine() throws {
        dictationController.unloadModels()
        try engineGuard.reset()
        notify()
    }
}
