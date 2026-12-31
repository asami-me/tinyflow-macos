// SPDX-License-Identifier: GPL-3.0-or-later
// TinyFlow macOS companion window matching TinyFlow mobile's header, pill tabs and warm canvas.

import AppKit
import TinyFlowCore

enum SettingsSection: Int, CaseIterable {
    case general
    case languages
    case voice
    case permissions

    var title: String {
        switch self {
        case .general: return "Main"
        case .languages: return "Languages"
        case .voice: return "Voice"
        case .permissions: return "Permissions"
        }
    }
}

@MainActor
private final class CanvasView: NSView {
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

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let model: AppModel
    private let statusBadge = TFPillBadge("Offline")
    private lazy var segmentControl = TFPillSegmentControl(
        items: SettingsSection.allCases.map(\.title),
        selectedIndex: 0
    ) { [weak self] idx in
        guard let section = SettingsSection(rawValue: idx) else { return }
        self?.showSection(section)
    }
    private let contentContainer = NSView()
    private var controllers: [SettingsSection: SectionViewController] = [:]
    private var currentSection: SettingsSection = .general

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "TinyFlow"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 500, height: 540)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
        buildLayout()
        _ = model.observe { [weak self] in self?.reloadCurrent() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildLayout() {
        guard let window else { return }
        let canvas = CanvasView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = canvas

        // Top brand header matching Android: 5-bar waveform mark + "TinyFlow" + "Offline" pill badge.
        let header = UI.horizontalStack(spacing: 10)
        let mark = TFWaveMarkView()
        let title = NSTextField(labelWithString: "TinyFlow")
        title.font = NSFont.systemFont(ofSize: 23, weight: .bold)
        title.textColor = TFColor.textPrimary
        title.translatesAutoresizingMaskIntoConstraints = false
        header.addArrangedSubview(mark)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UI.flexSpacer())
        header.addArrangedSubview(statusBadge)

        canvas.addSubview(header)
        canvas.addSubview(segmentControl)
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(contentContainer)

        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 26),
            mark.heightAnchor.constraint(equalToConstant: 26),

            header.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 22),
            header.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -22),
            header.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 34),

            segmentControl.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 22),
            segmentControl.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -22),
            segmentControl.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 14),
            segmentControl.heightAnchor.constraint(equalToConstant: 40),

            contentContainer.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: segmentControl.bottomAnchor, constant: 10),
            contentContainer.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
        ])

        showSection(.general)
    }

    func show(section: SettingsSection) {
        segmentControl.selectedIndex = section.rawValue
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
        updateHeaderBadge()
        vc.reload()
    }

    private func updateHeaderBadge() {
        let ready = model.preferences.isReady()
        statusBadge.text = ready ? "Offline" : "Setup"
    }

    private func reloadCurrent() {
        updateHeaderBadge()
        controllers[currentSection]?.reload()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        reloadCurrent()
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
