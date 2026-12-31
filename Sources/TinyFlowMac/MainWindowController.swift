// SPDX-License-Identifier: GPL-3.0-or-later
// Programmatic settings window: sidebar sections + content container.

import AppKit
import TinyFlowCore

enum SettingsSection: Int, CaseIterable {
    case general
    case languages
    case voice
    case permissions

    var title: String {
        switch self {
        case .general: return "General"
        case .languages: return "Languages & Packs"
        case .voice: return "Voice"
        case .permissions: return "Permissions"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "waveform"
        case .languages: return "globe"
        case .voice: return "text.bubble"
        case .permissions: return "lock.shield"
        }
    }
}

private final class SidebarCellView: NSTableCellView {
    init(title: String, symbol: String) {
        super.init(frame: .zero)
        let iv = NSImageView()
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        iv.contentTintColor = .secondaryLabelColor
        addSubview(iv)
        imageView = iv
        let tf = NSTextField(labelWithString: title)
        tf.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        tf.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tf)
        textField = tf
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            iv.centerYAnchor.constraint(equalTo: centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 18),
            iv.heightAnchor.constraint(equalToConstant: 18),
            tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
            tf.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            tf.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let model: AppModel
    private let sidebarTable = NSTableView()
    private let contentContainer = NSView()
    private var controllers: [SettingsSection: SectionViewController] = [:]
    private var currentSection: SettingsSection = .general

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "TinyFlow"
        window.minSize = NSSize(width: 720, height: 520)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
        buildLayout()
        _ = model.observe { [weak self] in self?.reloadCurrent() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildLayout() {
        guard let window, let contentView = window.contentView else { return }

        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .followsWindowActiveState
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(sidebar)

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(contentContainer)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: contentView.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 196),
            contentContainer.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        sidebar.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -6),
            scroll.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 14),
            scroll.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -10),
        ])

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
        column.width = 180
        sidebarTable.addTableColumn(column)
        sidebarTable.headerView = nil
        sidebarTable.backgroundColor = .clear
        sidebarTable.style = .sourceList
        sidebarTable.rowHeight = 32
        sidebarTable.intercellSpacing = NSSize(width: 0, height: 2)
        sidebarTable.dataSource = self
        sidebarTable.delegate = self
        scroll.documentView = sidebarTable

        sidebarTable.selectRowIndexes(IndexSet(integer: SettingsSection.general.rawValue), byExtendingSelection: false)
    }

    func show(section: SettingsSection) {
        sidebarTable.selectRowIndexes(IndexSet(integer: section.rawValue), byExtendingSelection: false)
        showSection(section)
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        reloadCurrent()
    }

    private func controller(for section: SettingsSection) -> SectionViewController {
        if let existing = controllers[section] { return existing }
        let created: SectionViewController
        switch section {
        case .general:
            created = GeneralViewController(model: model) { [weak self] next in self?.show(section: next) }
        case .languages:
            created = LanguagesPacksViewController(model: model)
        case .voice:
            created = VoiceViewController(model: model)
        case .permissions:
            created = PermissionsViewController(model: model)
        }
        controllers[section] = created
        return created
    }

    private func showSection(_ section: SettingsSection) {
        let vc = controller(for: section)
        if currentSection != section || contentContainer.subviews.isEmpty {
            for sub in contentContainer.subviews { sub.removeFromSuperview() }
            currentSection = section
            contentContainer.addSubview(vc.view)
            NSLayoutConstraint.activate([
                vc.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                vc.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                vc.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                vc.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            ])
        }
        vc.reload()
    }

    private func reloadCurrent() {
        controllers[currentSection]?.reload()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        reloadCurrent()
    }

    // MARK: Sidebar table

    func numberOfRows(in tableView: NSTableView) -> Int {
        SettingsSection.allCases.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let section = SettingsSection(rawValue: row) else { return nil }
        return SidebarCellView(title: section.title, symbol: section.symbol)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTable.selectedRow
        guard let section = SettingsSection(rawValue: row) else { return }
        showSection(section)
    }
}

@MainActor
class SectionViewController: NSViewController {
    let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        buildUI()
    }

    func buildUI() {}
    func reload() {}
}
