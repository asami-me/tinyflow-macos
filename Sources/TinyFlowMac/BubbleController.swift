// SPDX-License-Identifier: GPL-3.0-or-later
// Floating non-activating bubble + two-line live caption, gestures, insertion and Last dictation handling.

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
    private var anchorCenter: NSPoint = .zero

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
        refreshVisibility()
    }

    // MARK: Public actions

    func toggleHandsFree() {
        guard model.preferences.enabled else { return }
        switch dictation.phase {
        case .idle:
            _ = dictation.start()
        case .listening:
            dictation.finish()
        case .processing:
            break
        }
    }

    func cancelDictation() {
        pressStartedSession = false
        dictation.cancel()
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
            if dictation.phase != .idle { dictation.cancel() }
            bubblePanel.orderOut(nil)
            captionPanel.orderOut(nil)
        }
    }

    // MARK: Placement and sizing

    private func placeInitialBubble() {
        let defaults = UserDefaults.standard
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin: NSPoint
        if defaults.object(forKey: Self.originXKey) != nil, defaults.object(forKey: Self.originYKey) != nil {
            origin = NSPoint(x: defaults.double(forKey: Self.originXKey), y: defaults.double(forKey: Self.originYKey))
            if !NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: 20, dy: 20).contains(origin) }) {
                origin = NSPoint(x: screen.maxX - Self.idleSize.width - 24, y: screen.minY + 24)
            }
        } else {
            origin = NSPoint(x: screen.maxX - Self.idleSize.width - 24, y: screen.minY + 24)
        }
        let idleFrame = NSRect(origin: origin, size: Self.idleSize)
        bubblePanel.setFrame(idleFrame, display: false)
        bubbleView.frame = NSRect(origin: .zero, size: Self.idleSize)
        anchorCenter = NSPoint(x: idleFrame.midX, y: idleFrame.midY)
    }

    private func resizeBubble(to size: NSSize) {
        guard bubblePanel.frame.size != size else { return }
        var newFrame = NSRect(
            x: anchorCenter.x - size.width / 2, y: anchorCenter.y - size.height / 2,
            width: size.width, height: size.height)
        if let screen = screen(for: newFrame) {
            newFrame = clamp(newFrame, to: screen.visibleFrame)
        }
        bubblePanel.setFrame(newFrame, display: true)
        bubbleView.frame = NSRect(origin: .zero, size: size)
        updateCaptionPosition()
    }

    private func screen(for rect: NSRect) -> NSScreen? {
        let point = NSPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }

    private func clamp(_ frame: NSRect, to visible: NSRect) -> NSRect {
        var result = frame
        result.origin.x = min(max(result.origin.x, visible.minX + 4), visible.maxX - result.width - 4)
        result.origin.y = min(max(result.origin.y, visible.minY + 4), visible.maxY - result.height - 4)
        return result
    }

    private func updateCaptionPosition() {
        let bubbleFrame = bubblePanel.frame
        let visible = screen(for: bubbleFrame)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Self.captionSize
        var x = bubbleFrame.midX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        var y = bubbleFrame.maxY + 10
        if y + size.height > visible.maxY - 8 {
            y = bubbleFrame.minY - size.height - 10
        }
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        captionPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func saveBubbleOrigin() {
        var frame = bubblePanel.frame
        if let screen = screen(for: frame) {
            frame = clamp(frame, to: screen.visibleFrame)
            bubblePanel.setFrame(frame, display: true)
        }
        anchorCenter = NSPoint(x: frame.midX, y: frame.midY)
        let idleOrigin = NSPoint(
            x: anchorCenter.x - Self.idleSize.width / 2,
            y: anchorCenter.y - Self.idleSize.height / 2)
        UserDefaults.standard.set(Double(idleOrigin.x), forKey: Self.originXKey)
        UserDefaults.standard.set(Double(idleOrigin.y), forKey: Self.originYKey)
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

    // MARK: DictationControllerDelegate

    func dictationDidChangePhase(_ controller: DictationController, phase: DictationPhase) {
        self.phase = phase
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
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showTransientMessage("No speech detected")
            return
        }
        let outcome = Inserter.insert(trimmed)
        if let method = outcome.method {
            let note = outcome.rejectedReason.map { " (\($0))" } ?? ""
            log("inserted via \(method.rawValue) chars=\(trimmed.count)\(note)")
            captionPanel.orderOut(nil)
        } else {
            let reason = outcome.rejectedReason ?? "unknown"
            model.setLastDictation(trimmed)
            log("insert rejected: \(reason); saved to Last dictation")
            showTransientMessage("Insertion rejected — saved to Last dictation.", color: NSColor(calibratedRed: 1, green: 0.82, blue: 0.45, alpha: 1))
        }
    }

    func dictationDidFail(_ controller: DictationController, message: String) {
        pressStartedSession = false
        showTransientMessage(message, color: NSColor(calibratedRed: 1, green: 0.78, blue: 0.45, alpha: 1))
    }

    // MARK: BubbleViewDelegate

    func bubbleViewPressBegan(_ view: BubbleView) {
        guard model.preferences.enabled else { return }
        pressStartedSession = dictation.start()
    }

    func bubbleViewTapReleased(_ view: BubbleView) {
        // A quick tap keeps the current recording open hands-free; ✓/✕ or the hotkey finishes/cancels.
        pressStartedSession = false
    }

    func bubbleViewHoldReleased(_ view: BubbleView) {
        if pressStartedSession, dictation.phase == .listening {
            dictation.finish()
        }
        pressStartedSession = false
    }

    func bubbleViewCancelPressed(_ view: BubbleView) {
        pressStartedSession = false
        dictation.cancel()
    }

    func bubbleViewConfirmPressed(_ view: BubbleView) {
        if dictation.phase == .listening {
            dictation.finish()
        }
    }

    func bubbleViewDragBegan(_ view: BubbleView) {
        if pressStartedSession || dictation.phase != .idle {
            pressStartedSession = false
            dictation.cancel()
        }
    }

    func bubbleViewDidMove(_ view: BubbleView) {
        updateCaptionPosition()
    }

    func bubbleViewDragEnded(_ view: BubbleView) {
        saveBubbleOrigin()
        if let screen = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: 20, dy: 20).contains(bubblePanel.frame.origin) }) {
            _ = screen
        }
    }
}
