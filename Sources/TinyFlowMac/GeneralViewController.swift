// SPDX-License-Identifier: GPL-3.0-or-later
// Main tab matching TinyFlow mobile: Ink+Lime hero bubble card, language card, setup/try-dictation & Last dictation.

import AppKit
import TinyFlowCore

@MainActor
final class GeneralViewController: SectionViewController, NSTextViewDelegate {
    private let openSection: (SettingsSection) -> Void

    private let heroSubtitle = UI.label("", size: 13, weight: .regular, color: TFColor.heroSubtitle)
    private let enableSwitch = TFSwitch(isOn: true, onHero: true)
    private let waveArt = TFWaveArtView()

    private let languageTitle = UI.label("", size: 18, weight: .semibold, color: TFColor.textPrimary)
    private let languageDetail = UI.note("")

    private let setupSection = UI.verticalStack(spacing: 10)
    private let micBadge = TFStepBadge()
    private let micAction = TFPillButton("Allow", style: .outline, height: 28, horizontalPadding: 13)
    private let axBadge = TFStepBadge()
    private let axAction = TFPillButton("Set up", style: .outline, height: 28, horizontalPadding: 13)
    private let packBadge = TFStepBadge()
    private let packAction = TFPillButton("Import", style: .outline, height: 28, horizontalPadding: 13)

    private let trySection = UI.verticalStack(spacing: 8)
    private let draftTextView = NSTextView()
    private let draftPlaceholder = UI.note("Click here and tap the bubble or press ⌃⌥Space")
    private let clearDraftButton = TFPillButton("Clear", style: .ghost, height: 26, horizontalPadding: 10)

    private let lastCard = TFCardView(hero: false, cornerRadius: 18)
    private let lastTextLabel = UI.label("", size: 13, weight: .regular, color: TFColor.textPrimary)
    private let copyButton = TFPillButton("Copy", style: .outline, height: 28, horizontalPadding: 12)
    private let dismissButton = TFPillButton("Dismiss", style: .ghost, height: 28, horizontalPadding: 10)

