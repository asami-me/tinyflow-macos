// SPDX-License-Identifier: GPL-3.0-or-later
// Floating non-activating bubble + two-line live caption with tappable Auto-detect language flip.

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
    var onTap: (() -> Void)?
    var isSwitchable: Bool = false {
        didSet {
            if isSwitchable != oldValue {
                resetCursorRects()
                needsDisplay = true
            }
        }
    }
    private var hovered = false {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isSwitchable }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.backgroundColor = TFColor.bubbleSurface.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = TFColor.bubbleEdge.cgColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.drawsBackground = false
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.cell?.wraps = true
        label.cell?.isScrollable = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isSwitchable {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if isSwitchable { hovered = true }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
    }

    override func mouseDown(with event: NSEvent) {
        guard isSwitchable else { return }
        onTap?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        layer?.borderColor = (isSwitchable && hovered)
            ? TFColor.lime.withAlphaComponent(0.75).cgColor
            : TFColor.bubbleEdge.cgColor
    }

    func setLive(preview: String, committedLength: Int, badge: String, switchable: Bool) {
        self.isSwitchable = switchable
        let badgeText: String
        if badge.isEmpty {
            badgeText = ""
        } else {
            badgeText = switchable ? "\(badge) ⇄" : badge
        }
        let regularFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        let boldFont = NSFont.systemFont(ofSize: 13, weight: .bold)

        let trimmed = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            label.alignment = .center
            let attributed = NSMutableAttributedString(
                string: badgeText,
                attributes: [.font: boldFont, .foregroundColor: TFColor.paper])
            if switchable, let range = badgeText.range(of: "⇄") {
                attributed.addAttribute(.foregroundColor, value: TFColor.lime, range: NSRange(range, in: badgeText))
            }
            label.attributedStringValue = attributed
            return
        }
        label.alignment = .natural

        let output = LiveCaption.tail(preview: preview, committedLength: committedLength, maxCharacters: 120)
        let prefix = badgeText.isEmpty ? "" : "\(badgeText) · "
        let full = prefix + output.text
        let attributed = NSMutableAttributedString(
            string: full,
            attributes: [.font: regularFont, .foregroundColor: TFColor.paper])

        if !badgeText.isEmpty {
            let badgeLen = badgeText.utf16.count
            attributed.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: badgeLen))
            if switchable, let arrowRange = badgeText.range(of: "⇄") {
                attributed.addAttribute(.foregroundColor, value: TFColor.lime, range: NSRange(arrowRange, in: badgeText))
            }
        }

        let prefixUTF16 = prefix.utf16.count
        let bodyUTF16 = output.text.utf16.count
        let committed = min(max(output.committedLength, 0), bodyUTF16)
        if committed < bodyUTF16 {
            attributed.addAttribute(
                .foregroundColor,
                value: TFColor.captionPartial,
                range: NSRange(location: prefixUTF16 + committed, length: bodyUTF16 - committed))
        }
        label.attributedStringValue = attributed
    }

    func setMessage(_ text: String, color: NSColor = TFColor.paper) {
        self.isSwitchable = false
        label.alignment = .natural
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.attributedStringValue = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color])
    }

    /// Compute exact compact or 2-line width/height matching Android's dynamic caption pill.
    func fittingSize(maxWidth: CGFloat = 360, badgeOnly: Bool) -> NSSize {
        let attr = label.attributedStringValue
        if badgeOnly {
            let textSize = attr.size()
            let w = min(maxWidth, max(74, ceil(textSize.width) + 28))
            return NSSize(width: w, height: 36)
        }
        let innerW = maxWidth - 28
        let rect = attr.boundingRect(
            with: NSSize(width: innerW, height: 42),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        let h = min(56, max(36, ceil(rect.height) + 18))
        return NSSize(width: maxWidth, height: h)
    }
}

