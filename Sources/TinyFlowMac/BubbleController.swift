// SPDX-License-Identifier: GPL-3.0-or-later
// Floating non-activating bubble + two-line live caption, gestures, target guard, post-processing and commands.

import AppKit
import Foundation
import TinyFlowCore

private final class BubblePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CaptionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class CaptionView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.88).cgColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.drawsBackground = false
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byWordWrapping
        label.cell?.wraps = true
        label.cell?.isScrollable = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 38),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setTwoTone(preview: String, committedLength: Int) {
        let output = LiveCaption.tail(preview: preview, committedLength: committedLength, maxCharacters: 120)
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let attributed = NSMutableAttributedString(
            string: output.text,
            attributes: [.font: font, .foregroundColor: NSColor.white])
        let total = output.text.utf16.count
        let committed = min(max(output.committedLength, 0), total)
        if committed < total {
            attributed.addAttribute(
                .foregroundColor,
                value: NSColor(calibratedRed: 0.42, green: 0.93, blue: 0.95, alpha: 1),
                range: NSRange(location: committed, length: total - committed))
        }
        label.attributedStringValue = attributed
    }

    func setMessage(_ text: String, color: NSColor = .white) {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.attributedStringValue = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color])
    }
}

@MainActor
final class BubbleController: NSObject, DictationControllerDelegate, BubbleViewDelegate {
    private static let idleSize = NSSize(width: 54, height: 54)
    private static let expandedSize = NSSize(width: 168, height: 54)
    private static let captionSize = NSSize(width: 360, height: 54)
    private static let originXKey = "bubble.x"
    private static let originYKey = "bubble.y"
    private static let insertionRetryGrace: TimeInterval = 1.2
    private static let insertionRetryStep: TimeInterval = 0.08
    private static let targetMonitorInterval: TimeInterval = 0.12

    private struct PendingFinalize {
        let action: VoiceAction
        let deadline: TimeInterval
    }

    private let model: AppModel
    private let dictation: DictationController
    private let log: (String) -> Void
    private let bubblePanel: BubblePanel
    private let bubbleView: BubbleView
    private let captionPanel: CaptionPanel
    private let captionView: CaptionView

    private var phase: DictationPhase = .idle
    private var previewText = ""
    private var committedLength = 0
    private var pressStartedSession = false
    private var smoothedLevel: Float = 0
    private var messageTimer: Timer?
    private var transientMessageActive = false
    private var anchorCenter = BubblePoint(x: 0, y: 0)

    private let targetSession = TargetSession()
    private var lastTarget: CapturedTarget?
    private var insertedBuffer = InsertedBuffer()
    private var targetMonitorTimer: Timer?
    private var finalizeTimer: Timer?
    private var pendingFinalize: PendingFinalize?

