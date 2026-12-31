// SPDX-License-Identifier: GPL-3.0-or-later
// Language selection, verified pack import, auto-detect setup and pack manager.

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
        case .verified: return "Verified"
        case .mismatch: return "Mismatch"
        case .unknown: return "No checksum"
        }
    }
}

@MainActor
final class LanguagesPacksViewController: SectionViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let selectedLanguageLabel = UI.label("", size: 13, weight: .semibold)
    private let expectedPackLabel = UI.note("")
    private let importButton = UI.button("Import Pack…", target: nil, action: #selector(importPack))
    private let progressIndicator = NSProgressIndicator()
    private let importStatusLabel = UI.note("No pack selected.")

    private let autoCheckbox = UI.checkbox("Detect language automatically (TinyLID)", target: nil, action: #selector(autoChanged))
    private let autoHintLabel = UI.note("")
    private let autoStack = UI.verticalStack(spacing: 2)
    private var readyLanguages: [Language] = []

    private let packsTable = NSTableView()
    private let verifyButton = UI.button("Verify", target: nil, action: #selector(verifySelected))
    private let deleteButton = UI.button("Delete", target: nil, action: #selector(deleteSelected))
    private let resetButton = UI.button("Reset Speech Engine", target: nil, action: #selector(resetEngine))
    private let packsStatusLabel = UI.note("")
    private var installedPacks: [InstalledPack] = []
    private var verification: [String: VerificationState] = [:]
    private var isBusy = false
    private var languagePicker: LanguagePickerController?

    override func buildUI() {
        let (root, stack) = UI.rootStackView()
        view = root

        UI.addFullWidth(UI.sectionTitle("Languages & Packs"), to: stack)
        UI.addFullWidth(UI.note("Language packs are downloaded in your browser at the pinned Hugging Face revision, then imported here. TinyFlow verifies exact size and SHA-256 before use; packs are never fetched by the app."), to: stack)

        let languageRow = UI.horizontalStack()
        languageRow.addArrangedSubview(UI.label("Language:", size: 13, weight: .semibold))
        languageRow.addArrangedSubview(selectedLanguageLabel)
        let chooseButton = UI.button("Choose…", target: self, action: #selector(chooseLanguage))
        languageRow.addArrangedSubview(chooseButton)
        stack.addArrangedSubview(languageRow)
        UI.addFullWidth(expectedPackLabel, to: stack)

        let importRow = UI.horizontalStack()
        importButton.target = self
        importButton.action = #selector(importPack)
        importRow.addArrangedSubview(importButton)
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isIndeterminate = true
        progressIndicator.isHidden = true
        importRow.addArrangedSubview(progressIndicator)
        stack.addArrangedSubview(importRow)
        UI.addFullWidth(importStatusLabel, to: stack)

        UI.addFullWidth(UI.divider(), to: stack)

        UI.addFullWidth(UI.sectionTitle("Auto-detect language"), to: stack)
        autoCheckbox.target = self
        autoCheckbox.action = #selector(autoChanged)
        UI.addFullWidth(autoCheckbox, to: stack)
        UI.addFullWidth(autoHintLabel, to: stack)

        let autoScroll = NSScrollView()
        autoScroll.translatesAutoresizingMaskIntoConstraints = false
        autoScroll.hasVerticalScroller = true
        autoScroll.autohidesScrollers = true
        autoScroll.borderType = .bezelBorder
        let autoDocument = NSView()
        autoDocument.translatesAutoresizingMaskIntoConstraints = false
        autoDocument.addSubview(autoStack)
        NSLayoutConstraint.activate([
            autoStack.leadingAnchor.constraint(equalTo: autoDocument.leadingAnchor, constant: 8),
            autoStack.trailingAnchor.constraint(equalTo: autoDocument.trailingAnchor, constant: -8),
            autoStack.topAnchor.constraint(equalTo: autoDocument.topAnchor, constant: 6),
            autoStack.bottomAnchor.constraint(equalTo: autoDocument.bottomAnchor, constant: -6),
        ])
        autoScroll.documentView = autoDocument
        NSLayoutConstraint.activate([
            autoDocument.leadingAnchor.constraint(equalTo: autoScroll.contentView.leadingAnchor),
            autoDocument.trailingAnchor.constraint(equalTo: autoScroll.contentView.trailingAnchor),
            autoDocument.topAnchor.constraint(equalTo: autoScroll.contentView.topAnchor),
            autoDocument.widthAnchor.constraint(equalTo: autoScroll.contentView.widthAnchor),
        ])
        UI.addFullWidth(autoScroll, to: stack)
        autoScroll.heightAnchor.constraint(equalToConstant: 112).isActive = true

        UI.addFullWidth(UI.divider(), to: stack)

        UI.addFullWidth(UI.sectionTitle("Installed packs"), to: stack)
        let packsScroll = NSScrollView()
        packsScroll.translatesAutoresizingMaskIntoConstraints = false
        packsScroll.hasVerticalScroller = true
        packsScroll.autohidesScrollers = true
        packsScroll.borderType = .bezelBorder

        let packColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pack"))
        packColumn.title = "Pack"
        packColumn.width = 190
        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "Size"
        sizeColumn.width = 80
        let statusColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        statusColumn.title = "Checksum"
        statusColumn.width = 150
        packsTable.addTableColumn(packColumn)
        packsTable.addTableColumn(sizeColumn)
        packsTable.addTableColumn(statusColumn)
        packsTable.rowHeight = 22
        packsTable.usesAlternatingRowBackgroundColors = true
        packsTable.dataSource = self
        packsTable.delegate = self
        packsScroll.documentView = packsTable
        UI.addFullWidth(packsScroll, to: stack)
        packsScroll.heightAnchor.constraint(equalToConstant: 112).isActive = true

        let packButtons = UI.horizontalStack()
        verifyButton.target = self
        verifyButton.action = #selector(verifySelected)
        deleteButton.target = self
        deleteButton.action = #selector(deleteSelected)
        resetButton.target = self
        resetButton.action = #selector(resetEngine)
        packButtons.addArrangedSubview(verifyButton)
        packButtons.addArrangedSubview(deleteButton)
        packButtons.addArrangedSubview(resetButton)
        stack.addArrangedSubview(packButtons)
        UI.addFullWidth(packsStatusLabel, to: stack)
    }

    override func reload() {
        let preferences = model.preferences
        let store = model.store
        let language = preferences.selectedLanguage

        selectedLanguageLabel.stringValue = "\(language.label) (\(language.code))"
        expectedPackLabel.stringValue = "Selected language uses \(language.model.name).gz · installed packs: \(store.installedPacks().count)"

        autoCheckbox.state = preferences.isAuto ? .on : .off
        autoCheckbox.isEnabled = preferences.isAuto || preferences.canAuto()
        if preferences.isAuto {
            autoHintLabel.stringValue = "TinyLID picks among the checked languages from the start of the speech (up to 30 s)."
        } else if preferences.canAuto() {
            autoHintLabel.stringValue = "Two or more distinct ready languages are checked below; enable to let TinyLID choose."
        } else {
            autoHintLabel.stringValue = "Requires at least two ready packs with different languages checked below."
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
        autoCheckbox.isEnabled = !isBusy && (model.preferences.isAuto || model.preferences.canAuto())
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
        model.preferences.setAuto(autoCheckbox.state == .on)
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
            try? model.engineGuard.reset()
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
        label.font = NSFont.systemFont(ofSize: 12)
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePackButtons()
    }
}
