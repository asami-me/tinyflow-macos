// SPDX-License-Identifier: GPL-3.0-or-later
// Searchable language chooser sheet styled with TinyFlow's warm Paper/Night theme.

import AppKit
import TinyFlowCore

@MainActor
final class LanguagePickerController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let store: PackStore
    private let selectedLanguage: Language
    private let onChoose: (Language) -> Void
    var onDismiss: (() -> Void)?

    private var filtered: [Language] = Language.all
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let chooseButton = TFPillButton("Choose", style: .primary, height: 32, horizontalPadding: 18)

    init(store: PackStore, selected: Language, onChoose: @escaping (Language) -> Void) {
        self.store = store
        self.selectedLanguage = selected
        self.onChoose = onChoose
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 520),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Choose Language"
        super.init(window: window)
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildUI() {
        guard let window else { return }
        let content = PickerCanvasView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = content

        let heading = UI.heading("Choose language")
        content.addSubview(heading)

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = "Search languages, codes or native names"
        searchField.delegate = self
        content.addSubview(searchField)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let languageColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("language"))
        languageColumn.title = "Language"
        languageColumn.width = 270
        let packColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pack"))
        packColumn.title = "Pack"
        packColumn.width = 150
        tableView.addTableColumn(languageColumn)
        tableView.addTableColumn(packColumn)
        tableView.rowHeight = 26
        tableView.backgroundColor = .clear
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsEmptySelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(chooseSelected)
        scroll.documentView = tableView

        let listContainer = UI.roundedFieldContainer(for: scroll)
        content.addSubview(listContainer)

        let cancelButton = TFPillButton("Cancel", style: .outline, height: 32, horizontalPadding: 16,
                                        target: self, action: #selector(cancel))
        chooseButton.target = self
        chooseButton.action = #selector(chooseSelected)
        content.addSubview(cancelButton)
        content.addSubview(chooseButton)

        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            heading.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),

            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            searchField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            searchField.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 10),

            listContainer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            listContainer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            listContainer.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            listContainer.bottomAnchor.constraint(equalTo: chooseButton.topAnchor, constant: -14),

            chooseButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            chooseButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            cancelButton.trailingAnchor.constraint(equalTo: chooseButton.leadingAnchor, constant: -8),
            cancelButton.centerYAnchor.constraint(equalTo: chooseButton.centerYAnchor),
        ])

        selectCurrentLanguage()
    }

    private func selectCurrentLanguage() {
        if let index = filtered.firstIndex(of: selectedLanguage) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
        } else if !filtered.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        chooseButton.isEnabled = !filtered.isEmpty
    }

    func present(on parent: NSWindow) {
        guard let window else { return }
        parent.beginSheet(window) { [weak self] _ in
            self?.onDismiss?()
        }
        window.makeFirstResponder(searchField)
        selectCurrentLanguage()
    }

    private func endSheet() {
        guard let window else { return }
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            close()
        }
    }

    @objc private func cancel() {
        endSheet()
    }

    @objc private func chooseSelected() {
        let row = tableView.selectedRow
        guard row >= 0, row < filtered.count else { return }
        let language = filtered[row]
        let callback = onChoose
        endSheet()
        callback(language)
    }

    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        filtered = query.isEmpty ? Language.all : Language.all.filter { $0.matches(query) }
        tableView.reloadData()
        if !filtered.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        chooseButton.isEnabled = !filtered.isEmpty
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        filtered.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < filtered.count, let tableColumn else { return nil }
        let language = filtered[row]
        let text: String
        if tableColumn.identifier.rawValue == "language" {
            text = "\(language.label) (\(language.code))"
        } else {
            let ready = store.pack(for: language).isReady
            text = ready ? "\(language.model.name)  ✓" : language.model.name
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
}

@MainActor
private final class PickerCanvasView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        apply()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        apply()
    }
    private func apply() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = TFColor.canvas.cgColor
        }
    }
}