    init(model: AppModel, log: @escaping (String) -> Void) {
        self.model = model
        self.dictation = model.dictationController
        self.log = log
        bubblePanel = BubblePanel(
            contentRect: NSRect(origin: .zero, size: Self.idleSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        bubbleView = BubbleView(frame: NSRect(origin: .zero, size: Self.idleSize))
        captionPanel = CaptionPanel(
            contentRect: NSRect(origin: .zero, size: Self.captionSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        captionView = CaptionView(frame: NSRect(origin: .zero, size: Self.captionSize))
        super.init()

        for panel in [bubblePanel, captionPanel] {
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.becomesKeyOnlyIfNeeded = true
        }
        bubblePanel.hasShadow = true
        bubblePanel.ignoresMouseEvents = false
        captionPanel.hasShadow = false
        captionPanel.ignoresMouseEvents = true

        bubbleView.delegate = self
        bubbleView.autoresizingMask = [.width, .height]
        bubblePanel.contentView = bubbleView
        captionView.autoresizingMask = [.width, .height]
        captionPanel.contentView = captionView

        dictation.delegate = self
        placeInitialBubble()
        _ = model.observe { [weak self] in self?.preferencesChanged() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshVisibility()
    }

    // MARK: Public actions

    func toggleHandsFree() {
        guard model.preferences.enabled else { return }
        switch dictation.phase {
        case .idle:
            if pendingFinalize == nil { _ = beginDictation() }
        case .listening:
            stopTargetMonitoring()
            dictation.finish()
        case .processing:
            break
        }
    }

    func cancelDictation() {
        pressStartedSession = false
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        dictation.cancel()
    }

    @discardableResult
    private func beginDictation() -> Bool {
        guard model.preferences.enabled else { return false }
        guard pendingFinalize == nil else { return false }
        guard dictation.preflight() else { return false }
        switch AccessibilityBridge.captureTarget(retries: 3) {
        case .failure(let error):
            log("dictation blocked: \(error.description)")
            showTransientMessage(error.userMessage, color: warningColor())
            return false
        case .success(let target):
            guard dictation.start() else { return false }
            if let last = lastTarget, !last.matches(target) {
                insertedBuffer.clear()
            }
            lastTarget = target
            targetSession.begin(target)
            startTargetMonitoring()
            if model.activeLastDictation() != nil {
                model.clearLastDictation()
            }
            log("target captured \(target.description)")
            return true
        }
    }

    private func preferencesChanged() {
        refreshVisibility()
    }

    private func refreshVisibility() {
        if model.preferences.enabled {
            bubblePanel.orderFrontRegardless()
            if phase != .idle {
                captionPanel.orderFrontRegardless()
            }
        } else {
            if dictation.phase != .idle || targetSession.isActive || pendingFinalize != nil {
                cancelDictation()
            }
            bubblePanel.orderOut(nil)
            captionPanel.orderOut(nil)
        }
    }

    // MARK: Target guard

    private func startTargetMonitoring() {
        stopTargetMonitoring()
        let timer = Timer(timeInterval: Self.targetMonitorInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.validateTargetWhileListening() }
        }
        RunLoop.main.add(timer, forMode: .common)
        targetMonitorTimer = timer
    }

    private func stopTargetMonitoring() {
        targetMonitorTimer?.invalidate()
        targetMonitorTimer = nil
    }

    private func validateTargetWhileListening() {
        guard dictation.phase == .listening, targetSession.isActive, let original = targetSession.target else { return }
        switch AccessibilityBridge.captureTarget() {
        case .success(let current) where original.matches(current):
            return
        case .success(let current):
            abortForEditorChange("editor changed (\(original.description) -> \(current.description))")
        case .failure(let error):
            abortForEditorChange("target lost (\(error.description))")
        }
    }

    private func abortForEditorChange(_ reason: String) {
        log("target guard: \(reason)")
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        lastTarget = nil
        insertedBuffer.clear()
        dictation.cancel()
        showTransientMessage("Editor changed. Nothing inserted.", color: warningColor())
    }

    private func clearPendingFinalize() {
        finalizeTimer?.invalidate()
        finalizeTimer = nil
        pendingFinalize = nil
    }

    private func beginFinalize(action: VoiceAction) {
        clearPendingFinalize()
        pendingFinalize = PendingFinalize(
            action: action,
            deadline: ProcessInfo.processInfo.systemUptime + Self.insertionRetryGrace)
        attemptFinalize()
    }

    private func scheduleFinalizeRetry() {
        guard pendingFinalize != nil else { return }
        finalizeTimer?.invalidate()
        let timer = Timer(timeInterval: Self.insertionRetryStep, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.attemptFinalize() }
        }
        RunLoop.main.add(timer, forMode: .common)
        finalizeTimer = timer
    }

    private func attemptFinalize() {
        guard let pending = pendingFinalize, let original = targetSession.target else { return }
        switch AccessibilityBridge.captureTarget() {
        case .failure(.noFocusedElement):
            if ProcessInfo.processInfo.systemUptime < pending.deadline {
                scheduleFinalizeRetry()
            } else {
                rejectFinalize(pending, reason: "no focused accessibility element")
            }
        case .failure(let error):
            rejectFinalize(pending, reason: error.description)
        case .success(let current):
            guard original.matches(current) else {
                rejectFinalize(pending, reason: "editor changed")
                return
            }
            clearPendingFinalize()
            targetSession.consume()
            lastTarget = current
            execute(pending.action, target: current)
        }
    }

    private func rejectFinalize(_ pending: PendingFinalize, reason: String) {
        clearPendingFinalize()
        targetSession.cancel()
        lastTarget = nil
        insertedBuffer.clear()
        switch pending.action {
        case .text(let value):
            model.setLastDictation(value)
            log("insert rejected: \(reason); saved \(value.count) chars to Last dictation")
            showTransientMessage("Insertion rejected — saved to Last dictation.", color: warningColor())
        default:
            log("command rejected: \(reason)")
            showTransientMessage("Editor changed. Nothing inserted.", color: warningColor())
        }
    }

    private func execute(_ action: VoiceAction, target: CapturedTarget) {
        switch action {
        case .text(let value):
            let prefix = insertedBuffer.spacingBefore(value)
            let full = prefix + value
            let outcome = Inserter.insert(full, into: target)
            if let method = outcome.method {
                insertedBuffer.track(full)
                lastTarget = target
                clearTransientAndHideCaption()
                log("inserted via \(method.rawValue) \(describe(action)) prefix=\(prefix.count)")
            } else {
                let reason = outcome.rejectedReason ?? "unknown"
                model.setLastDictation(value)
                log("insert rejected: \(reason); saved \(value.count) chars to Last dictation")
                showTransientMessage("Insertion rejected — saved to Last dictation.", color: warningColor())
            }
        case .undoLast, .deleteWord, .backspace, .clearField, .selectAll, .copy, .cut, .paste, .enter:
            switch CommandExecutor.run(action, tracker: &insertedBuffer) {
            case .done:
                clearTransientAndHideCaption()
                log("command \(describe(action)) executed")
            case .nothingToDelete:
                log("command \(describe(action)): nothing to delete")
                showTransientMessage("Nothing to delete.")
            case .failed:
                log("command \(describe(action)) failed")
                showTransientMessage("Could not complete the command.", color: warningColor())
            }
        }
    }

    private func describe(_ action: VoiceAction) -> String {
        switch action {
        case .text(let value): return "text(chars=\(value.count))"
        case .undoLast: return "undoLast"
        case .deleteWord: return "deleteWord"
        case .backspace: return "backspace"
        case .clearField: return "clearField"
        case .selectAll: return "selectAll"
        case .copy: return "copy"
        case .cut: return "cut"
        case .paste: return "paste"
        case .enter: return "enter"
        }
    }

    private func warningColor() -> NSColor {
        NSColor(calibratedRed: 1, green: 0.78, blue: 0.45, alpha: 1)
    }

    // MARK: Placement and sizing

    private func screenList() -> [BubbleScreen] {
        NSScreen.screens.map { screen in
            BubbleScreen(frame: bubbleRect(screen.frame), visibleFrame: bubbleRect(screen.visibleFrame))
        }
    }

    private func bubbleRect(_ rect: NSRect) -> BubbleRect {
        BubbleRect(x: Double(rect.origin.x), y: Double(rect.origin.y),
                   width: Double(rect.width), height: Double(rect.height))
    }

    private func nsRect(_ rect: BubbleRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private func placeInitialBubble() {
        let defaults = UserDefaults.standard
        let screens = screenList()
        let primary = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultIdle = NSRect(
            x: primary.maxX - Self.idleSize.width - 24, y: primary.minY + 24,
            width: Self.idleSize.width, height: Self.idleSize.height)
        var anchor = BubblePoint(x: Double(defaultIdle.midX), y: Double(defaultIdle.midY))
        if defaults.object(forKey: Self.originXKey) != nil, defaults.object(forKey: Self.originYKey) != nil {
            anchor = BubblePoint(
                x: defaults.double(forKey: Self.originXKey) + Double(Self.idleSize.width) / 2,
                y: defaults.double(forKey: Self.originYKey) + Double(Self.idleSize.height) / 2)
        }
        let idleSize = BubbleSize(width: Double(Self.idleSize.width), height: Double(Self.idleSize.height))
        let frame = BubblePlacement.bubbleFrame(anchor: anchor, size: idleSize, screens: screens)
        bubblePanel.setFrame(nsRect(frame), display: false)
        bubbleView.frame = NSRect(origin: .zero, size: Self.idleSize)
        anchorCenter = BubblePoint(x: frame.midX, y: frame.midY)
    }

    private func resizeBubble(to size: NSSize) {
        guard bubblePanel.frame.size != size else { return }
        let frame = BubblePlacement.bubbleFrame(
            anchor: anchorCenter,
            size: BubbleSize(width: Double(size.width), height: Double(size.height)),
            screens: screenList())
        bubblePanel.setFrame(nsRect(frame), display: true)
        bubbleView.frame = NSRect(origin: .zero, size: size)
        updateCaptionPosition()
    }

    private func updateCaptionPosition() {
        let bubbleFrame = bubbleRect(bubblePanel.frame)
        let frame = BubblePlacement.captionFrame(
            bubbleFrame: bubbleFrame,
            size: BubbleSize(width: Double(Self.captionSize.width), height: Double(Self.captionSize.height)),
            screens: screenList())
        captionPanel.setFrame(nsRect(frame), display: true)
    }

    private func saveBubbleOrigin() {
        let frameSize = bubblePanel.frame.size
        let center = BubblePoint(
            x: Double(bubblePanel.frame.midX),
            y: Double(bubblePanel.frame.midY))
        let clamped = BubblePlacement.bubbleFrame(
            anchor: center,
            size: BubbleSize(width: Double(frameSize.width), height: Double(frameSize.height)),
            screens: screenList())
        bubblePanel.setFrame(nsRect(clamped), display: true)
        anchorCenter = BubblePoint(x: clamped.midX, y: clamped.midY)
        let idleX = anchorCenter.x - Double(Self.idleSize.width) / 2
        let idleY = anchorCenter.y - Double(Self.idleSize.height) / 2
        UserDefaults.standard.set(idleX, forKey: Self.originXKey)
        UserDefaults.standard.set(idleY, forKey: Self.originYKey)
        updateCaptionPosition()
    }

    @objc private func screensChanged() {
        let size = bubblePanel.frame.size
        let frame = BubblePlacement.bubbleFrame(
            anchor: anchorCenter,
            size: BubbleSize(width: Double(size.width), height: Double(size.height)),
            screens: screenList())
        bubblePanel.setFrame(nsRect(frame), display: true)
        anchorCenter = BubblePoint(x: frame.midX, y: frame.midY)
        updateCaptionPosition()
    }

    // MARK: Bubble visuals

    private func updateBubbleVisual() {
        let viewState: BubbleViewState
        switch phase {
        case .idle: viewState = .idle
        case .listening: viewState = .recording
        case .processing: viewState = .processing
        }
        bubbleView.mode = viewState
        resizeBubble(to: viewState == .idle ? Self.idleSize : Self.expandedSize)
        bubbleView.needsDisplay = true
        bubbleView.resetCursorRects()
    }

    private func updateCaption() {
        guard phase != .idle else { return }
        guard !transientMessageActive else { return }
        guard !previewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            captionPanel.orderOut(nil)
            return
        }
        captionView.setTwoTone(preview: previewText, committedLength: committedLength)
        updateCaptionPosition()
        captionPanel.orderFrontRegardless()
    }

    private func showTransientMessage(_ message: String, color: NSColor = .white) {
        messageTimer?.invalidate()
        transientMessageActive = true
        captionView.setMessage(message, color: color)
        updateCaptionPosition()
        captionPanel.orderFrontRegardless()
        let timer = Timer(timeInterval: 3.4, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hideTransientMessage() }
        }
        RunLoop.main.add(timer, forMode: .common)
        messageTimer = timer
    }

    private func hideTransientMessage() {
        messageTimer?.invalidate()
        messageTimer = nil
        transientMessageActive = false
        if phase == .idle {
            captionPanel.orderOut(nil)
        } else {
            updateCaption()
        }
    }

    private func clearTransientAndHideCaption() {
        messageTimer?.invalidate()
        messageTimer = nil
        transientMessageActive = false
        captionPanel.orderOut(nil)
    }

    // MARK: DictationControllerDelegate

    func dictationDidChangePhase(_ controller: DictationController, phase: DictationPhase) {
        self.phase = phase
        if phase != .listening { stopTargetMonitoring() }
        updateBubbleVisual()
        if phase == .idle {
            previewText = ""
            committedLength = 0
            smoothedLevel = 0
            bubbleView.level = 0
            if !transientMessageActive { captionPanel.orderOut(nil) }
        } else if phase == .listening {
            previewText = ""
            committedLength = 0
            smoothedLevel = 0
            if transientMessageActive {
                messageTimer?.invalidate()
                messageTimer = nil
                transientMessageActive = false
            }
            captionPanel.orderOut(nil)
        }
    }

    func dictationDidUpdatePartial(_ controller: DictationController, preview: String, committedLength: Int) {
        previewText = preview
        self.committedLength = committedLength
        updateCaption()
    }

    func dictationDidUpdateLevel(_ controller: DictationController, level: Float) {
        smoothedLevel = max(level, smoothedLevel * 0.72)
        if smoothedLevel < 0.01 { smoothedLevel = 0 }
        bubbleView.level = smoothedLevel
    }

    func dictationDidChooseLanguage(_ controller: DictationController, language: Language, auto: Bool) {
        bubbleView.toolTip = "TinyFlow · \(language.label)"
    }

    func dictationDidFinish(_ controller: DictationController, text: String) {
        pressStartedSession = false
        stopTargetMonitoring()
        guard let original = targetSession.target else {
            log("dictation finished without target")
            showTransientMessage("Editor changed. Nothing inserted.", color: warningColor())
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            targetSession.cancel()
            clearPendingFinalize()
            showTransientMessage("No speech detected")
            return
        }
        let terminal = model.preferences.terminalMode
            || Utterance.isTerminalBundle(original.bundleIdentifier)
        let fillers = model.preferences.removeFillers
            && Utterance.supportsFillerRemoval(languageCode: controller.activeLanguage?.code)
        let rules = ReplacementRule.parse(model.preferences.replacementRules)
        guard let action = Utterance.process(
            raw: trimmed,
            commands: model.preferences.commandsEnabled,
            replacements: rules,
            terminal: terminal,
            fillers: fillers
        ) else {
            targetSession.cancel()
            clearPendingFinalize()
            log("dictation produced no insertable text")
            showTransientMessage("No speech detected")
            return
        }
        log("processed \(describe(action)) terminal=\(terminal) fillers=\(fillers)")
        if controller.lastFinishWasLimit {
            targetSession.cancel()
            clearPendingFinalize()
            switch action {
            case .text(let value):
                model.setLastDictation(value)
                log("recording limit: saved \(value.count) chars to Last dictation")
                showTransientMessage("Five-minute limit reached — saved to Last dictation.", color: warningColor())
            default:
                log("recording limit: command skipped")
                showTransientMessage("Five-minute limit reached.", color: warningColor())
            }
            return
        }
        beginFinalize(action: action)
    }

    func dictationDidFail(_ controller: DictationController, message: String) {
        pressStartedSession = false
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        showTransientMessage(message, color: warningColor())
    }

    // MARK: BubbleViewDelegate

    func bubbleViewPressBegan(_ view: BubbleView) {
        guard model.preferences.enabled else { return }
        pressStartedSession = beginDictation()
    }

    func bubbleViewTapReleased(_ view: BubbleView) {
        // A quick tap keeps the current recording open hands-free; ✓/✕ or the hotkey finishes/cancels.
        pressStartedSession = false
    }

    func bubbleViewHoldReleased(_ view: BubbleView) {
        if pressStartedSession, dictation.phase == .listening {
            stopTargetMonitoring()
            dictation.finish()
        }
        pressStartedSession = false
    }

    func bubbleViewCancelPressed(_ view: BubbleView) {
        cancelDictation()
    }

    func bubbleViewConfirmPressed(_ view: BubbleView) {
        if dictation.phase == .listening {
            stopTargetMonitoring()
            dictation.finish()
        }
    }

    func bubbleViewDragBegan(_ view: BubbleView) {
        if pressStartedSession || dictation.phase != .idle {
            pressStartedSession = false
            cancelDictation()
        }
    }

    func bubbleViewDidMove(_ view: BubbleView) {
        updateCaptionPosition()
    }

    func bubbleViewDragEnded(_ view: BubbleView) {
        saveBubbleOrigin()
    }
}
