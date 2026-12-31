// SPDX-License-Identifier: GPL-3.0-or-later
// Voice settings tab matching TinyFlow mobile: grouped Lime toggles, command sheet, context & replacements.

import AppKit
import TinyFlowCore

@MainActor
final class VoiceViewController: SectionViewController, NSTextFieldDelegate, NSTextViewDelegate {
    private let commandsSwitch = TFSwitch()
    private let fillersSwitch = TFSwitch()
    private let autoFinishSwitch = TFSwitch()
    private let terminalSwitch = TFSwitch()
    private let contextField = NSTextField()
    private let rulesTextView = NSTextView()

    override func buildUI() {
        let (scroll, stack) = UI.scrollableStackView(spacing: 14)
        view = scroll

        // 1. Voice toggles card.
        let (toggleCard, toggleInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 12)
        for sw in [commandsSwitch, fillersSwitch, autoFinishSwitch, terminalSwitch] {
            sw.target = self
            sw.action = #selector(toggleChanged)
        }
        UI.addFullWidth(UI.toggleRow(
            title: "Spoken commands",
            detail: "Whole-utterance commands like “new line”, “delete that” and “press enter”. Delete/undo commands only touch text TinyFlow itself inserted.",
            toggle: commandsSwitch), to: toggleInner)
        UI.addFullWidth(UI.hairline(), to: toggleInner)
        UI.addFullWidth(UI.toggleRow(
            title: "Finish after long pause",
            detail: "Off by default: tap ✓ when finished so thinking pauses never cut you off. When on, inserts after 6 seconds of silence.",
            toggle: autoFinishSwitch), to: toggleInner)
        UI.addFullWidth(UI.hairline(), to: toggleInner)
        UI.addFullWidth(UI.toggleRow(
            title: "Remove fillers",
            detail: "Drops hesitation sounds (“um”, “uh”, “erm”, “اممم”) without rewording. English and Arabic only; ambiguous Arabic words stay untouched.",
            toggle: fillersSwitch), to: toggleInner)
        UI.addFullWidth(UI.hairline(), to: toggleInner)
        UI.addFullWidth(UI.toggleRow(
            title: "Terminal mode everywhere",
            detail: "Known terminals (Terminal, iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper) auto-detect and drop trailing punctuation. Turn on to apply everywhere.",
            toggle: terminalSwitch), to: toggleInner)
        UI.addFullWidth(toggleCard, to: stack)

        // 2. Voice commands cheat sheet card (matches Android Voice tab).
        let (cmdCard, cmdInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 8)
        UI.addFullWidth(UI.sectionTitle("Voice commands"), to: cmdInner)
        let rows: [(String, String)] = [
            ("new line · new paragraph", "Insert line or paragraph break"),
            ("delete that · delete word · backspace", "Remove TinyFlow-inserted text"),
            ("clear all", "Clear the focused field"),
            ("select all · copy · cut · paste", "Standard editor actions"),
            ("press enter", "Send / submit or newline"),
            ("period · comma · question mark · exclamation mark", "Insert punctuation"),
        ]
        for (idx, item) in rows.enumerated() {
            if idx > 0 { UI.addFullWidth(UI.hairline(), to: cmdInner) }
            let row = UI.horizontalStack(spacing: 12)
            row.alignment = .top
            let left = UI.label(item.0, size: 12.5, weight: .semibold, color: TFColor.textPrimary)
            let right = UI.note(item.1)
            row.addArrangedSubview(left)
            row.addArrangedSubview(right)
            left.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.46).isActive = true
            UI.addFullWidth(row, to: cmdInner)
        }
        UI.addFullWidth(UI.note("Use “literal …” to type command words verbatim."), to: cmdInner)
        UI.addFullWidth(cmdCard, to: stack)

        // 3. Context words card.
        let (ctxCard, ctxInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 8)
        UI.addFullWidth(UI.sectionTitle("Context words"), to: ctxInner)
        UI.addFullWidth(
            UI.note("Words and names TinyASR should favour, separated by spaces or commas. Longer or rare words work best; add short misheard words as replacement rules instead."),
            to: ctxInner)
        contextField.isBordered = false
        contextField.drawsBackground = false
        contextField.focusRingType = .none
        contextField.font = NSFont.systemFont(ofSize: 13)
        contextField.textColor = TFColor.textPrimary
        contextField.placeholderString = "git status, ssh, kubectl, my-server, TinyFlow"
        contextField.delegate = self
        UI.addFullWidth(UI.roundedFieldContainer(for: contextField), to: ctxInner)
        UI.addFullWidth(ctxCard, to: stack)

        // 4. Replacement rules card.
        let (repCard, repInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 8)
        UI.addFullWidth(UI.sectionTitle("Replacements"), to: repInner)
        UI.addFullWidth(
            UI.note("One rule per line: phrase => replacement. Prefix with re: for a regular expression ($1, $2 work). Applied before commands."),
            to: repInner)

        let rulesScroll = NSScrollView()
        rulesScroll.translatesAutoresizingMaskIntoConstraints = false
        rulesScroll.hasVerticalScroller = true
        rulesScroll.autohidesScrollers = true
        rulesScroll.drawsBackground = false
        rulesScroll.borderType = .noBorder
        rulesTextView.isRichText = false
        rulesTextView.allowsUndo = true
        rulesTextView.drawsBackground = false
        rulesTextView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        rulesTextView.textColor = TFColor.textPrimary
        rulesTextView.insertionPointColor = TFColor.textPrimary
        rulesTextView.textContainerInset = NSSize(width: 2, height: 2)
        rulesTextView.autoresizingMask = [.width]
        rulesTextView.isVerticallyResizable = true
        rulesTextView.isHorizontallyResizable = false
        rulesTextView.textContainer?.widthTracksTextView = true
        rulesTextView.delegate = self
        rulesScroll.documentView = rulesTextView
        UI.addFullWidth(UI.roundedFieldContainer(for: rulesScroll, height: 118), to: repInner)
        UI.addFullWidth(UI.note("Examples: get status => git status · gonna => going to · re:\\b(um|uh)\\b\\s* =>"), to: repInner)
        UI.addFullWidth(repCard, to: stack)
    }

    override func reload() {
        commandsSwitch.isOn = model.preferences.commandsEnabled
        autoFinishSwitch.isOn = model.preferences.autoFinish
        fillersSwitch.isOn = model.preferences.removeFillers
        terminalSwitch.isOn = model.preferences.terminalMode
        if contextField.currentEditor() == nil {
            contextField.stringValue = model.preferences.contextWords
        }
        if rulesTextView.window?.firstResponder !== rulesTextView {
            rulesTextView.string = model.preferences.replacementRules
        }
    }

    @objc private func toggleChanged() {
        model.preferences.commandsEnabled = commandsSwitch.isOn
        model.preferences.autoFinish = autoFinishSwitch.isOn
        model.preferences.removeFillers = fillersSwitch.isOn
        model.preferences.terminalMode = terminalSwitch.isOn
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
