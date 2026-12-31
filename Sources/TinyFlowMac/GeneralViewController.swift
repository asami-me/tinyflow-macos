// SPDX-License-Identifier: GPL-3.0-or-later
// General section: enable toggle, language/pack summary, Last dictation recovery.

import AppKit
import TinyFlowCore

@MainActor
final class GeneralViewController: SectionViewController {
    private let openSection: (SettingsSection) -> Void
    private let enableCheckbox = UI.checkbox("Enable TinyFlow", target: nil, action: #selector(enableChanged))
    private let summaryLabel = UI.label("")
    private let lastTextView = NSTextView()
    private let copyButton = UI.button("Copy", target: nil, action: #selector(copyLast))
    private let dismissButton = UI.button("Dismiss", target: nil, action: #selector(dismissLast))

    init(model: AppModel, openSection: @escaping (SettingsSection) -> Void) {
        self.openSection = openSection
        super.init(model: model)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func buildUI() {
        let (root, stack) = UI.rootStackView()
        view = root

        UI.addFullWidth(UI.heading("TinyFlow"), to: stack)
        UI.addFullWidth(UI.note("Offline menu-bar dictation for macOS. Nothing leaves this Mac."), to: stack)
        stack.addArrangedSubview(UI.divider())
        stack.arrangedSubviews.last?.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        UI.addFullWidth(UI.sectionTitle("General"), to: stack)
        enableCheckbox.target = self
        enableCheckbox.action = #selector(enableChanged)
        UI.addFullWidth(enableCheckbox, to: stack)
        UI.addFullWidth(UI.note("Controls whether TinyFlow accepts dictation. Microphone capture opens only while recording."), to: stack)

        summaryLabel.font = NSFont.systemFont(ofSize: 13)
        UI.addFullWidth(summaryLabel, to: stack)
        let quickRow = UI.horizontalStack()
        quickRow.addArrangedSubview(UI.button("Languages & Packs…", target: self, action: #selector(openLanguages)))
        quickRow.addArrangedSubview(UI.button("Permissions…", target: self, action: #selector(openPermissions)))
        stack.addArrangedSubview(quickRow)

        let divider = UI.divider()
        UI.addFullWidth(divider, to: stack)

        UI.addFullWidth(UI.sectionTitle("Last dictation"), to: stack)
        UI.addFullWidth(UI.note("Memory only, kept for 2 minutes after a rejected insertion. It is never written to disk."), to: stack)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.wantsLayer = true
        lastTextView.isEditable = false
        lastTextView.isSelectable = true
        lastTextView.drawsBackground = true
        lastTextView.backgroundColor = .textBackgroundColor
        lastTextView.font = NSFont.systemFont(ofSize: 13)
        lastTextView.textContainerInset = NSSize(width: 6, height: 6)
        lastTextView.autoresizingMask = [.width]
        lastTextView.isVerticallyResizable = true
        lastTextView.isHorizontallyResizable = false
        lastTextView.textContainer?.widthTracksTextView = true
        scroll.documentView = lastTextView
        UI.addFullWidth(scroll, to: stack)
        scroll.heightAnchor.constraint(equalToConstant: 110).isActive = true

        let lastRow = UI.horizontalStack()
        copyButton.target = self
        copyButton.action = #selector(copyLast)
        dismissButton.target = self
        dismissButton.action = #selector(dismissLast)
        lastRow.addArrangedSubview(copyButton)
        lastRow.addArrangedSubview(dismissButton)
        stack.addArrangedSubview(lastRow)
    }

    override func reload() {
        enableCheckbox.state = model.preferences.enabled ? .on : .off
        let language = model.preferences.selectedLanguage
        let packReady = model.store.pack(for: language).isReady
        var parts: [String] = []
        if model.preferences.isAuto {
            let names = model.preferences.autoLanguages().map(\.code).joined(separator: ", ")
            parts.append("Language: Auto-detect (\(names.isEmpty ? "no ready packs" : names))")
        } else {
            parts.append("Language: \(language.label) (\(language.code))")
        }
        parts.append(packReady || (model.preferences.isAuto && !model.preferences.autoLanguages().isEmpty)
                     ? "pack ready" : "pack not imported")
        summaryLabel.stringValue = parts.joined(separator: " · ")

        if let text = model.activeLastDictation() {
            lastTextView.string = text
            lastTextView.textColor = .labelColor
            copyButton.isEnabled = true
            dismissButton.isEnabled = true
        } else {
            lastTextView.string = "Nothing yet."
            lastTextView.textColor = .secondaryLabelColor
            copyButton.isEnabled = false
            dismissButton.isEnabled = false
        }
    }

    @objc private func enableChanged() {
        model.preferences.enabled = enableCheckbox.state == .on
        model.notify()
    }

    @objc private func copyLast() {
        model.copyLastDictation()
    }

    @objc private func dismissLast() {
        model.clearLastDictation()
    }

    @objc private func openLanguages() {
        openSection(.languages)
    }

    @objc private func openPermissions() {
        openSection(.permissions)
    }
}
