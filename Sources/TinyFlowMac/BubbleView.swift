// SPDX-License-Identifier: GPL-3.0-or-later
// Custom non-activating bubble surface: idle circle and expanded recording pill (✕ / level bars / ✓).

import AppKit
import Foundation

enum BubbleViewState: Equatable {
    case idle
    case recording
    case processing
}

@MainActor
protocol BubbleViewDelegate: AnyObject {
    func bubbleViewPressBegan(_ view: BubbleView)
    func bubbleViewTapReleased(_ view: BubbleView)
    func bubbleViewHoldReleased(_ view: BubbleView)
    func bubbleViewCancelPressed(_ view: BubbleView)
    func bubbleViewConfirmPressed(_ view: BubbleView)
    func bubbleViewDragBegan(_ view: BubbleView)
    func bubbleViewDidMove(_ view: BubbleView)
    func bubbleViewDragEnded(_ view: BubbleView)
}

@MainActor
final class BubbleView: NSView {
    weak var delegate: BubbleViewDelegate?

    var mode: BubbleViewState = .idle {
        didSet {
            guard mode != oldValue else { return }
            updateSpinner()
            needsDisplay = true
        }
    }

    var level: Float = 0 {
        didSet { if mode == .recording { needsDisplay = true } }
    }

    private enum Tracking {
        case none
        case idlePress
        case expandedDrag
        case cancelButton
        case confirmButton
    }

    private var tracking: Tracking = .none
    private var pressStartedAt: TimeInterval = 0
    private var pressEventTime: TimeInterval = 0
    private var mouseDownPoint: NSPoint = .zero
    private var lastScreenPoint: NSPoint = .zero
    private var isDragging = false
    private let spinner = NSProgressIndicator()

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.appearance = NSAppearance(named: .darkAqua)
        spinner.isHidden = true
        addSubview(spinner)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var cancelRect: NSRect {
        NSRect(x: 9, y: 9, width: 36, height: 36)
    }

    private var confirmRect: NSRect {
        NSRect(x: bounds.width - 45, y: 9, width: 36, height: 36)
    }

    private func updateSpinner() {
        if mode == .processing {
            spinner.frame = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
            spinner.isHidden = false
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
            spinner.isHidden = true
        }
    }

    override func layout() {
        super.layout()
        if mode == .processing {
            spinner.frame = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard mode != .idle else { return }
        addCursorRect(cancelRect, cursor: .pointingHand)
        if mode == .recording {
            addCursorRect(confirmRect, cursor: .pointingHand)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let shape = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor(calibratedWhite: 0.10, alpha: 0.90).setFill()
        shape.fill()
        NSColor(calibratedWhite: 1, alpha: 0.24).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        if mode == .idle {
            drawWaveform(in: bounds, level: nil)
            return
        }

        drawCancelButton(highlighted: tracking == .cancelButton)
        if mode == .recording {
            drawConfirmButton(highlighted: tracking == .confirmButton)
            let left = cancelRect.maxX + 10
            let right = confirmRect.minX - 10
            let region = NSRect(x: left, y: 8, width: max(0, right - left), height: bounds.height - 16)
            drawWaveform(in: region, level: CGFloat(level))
        }
    }

    private func drawWaveform(in rect: NSRect, level: CGFloat?) {
        let factors: [CGFloat] = [0.34, 0.62, 0.92, 0.62, 0.34]
        let barWidth: CGFloat = rect.width > 80 ? 4 : 3.4
        let gap: CGFloat = rect.width > 80 ? 5.5 : 4.4
        let total = CGFloat(factors.count) * barWidth + CGFloat(factors.count - 1) * gap
        let startX = rect.midX - total / 2
        let maxHeight = rect.height * (rect.width > 80 ? 0.78 : 0.42)
        for (index, factor) in factors.enumerated() {
            let amplitude: CGFloat
            if let level {
                // Keep bars visible as quiet dots/bars while recording; react to voice level.
                let boosted = min(1, max(0.14, level * 1.6))
                let centred = factor * boosted
                amplitude = max(3, maxHeight * centred * 0.75)
            } else {
                amplitude = maxHeight * factor
            }
            let x = startX + CGFloat(index) * (barWidth + gap)
            let barRect = NSRect(x: x, y: rect.midY - amplitude / 2, width: barWidth, height: amplitude)
            NSColor.white.withAlphaComponent(0.95).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
        }
    }

    private func drawCancelButton(highlighted: Bool) {
        let circle = NSBezierPath(ovalIn: cancelRect)
        NSColor(calibratedWhite: 1, alpha: highlighted ? 0.26 : 0.12).setFill()
        circle.fill()
        let inset: CGFloat = 11.5
        let xRect = cancelRect.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: xRect.minX, y: xRect.minY))
        path.line(to: NSPoint(x: xRect.maxX, y: xRect.maxY))
        path.move(to: NSPoint(x: xRect.minX, y: xRect.maxY))
        path.line(to: NSPoint(x: xRect.maxX, y: xRect.minY))
        NSColor.white.withAlphaComponent(0.95).setStroke()
        path.lineWidth = 2
        path.lineCapStyle = .round
        path.stroke()
    }