@MainActor
final class BubbleController: NSObject, DictationControllerDelegate, BubbleViewDelegate {
    private static let idleSize = NSSize(width: 52, height: 52)
    private static let expandedSize = NSSize(width: 194, height: 52)
    private static let holdingSize = NSSize(width: 154, height: 52)
    private static let processingSize = NSSize(width: 154, height: 52)
    private static let maxCaptionWidth: CGFloat = 360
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
    private var isHolding = false
    private var previewText = ""
    private var committedLength = 0
    private var captionBadge = ""
    private var captionSwitchable = false
    private var smoothedLevel: Float = 0
    private var messageTimer: Timer?
    private var transientMessageActive = false
    private var anchorCenter = BubblePoint(x: 0, y: 0)
    private var captureTask: Task<Void, Never>?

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
            contentRect: NSRect(origin: .zero, size: NSSize(width: Self.maxCaptionWidth, height: 36)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        captionView = CaptionView(frame: NSRect(origin: .zero, size: NSSize(width: Self.maxCaptionWidth, height: 36)))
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
        captionPanel.hasShadow = true
        captionPanel.ignoresMouseEvents = true

        bubbleView.delegate = self
        bubbleView.autoresizingMask = [.width, .height]
        bubblePanel.contentView = bubbleView
        captionView.autoresizingMask = [.width, .height]
        captionView.onTap = { [weak self] in self?.switchLanguage() }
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
            if pendingFinalize == nil { beginDictation(holding: false) }
        case .listening:
            isHolding = false
            stopTargetMonitoring()
            dictation.finish()
        case .processing:
            break
        }
    }

    func cancelDictation() {
        captureTask?.cancel()
        captureTask = nil
        isHolding = false
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        dictation.cancel()
    }

    private func switchLanguage() {
        guard phase == .listening, !isHolding, captionSwitchable else { return }
        dictation.switchLanguage()
    }

    private func beginDictation(holding: Bool) {
        guard model.preferences.enabled else { return }
        guard pendingFinalize == nil, dictation.phase == .idle else { return }
        guard dictation.preflight() else { return }
        captureTask?.cancel()
        captureTask = nil
        isHolding = holding

        // Fast path: check immediate focus without spinning up a task when the target is already ready.
        let immediate = AccessibilityBridge.captureTarget(retries: 0)
        switch immediate {
        case .success(let target):
            startSession(with: target, holding: holding)
        case .failure(.noFocusedElement):
            // Non-blocking retry for browsers / Electron lazy AX tree activation.
            captureTask = Task { @MainActor [weak self] in
                let result = await AccessibilityBridge.captureTargetAsync(retries: 3)
                guard let self, !Task.isCancelled else { return }
                self.captureTask = nil
                guard self.dictation.phase == .idle, self.model.preferences.enabled else { return }
                switch result {
                case .success(let target):
                    self.startSession(with: target, holding: self.isHolding)
                case .failure(let error):
                    self.isHolding = false
                    self.log("dictation blocked: \(error.description)")
                    self.showTransientMessage(error.userMessage, color: TFColor.warning)
                }
            }
        case .failure(let error):
            isHolding = false
            log("dictation blocked: \(error.description)")
            showTransientMessage(error.userMessage, color: TFColor.warning)
        }
    }

    private func startSession(with target: CapturedTarget, holding: Bool) {
        guard dictation.start(holding: holding) else {
            isHolding = false
            return
        }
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
    }

    private func preferencesChanged() {
        refreshVisibility()
    }

    private func refreshVisibility() {
        if model.preferences.enabled {
            bubblePanel.orderFrontRegardless()
            if phase != .idle && (hasCaptionContent() || transientMessageActive) {
                captionPanel.orderFrontRegardless()
            }
        } else {
            if dictation.phase != .idle || targetSession.isActive || pendingFinalize != nil || captureTask != nil {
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
        isHolding = false
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        lastTarget = nil
        insertedBuffer.clear()
        dictation.cancel()
        showTransientMessage("Editor changed. Nothing inserted.", color: TFColor.warning)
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
            showTransientMessage("Insertion rejected — saved to Last dictation.", color: TFColor.warning)
        default:
            log("command rejected: \(reason)")
            showTransientMessage("Editor changed. Nothing inserted.", color: TFColor.warning)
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
                showTransientMessage("Insertion rejected — saved to Last dictation.", color: TFColor.warning)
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
                showTransientMessage("Could not complete the command.", color: TFColor.warning)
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
        updateCaptionPosition(size: captionPanel.frame.size)
    }

    private func updateCaptionPosition(size: NSSize) {
        let bubbleFrame = bubbleRect(bubblePanel.frame)
        let frame = BubblePlacement.captionFrame(
            bubbleFrame: bubbleFrame,
            size: BubbleSize(width: Double(size.width), height: Double(size.height)),
            screens: screenList())
        captionPanel.setFrame(nsRect(frame), display: true)
        captionView.frame = NSRect(origin: .zero, size: size)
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
        updateCaptionPosition(size: captionPanel.frame.size)
    }

    @objc private func screensChanged() {
        let size = bubblePanel.frame.size
        let frame = BubblePlacement.bubbleFrame(
            anchor: anchorCenter,
            size: BubbleSize(width: Double(size.width), height: Double(size.height)),
            screens: screenList())
        bubblePanel.setFrame(nsRect(frame), display: true)
        anchorCenter = BubblePoint(x: frame.midX, y: frame.midY)
        updateCaptionPosition(size: captionPanel.frame.size)
    }

    // MARK: Bubble visuals & caption

    private func hasCaptionContent() -> Bool {
        !previewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !captionBadge.isEmpty
    }

    private func captionCanSwitch() -> Bool {
        captionSwitchable && phase == .listening && !isHolding
    }

    private func updateBubbleVisual() {
        let viewState: BubbleViewState
        let targetSize: NSSize
        switch phase {
        case .idle:
            viewState = .idle
            targetSize = Self.idleSize
        case .listening:
            viewState = isHolding ? .holding : .recording
            targetSize = isHolding ? Self.holdingSize : Self.expandedSize
        case .processing:
            viewState = .processing
            targetSize = Self.processingSize
        }
        bubbleView.mode = viewState
        resizeBubble(to: targetSize)
        bubbleView.needsDisplay = true
        bubbleView.resetCursorRects()
    }

    private func updateCaption() {
        guard phase != .idle else { return }
        guard !transientMessageActive else { return }
        guard hasCaptionContent() else {
            captionPanel.ignoresMouseEvents = true
            captionPanel.orderOut(nil)
            return
        }
        let switchable = captionCanSwitch()
        captionPanel.ignoresMouseEvents = !switchable
        captionView.setLive(
            preview: previewText,
            committedLength: committedLength,
            badge: captionBadge,
            switchable: switchable)
        let badgeOnly = previewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let size = captionView.fittingSize(maxWidth: Self.maxCaptionWidth, badgeOnly: badgeOnly)
        updateCaptionPosition(size: size)
        captionPanel.orderFrontRegardless()
    }

    private func showTransientMessage(_ message: String, color: NSColor = TFColor.paper) {
        messageTimer?.invalidate()
        transientMessageActive = true
        captionPanel.ignoresMouseEvents = true
        captionView.setMessage(message, color: color)
        let size = captionView.fittingSize(maxWidth: Self.maxCaptionWidth, badgeOnly: false)
        updateCaptionPosition(size: size)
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
            captionPanel.ignoresMouseEvents = true
            captionPanel.orderOut(nil)
        } else {
            updateCaption()
        }
    }

    private func clearTransientAndHideCaption() {
        messageTimer?.invalidate()
        messageTimer = nil
        transientMessageActive = false
        captionPanel.ignoresMouseEvents = true
        captionPanel.orderOut(nil)
    }

    // MARK: DictationControllerDelegate

    func dictationDidChangePhase(_ controller: DictationController, phase: DictationPhase) {
        self.phase = phase
        if phase != .listening { stopTargetMonitoring() }
        updateBubbleVisual()
        if phase == .idle {
            isHolding = false
            previewText = ""
            committedLength = 0
            captionBadge = ""
            captionSwitchable = false
            smoothedLevel = 0
            bubbleView.level = 0
            captionPanel.ignoresMouseEvents = true
            if !transientMessageActive { captionPanel.orderOut(nil) }
        } else if phase == .listening {
            previewText = ""
            committedLength = 0
            captionBadge = ""
            captionSwitchable = false
            smoothedLevel = 0
            if transientMessageActive {
                messageTimer?.invalidate()
                messageTimer = nil
                transientMessageActive = false
            }
            captionPanel.ignoresMouseEvents = true
            captionPanel.orderOut(nil)
        } else if phase == .processing {
            updateCaption()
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

    func dictationDidChooseLanguage(_ controller: DictationController, language: Language, auto: Bool, switchable: Bool) {
        bubbleView.toolTip = "TinyFlow · \(language.label)"
        captionBadge = auto ? language.badge : ""
        captionSwitchable = switchable
        updateCaption()
    }

    func dictationDidFinish(_ controller: DictationController, text: String) {
        isHolding = false
        stopTargetMonitoring()
        guard let original = targetSession.target else {
            log("dictation finished without target")
            showTransientMessage("Editor changed. Nothing inserted.", color: TFColor.warning)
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
                showTransientMessage("Five-minute limit reached — saved to Last dictation.", color: TFColor.warning)
            default:
                log("recording limit: command skipped")
                showTransientMessage("Five-minute limit reached.", color: TFColor.warning)
            }
            return
        }
        beginFinalize(action: action)
    }

    func dictationDidFail(_ controller: DictationController, message: String) {
        isHolding = false
        stopTargetMonitoring()
        clearPendingFinalize()
        targetSession.cancel()
        showTransientMessage(message, color: TFColor.warning)
    }

    // MARK: BubbleViewDelegate

    func bubbleViewTapped(_ view: BubbleView) {
        guard model.preferences.enabled else { return }
        beginDictation(holding: false)
    }

    func bubbleViewHoldBegan(_ view: BubbleView) {
        guard model.preferences.enabled else { return }
        beginDictation(holding: true)
    }

    func bubbleViewHoldReleased(_ view: BubbleView) {
        if captureTask != nil {
            captureTask?.cancel()
            captureTask = nil
            isHolding = false
            return
        }
        if isHolding, dictation.phase == .listening {
            isHolding = false
            dictation.setHolding(false)
            stopTargetMonitoring()
            dictation.finish()
        } else {
            isHolding = false
        }
    }

    func bubbleViewCancelPressed(_ view: BubbleView) {
        cancelDictation()
    }

    func bubbleViewConfirmPressed(_ view: BubbleView) {
        if dictation.phase == .listening {
            isHolding = false
            stopTargetMonitoring()
            dictation.finish()
        }
    }

    func bubbleViewDragBegan(_ view: BubbleView) {
        if captureTask != nil || dictation.phase != .idle {
            cancelDictation()
        }
    }

    func bubbleViewDidMove(_ view: BubbleView) {
        updateCaptionPosition(size: captionPanel.frame.size)
    }

    func bubbleViewDragEnded(_ view: BubbleView) {
        saveBubbleOrigin()
    }
}
