// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class PreferencesTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TinyFlowPrefsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makePreferences(root: URL) -> (Preferences, UserDefaults, String) {
        let suite = "TinyFlowPrefsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let prefs = Preferences(defaults: defaults, store: PackStore(root: root))
        return (prefs, defaults, suite)
    }

    private func fakePack(root: URL, language: Language) throws {
        let pack = PackStore(root: root).pack(for: language)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("asr".utf8).write(to: pack.asrURL)
        try Data("vad".utf8).write(to: pack.vadURL)
        try Data("para".utf8).write(to: pack.paraURL)
    }

    func testDefaults() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (prefs, _, suite) = makePreferences(root: root)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        XCTAssertTrue(prefs.enabled)
        XCTAssertFalse(prefs.hasOpenedBefore)
        XCTAssertTrue(prefs.commandsEnabled)
        XCTAssertFalse(prefs.autoFinish)
        XCTAssertTrue(prefs.removeFillers)
        XCTAssertFalse(prefs.terminalMode)
        XCTAssertEqual(prefs.contextWords, "")
        XCTAssertEqual(prefs.replacementRules, "")
        XCTAssertEqual(prefs.selectedLanguage, .en)
        XCTAssertFalse(prefs.isAuto)
        XCTAssertFalse(prefs.isReady())
        XCTAssertFalse(prefs.canAuto())
    }

    func testSelectLanguageAndAutoRequiresTwoDistinctPacks() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (prefs, _, suite) = makePreferences(root: root)
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        try fakePack(root: root, language: .en)
        try fakePack(root: root, language: .ar)
        XCTAssertTrue(prefs.isReady())
        prefs.select(.en)
        XCTAssertEqual(prefs.selectedLanguage, .en)
        prefs.select(.ar)
        // Selecting ar records both en and ar as ready auto candidates.
        XCTAssertEqual(Set(prefs.autoSet().map(\.code)), ["en", "ar"])
        XCTAssertTrue(prefs.canAuto())

        prefs.setAuto(true)
        XCTAssertTrue(prefs.isAuto)
        XCTAssertEqual(Set(prefs.autoLanguages().map(\.code)), ["en", "ar"])

        prefs.setAutoLanguage(.en, on: false)
        XCTAssertFalse(prefs.isAuto, "auto turns off when fewer than two distinct languages remain")
        XCTAssertEqual(prefs.autoSet().map(\.code), ["ar"])
        XCTAssertEqual(prefs.autoLanguages().map(\.code), ["ar"])
    }

    func testAutoSetOffWhenOnlyOnePack() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (prefs, _, suite) = makePreferences(root: root)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try fakePack(root: root, language: .en)
        prefs.select(.en)
        XCTAssertFalse(prefs.canAuto())
        prefs.setAuto(true)
        XCTAssertFalse(prefs.isAuto, "auto-detect cannot enable without two distinct ready languages")
        XCTAssertEqual(prefs.autoLanguages().map(\.code), ["en"])
    }

    func testReconcileAfterPackDeletion() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (prefs, _, suite) = makePreferences(root: root)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try fakePack(root: root, language: .en)
        try fakePack(root: root, language: .ar)
        prefs.select(.en)
        prefs.select(.ar)
        prefs.setAuto(true)
        XCTAssertTrue(prefs.isAuto)

        let store = PackStore(root: root)
        try store.deletePack(name: "ar.tzf")
        prefs.reconcilePacks()
        XCTAssertFalse(prefs.isAuto)
        XCTAssertEqual(prefs.selectedLanguage, .en, "selected language falls back to a remaining ready pack")
        XCTAssertFalse(prefs.autoSet().contains { $0.code == "ar" })
        XCTAssertTrue(prefs.isReady())
        XCTAssertEqual(store.installedPacks().map(\.name), ["en-ru-uk.tzf"])
    }

    func testInstalledPacksListsSizesAndLanguages() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try fakePack(root: root, language: .en)
        let store = PackStore(root: root)
        let installed = store.installedPacks()
        XCTAssertEqual(installed.count, 1)
        XCTAssertEqual(installed[0].name, "en-ru-uk.tzf")
        XCTAssertEqual(installed[0].bytes, 3)
        XCTAssertEqual(Set(installed[0].languages.map(\.code)), ["en", "ru", "uk"])
    }
}

final class LastDictationTests: XCTestCase {
    func testSetAndExpiry() {
        var recent = LastDictation()
        let t0 = Date(timeIntervalSince1970: 1_000)
        recent.set("  hello world \n", now: t0)
        XCTAssertEqual(recent.activeText(now: t0.addingTimeInterval(119)), "hello world")
        XCTAssertEqual(recent.remaining(now: t0.addingTimeInterval(60)), 60, accuracy: 0.001)
        XCTAssertNil(recent.activeText(now: t0.addingTimeInterval(120)))
        XCTAssertNil(recent.text)
        XCTAssertEqual(recent.remaining(now: t0), 0)
    }

    func testClearAndEmptyInput() {
        var recent = LastDictation()
        recent.set("text")
        recent.clear()
        XCTAssertNil(recent.text)
        recent.set("   ")
        XCTAssertNil(recent.text)
    }
}

final class EngineGuardTests: XCTestCase {
    func testMarkersAndReset() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TinyFlowEngineGuard-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let guardState = EngineGuard(directory: dir)
        XCTAssertFalse(guardState.isLoading)
        XCTAssertFalse(guardState.isBlocked)
        try guardState.markLoading()
        XCTAssertTrue(guardState.isLoading)
        try guardState.markBlocked()
        XCTAssertTrue(guardState.isBlocked)
        try guardState.reset()
        XCTAssertFalse(guardState.isLoading)
        XCTAssertFalse(guardState.isBlocked)
    }
}