    private func drawConfirmButton(highlighted: Bool) {
        let circle = NSBezierPath(ovalIn: confirmRect)
        let color = NSColor(calibratedRed: 0.10, green: 0.64, blue: 0.58, alpha: highlighted ? 1.0 : 0.88)
        color.setFill()
        circle.fill()
        let check = NSBezierPath()
        let box = confirmRect.insetBy(dx: 11.5, dy: 12.5)
        check.move(to: NSPoint(x: box.minX, y: box.midY - 1))
        check.line(to: NSPoint(x: box.minX + box.width * 0.36, y: box.minY))
        check.line(to: NSPoint(x: box.maxX, y: box.maxY))
        NSColor.white.setStroke()
        check.lineWidth = 2.2
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.stroke()
    }

    // MARK: Mouse tracking

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch mode {
        case .idle:
            tracking = .idlePress
            pressStartedAt = ProcessInfo.processInfo.systemUptime
            pressEventTime = event.timestamp
            mouseDownPoint = point
            lastScreenPoint = NSEvent.mouseLocation
            isDragging = false
            delegate?.bubbleViewPressBegan(self)
        case .recording:
            if cancelRect.contains(point) {
                tracking = .cancelButton
                needsDisplay = true
            } else if confirmRect.contains(point) {
                tracking = .confirmButton
                needsDisplay = true
            } else {
                tracking = .expandedDrag
                lastScreenPoint = NSEvent.mouseLocation
            }
        case .processing:
            if cancelRect.contains(point) {
                tracking = .cancelButton
                needsDisplay = true
            } else {
                tracking = .expandedDrag
                lastScreenPoint = NSEvent.mouseLocation
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        switch tracking {
        case .idlePress:
            let point = convert(event.locationInWindow, from: nil)
            if !isDragging && hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) > 6 {
                isDragging = true
                delegate?.bubbleViewDragBegan(self)
            }
            if isDragging { moveWindowToMouse() }
        case .expandedDrag:
            moveWindowToMouse()
        default:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let current = tracking
        tracking = .none
        needsDisplay = true
        let point = convert(event.locationInWindow, from: nil)
        switch current {
        case .idlePress:
            if isDragging {
                isDragging = false
                delegate?.bubbleViewDragEnded(self)
            } else {
                let held = event.timestamp - pressEventTime
                if held >= 0.17 {
                    delegate?.bubbleViewHoldReleased(self)
                } else {
                    delegate?.bubbleViewTapReleased(self)
                }
            }
        case .cancelButton:
            if cancelRect.contains(point) { delegate?.bubbleViewCancelPressed(self) }
        case .confirmButton:
            if confirmRect.contains(point) { delegate?.bubbleViewConfirmPressed(self) }
        case .expandedDrag:
            delegate?.bubbleViewDragEnded(self)
        case .none:
            break
        }
    }

    private func moveWindowToMouse() {
        let screenPoint = NSEvent.mouseLocation
        let dx = screenPoint.x - lastScreenPoint.x
        let dy = screenPoint.y - lastScreenPoint.y
        lastScreenPoint = screenPoint
        guard let window, dx != 0 || dy != 0 else { return }
        var origin = window.frame.origin
        origin.x += dx
        origin.y += dy
        window.setFrameOrigin(origin)
        delegate?.bubbleViewDidMove(self)
    }
}
