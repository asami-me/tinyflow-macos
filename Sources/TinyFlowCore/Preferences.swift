// SPDX-License-Identifier: GPL-3.0-or-later
// UserDefaults-backed settings and language/auto-detect state (pure Foundation, unit-testable).

import Foundation

public final class Preferences {
    public let defaults: UserDefaults
    public let store: PackStore

    private enum Keys {
        static let enabled = "app.enabled"
        static let hasOpenedBefore = "app.hasOpenedBefore"
        static let language = "models.language"
        static let auto = "models.auto"
        static let autoLanguages = "models.auto_languages"
        static let commands = "voice.commands"
        static let autoFinish = "voice.autoFinish"
        static let fillers = "voice.fillers"
        static let terminal = "voice.terminal"
        static let context = "voice.context"
        static let replacements = "voice.replacements"
    }

    public init(defaults: UserDefaults = .standard,
                store: PackStore = PackStore(root: PackStore.defaultRoot())) {
        self.defaults = defaults
        self.store = store
    }

    private func bool(_ key: String, default defaultValue: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? defaultValue : defaults.bool(forKey: key)
    }

    // MARK: General

    public var enabled: Bool {
        get { bool(Keys.enabled, default: true) }
        set { defaults.set(newValue, forKey: Keys.enabled) }
    }

    public var hasOpenedBefore: Bool {
        get { defaults.bool(forKey: Keys.hasOpenedBefore) }
        set { defaults.set(newValue, forKey: Keys.hasOpenedBefore) }
    }

    // MARK: Voice defaults

    public var commandsEnabled: Bool {
        get { bool(Keys.commands, default: true) }
        set { defaults.set(newValue, forKey: Keys.commands) }
    }

    /// Optional long-pause auto-finish is off by default (manual ✓ finish).
    public var autoFinish: Bool {
        get { bool(Keys.autoFinish, default: false) }
        set { defaults.set(newValue, forKey: Keys.autoFinish) }
    }

    public var removeFillers: Bool {
        get { bool(Keys.fillers, default: true) }
        set { defaults.set(newValue, forKey: Keys.fillers) }
    }

    /// Explicit override: treat every field as terminal-like (lowercase, drop trailing punctuation).
    public var terminalMode: Bool {
        get { bool(Keys.terminal, default: false) }
        set { defaults.set(newValue, forKey: Keys.terminal) }
    }

    public var contextWords: String {
        get { defaults.string(forKey: Keys.context) ?? "" }
        set { defaults.set(newValue, forKey: Keys.context) }
    }

    public var replacementRules: String {
        get { defaults.string(forKey: Keys.replacements) ?? "" }
        set { defaults.set(newValue, forKey: Keys.replacements) }
    }

    // MARK: Languages and auto-detect

    public var selectedLanguage: Language {
        let code = defaults.string(forKey: Keys.language) ?? Language.en.code
        return Language.byCode(code) ?? .en
    }

    public var isAuto: Bool {
        defaults.bool(forKey: Keys.auto)
    }

    public var autoLanguageCodes: Set<String> {
        Set(defaults.stringArray(forKey: Keys.autoLanguages) ?? [])
    }

    private func writeAutoCodes(_ codes: Set<String>) {
        defaults.set(Array(codes).sorted(), forKey: Keys.autoLanguages)
    }

    /// Select a fixed language: turns auto off and records this and the previous ready language as auto candidates.
    public func select(_ language: Language) {
        let previous = selectedLanguage
        defaults.set(language.code, forKey: Keys.language)
        defaults.set(false, forKey: Keys.auto)
        var codes = autoLanguageCodes
        if store.pack(for: previous).isReady { codes.insert(previous.code) }
        if store.pack(for: language).isReady { codes.insert(language.code) }
        writeAutoCodes(codes)
    }

    /// Explicitly added auto-detect languages whose packs are installed.
    public func autoSet() -> [Language] {
        let codes = autoLanguageCodes
        return Language.all.filter { codes.contains($0.code) && store.pack(for: $0).isReady }
    }

    /// Languages available to auto detection, falling back to the selected ready pack.
    public func autoLanguages() -> [Language] {
        let ready = autoSet()
        if !ready.isEmpty { return ready }
        let fallback = selectedLanguage
        return store.pack(for: fallback).isReady ? [fallback] : []
    }

    /// True when at least two acoustically distinct ready languages are configured for TinyLID.
    public func canAuto() -> Bool {
        Set(autoSet().map(\.lidKey)).count >= 2
    }

    public func setAuto(_ on: Bool) {
        let effective = on && canAuto()
        if effective {
            let current = selectedLanguage
            if !store.pack(for: current).isReady, let replacement = autoSet().first {
                defaults.set(replacement.code, forKey: Keys.language)
            }
        }
        defaults.set(effective, forKey: Keys.auto)
    }

    public func setAutoLanguage(_ language: Language, on: Bool) {
        var codes = autoLanguageCodes
        if on { codes.insert(language.code) } else { codes.remove(language.code) }
        let ready = Language.all.filter { codes.contains($0.code) && store.pack(for: $0).isReady }
        let distinct = Set(ready.map(\.lidKey)).count
        if distinct < 2 && isAuto {
            defaults.set(false, forKey: Keys.auto)
        }
        writeAutoCodes(codes)
    }

    /// Drop references to deleted packs, pick a ready fallback language and disable auto if it no longer qualifies.
    public func reconcilePacks() {
        let codes = autoLanguageCodes
        let readyCodes = Set(Language.all.filter { codes.contains($0.code) && store.pack(for: $0).isReady }.map(\.code))
        let readyAuto = Language.all.filter { readyCodes.contains($0.code) }
        var selected = selectedLanguage
        if !store.pack(for: selected).isReady {
            selected = readyAuto.first
                ?? Language.all.first { store.pack(for: $0).isReady }
                ?? selected
        }
        let canStayAuto = Set(readyAuto.map(\.lidKey)).count >= 2
        defaults.set(selected.code, forKey: Keys.language)
        writeAutoCodes(readyCodes)
        if !canStayAuto { defaults.set(false, forKey: Keys.auto) }
    }

    /// True when dictation has a usable language path (fixed ready pack or at least one auto language).
    public func isReady() -> Bool {
        if isAuto { return !autoLanguages().isEmpty }
        return store.pack(for: selectedLanguage).isReady
    }
}