    init(model: AppModel, openSection: @escaping (SettingsSection) -> Void) {
        self.openSection = openSection
        super.init(model: model)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func buildUI() {
        let (scroll, stack) = UI.scrollableStackView(spacing: 14)
        view = scroll

        // 1. Dark charcoal hero card with Lime switch and dual-peak waveform (exact Android Main hero).
        let heroCard = TFCardView(hero: true, cornerRadius: 22)
        let heroText = UI.verticalStack(spacing: 2)
        let heroTitle = UI.label("Floating bubble", size: 18, weight: .semibold, color: TFColor.paper)
        UI.addFullWidth(heroTitle, to: heroText)
        UI.addFullWidth(heroSubtitle, to: heroText)
        enableSwitch.target = self
        enableSwitch.action = #selector(enableChanged)
        let heroTop = UI.leadingTrailingRow(leading: heroText, trailing: enableSwitch)

        let heroStack = UI.verticalStack(spacing: 4)
        heroCard.addSubview(heroStack)
        NSLayoutConstraint.activate([
            heroStack.leadingAnchor.constraint(equalTo: heroCard.leadingAnchor),
            heroStack.trailingAnchor.constraint(equalTo: heroCard.trailingAnchor),
            heroStack.topAnchor.constraint(equalTo: heroCard.topAnchor, constant: 16),
            heroStack.bottomAnchor.constraint(equalTo: heroCard.bottomAnchor, constant: -8),
        ])
        let paddedTop = NSView()
        paddedTop.translatesAutoresizingMaskIntoConstraints = false
        paddedTop.addSubview(heroTop)
        NSLayoutConstraint.activate([
            heroTop.leadingAnchor.constraint(equalTo: paddedTop.leadingAnchor, constant: 20),
            heroTop.trailingAnchor.constraint(equalTo: paddedTop.trailingAnchor, constant: -18),
            heroTop.topAnchor.constraint(equalTo: paddedTop.topAnchor),
            heroTop.bottomAnchor.constraint(equalTo: paddedTop.bottomAnchor),
        ])
        UI.addFullWidth(paddedTop, to: heroStack)
        UI.addFullWidth(waveArt, to: heroStack)
        waveArt.heightAnchor.constraint(equalToConstant: 64).isActive = true
        UI.addFullWidth(heroCard, to: stack)

        // 2. Dictation language card.
        let (langCard, langInner) = UI.card(cornerRadius: 18, padding: 16, spacing: 0)
        let langCol = UI.verticalStack(spacing: 2)
        UI.addFullWidth(UI.note("Dictation language"), to: langCol)
        UI.addFullWidth(languageTitle, to: langCol)
        UI.addFullWidth(languageDetail, to: langCol)
        let changeButton = TFPillButton("Change", style: .outline, height: 32, horizontalPadding: 16,
                                        target: self, action: #selector(openLanguages))
        UI.addFullWidth(UI.leadingTrailingRow(leading: langCol, trailing: changeButton), to: langInner)
        UI.addFullWidth(langCard, to: stack)

        // 3. Setup checklist card (shown when Microphone, Accessibility or pack is not yet ready).
        buildSetupSection()
        UI.addFullWidth(setupSection, to: stack)

        // 4. Inline Try dictation scratchpad (matches Android's Main draft box).
        buildTrySection()
        UI.addFullWidth(trySection, to: stack)

        // 5. Conditional Last dictation recovery card (hidden when empty).
        buildLastDictationCard()
        UI.addFullWidth(lastCard, to: stack)

        // 6. Footer.
        UI.addFullWidth(UI.spacer(4), to: stack)
        UI.addFullWidth(UI.hairline(), to: stack)
        UI.addFullWidth(
            UI.note("TinyFlow is open source · GPL-3.0-or-later\nTinyASR processes speech on this Mac. No recordings are saved or uploaded."),
            to: stack)
    }

    private func buildSetupSection() {
        UI.addFullWidth(UI.heading("Set up TinyFlow"), to: setupSection)
        UI.addFullWidth(UI.note("Allow microphone and accessibility access and import a language pack to dictate anywhere."), to: setupSection)

        let (card, inner) = UI.card(cornerRadius: 18, padding: 14, spacing: 10)
        micBadge.stepText = "1"
        micAction.target = self
        micAction.action = #selector(openPermissions)
        UI.addFullWidth(permissionRow(
            badge: micBadge, title: "Microphone",
            detail: "Audio stays in memory and opens only while recording.", button: micAction), to: inner)
        UI.addFullWidth(UI.hairline(), to: inner)

        axBadge.stepText = "2"
        axAction.target = self
        axAction.action = #selector(openPermissions)
        UI.addFullWidth(permissionRow(
            badge: axBadge, title: "Accessibility",
            detail: "Insert dictated text without reading surrounding screen content.", button: axAction), to: inner)
        UI.addFullWidth(UI.hairline(), to: inner)

        packBadge.stepText = "3"
        packAction.target = self
        packAction.action = #selector(openLanguages)
        UI.addFullWidth(permissionRow(
            badge: packBadge, title: "Language pack",
            detail: "Import a SHA-256 verified .tzf.gz pack from Hugging Face.", button: packAction), to: inner)
        UI.addFullWidth(card, to: setupSection)
    }

    private func permissionRow(badge: TFStepBadge, title: String, detail: String, button: TFPillButton) -> NSView {
        let left = UI.horizontalStack(spacing: 12)
        left.addArrangedSubview(badge)
        let col = UI.verticalStack(spacing: 2)
        UI.addFullWidth(UI.label(title, size: 13.5, weight: .semibold), to: col)
        UI.addFullWidth(UI.note(detail), to: col)
        left.addArrangedSubview(col)
        return UI.leadingTrailingRow(leading: left, trailing: button)
    }

    private func buildTrySection() {
        UI.addFullWidth(UI.heading("Try dictation"), to: trySection)
        UI.addFullWidth(
            UI.note("Hold the bubble to talk and release to insert. Tap once — or press ⌃⌥Space — for hands-free, then tap ✓ when done. In Auto-detect, click the caption language badge (EN ⇄) to flip mid-utterance."),
            to: trySection)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        draftTextView.isRichText = false
        draftTextView.allowsUndo = true
        draftTextView.drawsBackground = false
        draftTextView.font = NSFont.systemFont(ofSize: 14)
        draftTextView.textColor = TFColor.textPrimary
        draftTextView.insertionPointColor = TFColor.textPrimary
        draftTextView.textContainerInset = NSSize(width: 2, height: 2)
        draftTextView.autoresizingMask = [.width]
        draftTextView.isVerticallyResizable = true
        draftTextView.isHorizontallyResizable = false
        draftTextView.textContainer?.widthTracksTextView = true
        draftTextView.delegate = self
        scroll.documentView = draftTextView

        let fieldBox = UI.roundedFieldContainer(for: scroll, height: 96)
        fieldBox.addSubview(draftPlaceholder)
        NSLayoutConstraint.activate([
            draftPlaceholder.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: 17),
            draftPlaceholder.topAnchor.constraint(equalTo: fieldBox.topAnchor, constant: 11),
        ])
        UI.addFullWidth(fieldBox, to: trySection)

        let footerRow = UI.leadingTrailingRow(
            leading: UI.note("Drag the bubble anytime to move it; position is remembered across launches."),
            trailing: clearDraftButton)
        clearDraftButton.target = self
        clearDraftButton.action = #selector(clearDraft)
        clearDraftButton.isEnabled = false
        UI.addFullWidth(footerRow, to: trySection)
    }

    private func buildLastDictationCard() {
        let inner = UI.verticalStack(spacing: 8)
        lastCard.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: lastCard.leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: lastCard.trailingAnchor, constant: -16),
            inner.topAnchor.constraint(equalTo: lastCard.topAnchor, constant: 14),
            inner.bottomAnchor.constraint(equalTo: lastCard.bottomAnchor, constant: -14),
        ])

        let header = UI.horizontalStack(spacing: 8)
        header.addArrangedSubview(UI.sectionTitle("Last dictation"))
        header.addArrangedSubview(UI.flexSpacer())
        copyButton.target = self
        copyButton.action = #selector(copyLast)
        dismissButton.target = self
        dismissButton.action = #selector(dismissLast)
        header.addArrangedSubview(copyButton)
        header.addArrangedSubview(dismissButton)
        UI.addFullWidth(header, to: inner)

        lastTextLabel.maximumNumberOfLines = 4
        lastTextLabel.lineBreakMode = .byTruncatingTail
        UI.addFullWidth(lastTextLabel, to: inner)
        UI.addFullWidth(UI.note("Available in memory for two minutes if an app missed your text."), to: inner)
    }

    override func reload() {
        let prefs = model.preferences
        let enabled = prefs.enabled
        let language = prefs.selectedLanguage
        let auto = prefs.isAuto
        let autoLangs = prefs.autoLanguages()
        let packReady = prefs.isReady()
        let micGranted = MicrophonePermission.isAuthorized
        let axGranted = AccessibilityPermission.isGranted
        let allReady = micGranted && axGranted && packReady

        enableSwitch.isOn = enabled
        waveArt.active = enabled

        if enabled {
            let modeText = auto ? "Auto" : language.label
            heroSubtitle.stringValue = "On · \(modeText) · ⌃⌥Space"
        } else if allReady {
            heroSubtitle.stringValue = "Off · Ready to turn on"
        } else {
            heroSubtitle.stringValue = "Off · Finish setup below"
        }

        if auto {
            languageTitle.stringValue = "Auto-detect"
            let names = autoLangs.map(\.label).joined(separator: " · ")
            languageDetail.stringValue = names.isEmpty ? "No ready packs" : names
        } else {
            languageTitle.stringValue = language.label
            languageDetail.stringValue = packReady
                ? "\(language.code) · pack ready"
                : "\(language.model.name).gz not imported yet"
        }

        micBadge.granted = micGranted
        micAction.isHidden = micGranted
        axBadge.granted = axGranted
        axAction.isHidden = axGranted
        packBadge.granted = packReady
        packAction.isHidden = packReady
        setupSection.isHidden = allReady

        if let text = model.activeLastDictation() {
            lastCard.isHidden = false
            lastTextLabel.stringValue = text
        } else {
            lastCard.isHidden = true
        }
        updateDraftControls()
    }

    private func updateDraftControls() {
        let empty = draftTextView.string.isEmpty
        draftPlaceholder.isHidden = !empty
        clearDraftButton.isEnabled = !empty
    }

    func textDidChange(_ notification: Notification) {
        updateDraftControls()
    }

    @objc private func enableChanged() {
        model.preferences.enabled = enableSwitch.isOn
        model.notify()
    }

    @objc private func clearDraft() {
        draftTextView.string = ""
        updateDraftControls()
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
