// SPDX-License-Identifier: GPL-3.0-or-later
// Languages & Packs tab matching TinyFlow mobile's card styling and SHA-256 verified pack flow.

import AppKit
import TinyFlowCore
import UniformTypeIdentifiers

private enum VerificationState {
    case unchecked
    case verified
    case mismatch
    case unknown

    var label: String {
        switch self {
        case .unchecked: return "Not verified"
        case .verified: return "Verified ✓"
        case .mismatch: return "Mismatch"
        case .unknown: return "No checksum"
        }
    }
}

@MainActor
final class LanguagesPacksViewController: SectionViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let selectedLanguageLabel = UI.label("", size: 17, weight: .semibold)
    private let expectedPackLabel = UI.note("")
    private let importButton = TFPillButton("Import Pack…", style: .primary, height: 32, horizontalPadding: 16)
    private let progressIndicator = NSProgressIndicator()
    private let importStatusLabel = UI.note("Download the pack in your browser, then import the .tzf.gz file here.")

    private let autoSwitch = TFSwitch()
    private let autoHintLabel = UI.note("")
    private let autoStack = UI.verticalStack(spacing: 4)
    private var readyLanguages: [Language] = []

    private let packsTable = NSTableView()
    private let verifyButton = TFPillButton("Verify", style: .outline, height: 30, horizontalPadding: 14)
    private let deleteButton = TFPillButton("Delete", style: .destructive, height: 30, horizontalPadding: 14)
    private let resetButton = TFPillButton("Reset Speech Engine", style: .outline, height: 30, horizontalPadding: 14)
    private let packsStatusLabel = UI.note("")
    private var installedPacks: [InstalledPack] = []
    private var verification: [String: VerificationState] = [:]
    private var isBusy = false
    private var languagePicker: LanguagePickerController?

    override func buildUI() {
        let (scroll, stack) = UI.scrollableStackView(spacing: 14)
        view = scroll

        // 1. Selected language & import card.
        let (langCard, langInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 10)
        let headerCol = UI.verticalStack(spacing: 2)
        UI.addFullWidth(UI.note("Selected language"), to: headerCol)
        UI.addFullWidth(selectedLanguageLabel, to: headerCol)
        UI.addFullWidth(expectedPackLabel, to: headerCol)
        let chooseButton = TFPillButton("Choose…", style: .outline, height: 32, horizontalPadding: 16,
                                        target: self, action: #selector(chooseLanguage))
        UI.addFullWidth(UI.leadingTrailingRow(leading: headerCol, trailing: chooseButton), to: langInner)

        UI.addFullWidth(UI.hairline(), to: langInner)

        let importRow = UI.horizontalStack(spacing: 10)
        importButton.target = self
        importButton.action = #selector(importPack)
        importRow.addArrangedSubview(importButton)
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isIndeterminate = true
        progressIndicator.isHidden = true
        importRow.addArrangedSubview(progressIndicator)
        langInner.addArrangedSubview(importRow)
        UI.addFullWidth(importStatusLabel, to: langInner)
        UI.addFullWidth(langCard, to: stack)

        // 2. Auto-detect card.
        let (autoCard, autoInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 10)
        autoSwitch.target = self
        autoSwitch.action = #selector(autoChanged)
        let autoCol = UI.verticalStack(spacing: 2)
        UI.addFullWidth(UI.sectionTitle("Auto-detect language"), to: autoCol)
        UI.addFullWidth(autoHintLabel, to: autoCol)
        UI.addFullWidth(UI.leadingTrailingRow(leading: autoCol, trailing: autoSwitch), to: autoInner)

        let autoScroll = NSScrollView()
        autoScroll.translatesAutoresizingMaskIntoConstraints = false
        autoScroll.hasVerticalScroller = true
        autoScroll.autohidesScrollers = true
        autoScroll.drawsBackground = false
        autoScroll.borderType = .noBorder
        let autoDocument = TFFlippedView()
        autoDocument.translatesAutoresizingMaskIntoConstraints = false
        autoDocument.addSubview(autoStack)
        NSLayoutConstraint.activate([
            autoStack.leadingAnchor.constraint(equalTo: autoDocument.leadingAnchor, constant: 2),
            autoStack.trailingAnchor.constraint(equalTo: autoDocument.trailingAnchor, constant: -2),
            autoStack.topAnchor.constraint(equalTo: autoDocument.topAnchor, constant: 2),
            autoStack.bottomAnchor.constraint(equalTo: autoDocument.bottomAnchor, constant: -2),
        ])
        autoScroll.documentView = autoDocument
        NSLayoutConstraint.activate([
            autoDocument.leadingAnchor.constraint(equalTo: autoScroll.contentView.leadingAnchor),
            autoDocument.trailingAnchor.constraint(equalTo: autoScroll.contentView.trailingAnchor),
            autoDocument.topAnchor.constraint(equalTo: autoScroll.contentView.topAnchor),
            autoDocument.widthAnchor.constraint(equalTo: autoScroll.contentView.widthAnchor),
        ])
        UI.addFullWidth(UI.roundedFieldContainer(for: autoScroll, height: 112), to: autoInner)
        UI.addFullWidth(
            UI.note("Up to 2 packs stay warm in memory for instant switching. Click EN ⇄ / AR ⇄ on the live caption while hands-free to flip mid-utterance."),
            to: autoInner)
        UI.addFullWidth(autoCard, to: stack)

        // 3. Installed packs card.
        let (packsCard, packsInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 10)
        UI.addFullWidth(UI.sectionTitle("Installed packs"), to: packsInner)

        let packsScroll = NSScrollView()
        packsScroll.translatesAutoresizingMaskIntoConstraints = false
        packsScroll.hasVerticalScroller = true
        packsScroll.autohidesScrollers = true
        packsScroll.drawsBackground = false
        packsScroll.borderType = .noBorder

        let packColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pack"))
        packColumn.title = "Pack"
        packColumn.width = 210
        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "Size"
        sizeColumn.width = 85
        let statusColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        statusColumn.title = "Checksum"
        statusColumn.width = 140
        packsTable.addTableColumn(packColumn)
        packsTable.addTableColumn(sizeColumn)
        packsTable.addTableColumn(statusColumn)
        packsTable.rowHeight = 24
        packsTable.backgroundColor = .clear
        packsTable.usesAlternatingRowBackgroundColors = false
        packsTable.dataSource = self
        packsTable.delegate = self
        packsScroll.documentView = packsTable
        UI.addFullWidth(UI.roundedFieldContainer(for: packsScroll, height: 120), to: packsInner)

        let leftPackButtons = UI.horizontalStack(spacing: 8)
        verifyButton.target = self
        verifyButton.action = #selector(verifySelected)
        deleteButton.target = self
        deleteButton.action = #selector(deleteSelected)
        resetButton.target = self
        resetButton.action = #selector(resetEngine)
        leftPackButtons.addArrangedSubview(verifyButton)
        leftPackButtons.addArrangedSubview(deleteButton)
        UI.addFullWidth(UI.leadingTrailingRow(leading: leftPackButtons, trailing: resetButton), to: packsInner)
        UI.addFullWidth(packsStatusLabel, to: packsInner)
        UI.addFullWidth(packsCard, to: stack)
    }

    override func reload() {
        let preferences = model.preferences
        let store = model.store
        let language = preferences.selectedLanguage

        selectedLanguageLabel.stringValue = "\(language.label) (\(language.code))"
        expectedPackLabel.stringValue = "Uses \(language.model.name).gz (\(UI.bytesString(language.model.bytes))) · installed packs: \(store.installedPacks().count)"

        autoSwitch.isOn = preferences.isAuto
        autoSwitch.isEnabled = !isBusy && (preferences.isAuto || preferences.canAuto())
        if preferences.isAuto {
            autoHintLabel.stringValue = "TinyLID picks among checked languages from the start of speech."
        } else if preferences.canAuto() {
            autoHintLabel.stringValue = "Ready — turn on to detect automatically between checked languages."
        } else {
            autoHintLabel.stringValue = "Check at least two distinct ready languages below to enable."
        }

        let selected = language
        readyLanguages = Language.all
            .filter { store.pack(for: $0).isReady }
            .sorted { first, second in
                if first == selected { return second != selected }
                if second == selected { return false }
                return first.label.localizedCaseInsensitiveCompare(second.label) == .orderedAscending
            }
        for existing in autoStack.arrangedSubviews {
            autoStack.removeArrangedSubview(existing)
            existing.removeFromSuperview()
        }
        if readyLanguages.isEmpty {
            autoStack.addArrangedSubview(UI.note("No ready packs installed yet."))
        } else {
            let checked = preferences.autoLanguageCodes
            for (index, ready) in readyLanguages.enumerated() {
                let checkbox = NSButton(
                    checkboxWithTitle: "\(ready.label) (\(ready.code)) — \(ready.model.name)",
                    target: self, action: #selector(autoLanguageChanged(_:)))
                checkbox.translatesAutoresizingMaskIntoConstraints = false
                checkbox.font = NSFont.systemFont(ofSize: 12.5)
                checkbox.tag = index
                checkbox.state = checked.contains(ready.code) ? .on : .off
                autoStack.addArrangedSubview(checkbox)
            }
        }

        let previousSelection = selectedPackName()
        installedPacks = store.installedPacks()
        packsTable.reloadData()
        if let previousSelection, let index = installedPacks.firstIndex(where: { $0.name == previousSelection }) {
            packsTable.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else if !installedPacks.isEmpty {
            packsTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        } else {
            packsTable.deselectAll(nil)
        }
        updatePackButtons()
    }

    private func selectedPackName() -> String? {
        let row = packsTable.selectedRow
        guard row >= 0, row < installedPacks.count else { return nil }
        return installedPacks[row].name
    }

    private func updatePackButtons() {
        let hasSelection = selectedPackName() != nil
        verifyButton.isEnabled = !isBusy && hasSelection
        deleteButton.isEnabled = !isBusy && hasSelection
        resetButton.isEnabled = !isBusy
        importButton.isEnabled = !isBusy
        autoSwitch.isEnabled = !isBusy && (model.preferences.isAuto || model.preferences.canAuto())
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        progressIndicator.isHidden = !busy
        if busy { progressIndicator.startAnimation(nil) } else { progressIndicator.stopAnimation(nil) }
        updatePackButtons()
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window = view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    // MARK: Language selection

    @objc private func chooseLanguage() {
        guard let parent = view.window else { return }
        let picker = LanguagePickerController(
            store: model.store, selected: model.preferences.selectedLanguage
        ) { [weak self] language in
            guard let self else { return }
            self.model.preferences.select(language)
            self.model.notify()
            self.reload()
        }
        picker.onDismiss = { [weak self] in self?.languagePicker = nil }
        languagePicker = picker
        picker.present(on: parent)
    }

    @objc private func autoChanged() {
        model.preferences.setAuto(autoSwitch.isOn)
        model.notify()
        reload()
    }

    @objc private func autoLanguageChanged(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < readyLanguages.count else { return }
        model.preferences.setAutoLanguage(readyLanguages[sender.tag], on: sender.state == .on)
        model.notify()
        reload()
    }

    // MARK: Pack import

    @objc private func importPack() {
        guard let window = view.window else { return }
        let language = model.preferences.selectedLanguage
        let panel = NSOpenPanel()
        panel.title = "Import Language Pack"
        panel.message = "Choose the downloaded \(language.model.name).gz file"
        panel.prompt = "Import"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let gzType = UTType(filenameExtension: "gz") {
            panel.allowedContentTypes = [gzType]
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self?.performImport(url: url, language: language) }
        }
    }

    private func performImport(url: URL, language: Language) {
        if let other = PackCatalog.packs.values.first(where: {
            $0.name != language.model.name && url.lastPathComponent == $0.name + ".gz"
        }) {
            showAlert(title: "Wrong language pack",
                      message: "That file is \(other.name).gz, but \(language.label) uses \(language.model.name).gz. Choose the matching language first.")
            return
        }
        let store = model.store
        let runtimeDirectory = model.bundledRuntimeModelsDirectory()
        setBusy(true)
        importStatusLabel.stringValue = "Verifying \(url.lastPathComponent) and importing \(language.model.name)…"
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try store.importPack(language: language, gzipURL: url, runtimeDirectory: runtimeDirectory)
                }.value
                verification[language.model.name] = .verified
                model.preferences.select(language)
                setBusy(false)
                importStatusLabel.stringValue = "Imported \(language.model.name) — size and SHA-256 verified."
                model.notify()
                reload()
            } catch {
                setBusy(false)
                importStatusLabel.stringValue = "Import failed."
                showAlert(title: "Import failed", message: (error as? LocalizedError)?.errorDescription ?? "\(error)")
                reload()
            }
        }
    }

    // MARK: Pack manager

    @objc private func verifySelected() {
        guard let name = selectedPackName(), !isBusy else { return }
        let store = model.store
        setBusy(true)
        packsStatusLabel.stringValue = "Verifying \(name)…"
        Task {
            let result: Bool?
            do {
                result = try await Task.detached(priority: .userInitiated) {
                    try store.verifyPack(name: name)
                }.value
            } catch {
                result = false
            }
            switch result {
            case .some(true):
                verification[name] = .verified
                packsStatusLabel.stringValue = "\(name): checksum verified."
            case .some(false):
                verification[name] = .mismatch
                packsStatusLabel.stringValue = "\(name): checksum mismatch — delete and re-import."
            case .none:
                verification[name] = .unknown
                packsStatusLabel.stringValue = "\(name): no recorded checksum available."
            }
            setBusy(false)
            packsTable.reloadData()
            model.notify()
        }
    }

    @objc private func deleteSelected() {
        guard let name = selectedPackName(), !isBusy else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete \(name)?"
        alert.informativeText = "Dictation in languages that use this pack stops working until you import it again."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try model.store.deletePack(name: name)
            verification.removeValue(forKey: name)
            model.preferences.reconcilePacks()
            try? model.resetSpeechEngine()
            packsStatusLabel.stringValue = "Deleted \(name)."
            model.notify()
            reload()
        } catch {
            showAlert(title: "Could not delete pack", message: "\(error)")
        }
    }

    @objc private func resetEngine() {
        do {
            try model.resetSpeechEngine()
            packsStatusLabel.stringValue = "Speech engine reset: load markers cleared."
            reload()
        } catch {
            showAlert(title: "Could not reset speech engine", message: "\(error)")
        }
    }

    // MARK: Packs table

    func numberOfRows(in tableView: NSTableView) -> Int {
        installedPacks.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < installedPacks.count, let tableColumn else { return nil }
        let pack = installedPacks[row]
        let text: String
        switch tableColumn.identifier.rawValue {
        case "pack":
            text = pack.name
        case "size":
            text = UI.bytesString(pack.bytes)
        default:
            text = (verification[pack.name] ?? .unchecked).label
        }
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: text)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        label.font = NSFont.systemFont(ofSize: 12.5)
        label.textColor = .controlTextColor
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePackButtons()
    }
}
