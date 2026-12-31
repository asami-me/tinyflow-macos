// SPDX-License-Identifier: GPL-3.0-or-later
// Voice settings: commands, fillers, auto-finish, context words and replacement rules.

import AppKit
import TinyFlowCore

@MainActor
final class VoiceViewController: SectionViewController, NSTextFieldDelegate, NSTextViewDelegate {
    private let commandsCheckbox = UI.checkbox("Spoken commands", target: nil, action: #selector(toggleChanged))
    private let autoFinishCheckbox = UI.checkbox("Finish after long pause (6 s)", target: nil, action: #selector(toggleChanged))
    private let fillersCheckbox = UI.checkbox("Remove fillers (English and Arabic only)", target: nil, action: #selector(toggleChanged))
    private let terminalCheckbox = UI.checkbox("Terminal mode everywhere", target: nil, action: #selector(toggleChanged))
    private let contextField = NSTextField()
    private let rulesTextView = NSTextView()

    override func buildUI() {
        let (root, stack) = UI.rootStackView()
        view = root

        UI.addFullWidth(UI.sectionTitle("Voice"), to: stack)
        UI.addFullWidth(UI.note("Defaults: manual ✓ finish, spoken commands on, filler removal on, long-pause auto-finish off. Settings stay on this Mac."), to: stack)

        commandsCheckbox.target = self
        commandsCheckbox.action = #selector(toggleChanged)
        UI.addFullWidth(commandsCheckbox, to: stack)
        UI.addFullWidth(UI.note("Whole-utterance commands such as “new line”, “delete that”, “delete word” and “press enter”. Delete-that, delete-word and backspace only touch text TinyFlow itself inserted; “clear all”, cut and paste act on the field as spoken."), to: stack)

        fillersCheckbox.target = self
        fillersCheckbox.action = #selector(toggleChanged)
        UI.addFullWidth(fillersCheckbox, to: stack)
        UI.addFullWidth(UI.note("Conservative removal of hesitation sounds; ambiguous Arabic discourse words are left untouched."), to: stack)

        terminalCheckbox.target = self
        terminalCheckbox.action = #selector(toggleChanged)
        UI.addFullWidth(terminalCheckbox, to: stack)
        UI.addFullWidth(UI.note("Known terminal apps (Terminal, iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper) are detected automatically and get lowercase text without trailing punctuation. Enable to force that cleanup in any app."), to: stack)

        autoFinishCheckbox.target = self
        autoFinishCheckbox.action = #selector(toggleChanged)
        UI.addFullWidth(autoFinishCheckbox, to: stack)
        UI.addFullWidth(UI.note("Wait 6 seconds without transcript changes, then finish automatically. Manual ✓ finish remains the default."), to: stack)

        UI.addFullWidth(UI.divider(), to: stack)

        UI.addFullWidth(UI.sectionTitle("Context words"), to: stack)
        UI.addFullWidth(UI.note("Names, jargon and commands to bias recognition toward (e.g. git status, ssh, hostnames)."), to: stack)
        contextField.translatesAutoresizingMaskIntoConstraints = false
        contextField.placeholderString = "Optional context words"
        contextField.delegate = self
        UI.addFullWidth(contextField, to: stack)

        UI.addFullWidth(UI.sectionTitle("Replacement rules"), to: stack)
        UI.addFullWidth(UI.note("One rule per line: phrase => replacement or re:pattern => replacement (regex, $1 groups). Applied before commands."), to: stack)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        rulesTextView.isRichText = false
        rulesTextView.allowsUndo = true
        rulesTextView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        rulesTextView.textContainerInset = NSSize(width: 6, height: 6)
        rulesTextView.autoresizingMask = [.width]
        rulesTextView.isVerticallyResizable = true
        rulesTextView.isHorizontallyResizable = false
        rulesTextView.textContainer?.widthTracksTextView = true
        rulesTextView.delegate = self
        scroll.documentView = rulesTextView
        UI.addFullWidth(scroll, to: stack)
        scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true

        UI.addFullWidth(UI.note("Examples: gonna => going to · re:\\b(um|uh)\\b\\s* => · get status => git status"), to: stack)
    }

    override func reload() {
        commandsCheckbox.state = model.preferences.commandsEnabled ? .on : .off
        autoFinishCheckbox.state = model.preferences.autoFinish ? .on : .off
        fillersCheckbox.state = model.preferences.removeFillers ? .on : .off
        terminalCheckbox.state = model.preferences.terminalMode ? .on : .off
        if contextField.currentEditor() == nil {
            contextField.stringValue = model.preferences.contextWords
        }
        if rulesTextView.window?.firstResponder !== rulesTextView {
            rulesTextView.string = model.preferences.replacementRules
        }
    }

    @objc private func toggleChanged() {
        model.preferences.commandsEnabled = commandsCheckbox.state == .on
        model.preferences.autoFinish = autoFinishCheckbox.state == .on
        model.preferences.removeFillers = fillersCheckbox.state == .on
        model.preferences.terminalMode = terminalCheckbox.state == .on
        model.notify()
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === contextField else { return }
        model.preferences.contextWords = field.stringValue
    }

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView, textView === rulesTextView else { return }
        model.preferences.replacementRules = textView.string
    }
}
