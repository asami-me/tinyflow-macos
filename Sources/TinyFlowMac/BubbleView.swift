// SPDX-License-Identifier: GPL-3.0-or-later
// Floating non-activating bubble surface matching TinyFlow mobile:
// idle dark squircle + waveform; hands-free capsule trio (× / meter / ✓); hold-to-talk capsule.

import AppKit
import Foundation

enum BubbleViewState: Equatable {
    case idle
    case recording
    case holding
    case processing
}

@MainActor
protocol BubbleViewDelegate: AnyObject {
    func bubbleViewTapped(_ view: BubbleView)
    func bubbleViewHoldBegan(_ view: BubbleView)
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
            if mode == .idle {
                samples = [Float](repeating: 0, count: 11)
            }
            updateSpinner()
            needsDisplay = true
        }
    }

    var level: Float = 0 {
        didSet {
            guard mode == .recording || mode == .holding else { return }
            samples.removeFirst()
            samples.append(level)
            needsDisplay = true
        }
    }

    private enum Tracking {
        case none
        case idlePress
        case holdActive
        case expandedDrag
        case cancelButton
        case confirmButton
    }

    private var tracking: Tracking = .none
    private var mouseDownPoint: NSPoint = .zero
    private var lastScreenPoint: NSPoint = .zero
    private var isDragging = false
    private var holdTimer: Timer?
    private var hoveredButton: Tracking = .none
    private var trackingArea: NSTrackingArea?
    private var samples = [Float](repeating: 0, count: 11)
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

    private let buttonSize: CGFloat = 44
    private let capsuleGap: CGFloat = 6

    private var cancelRect: NSRect {
        NSRect(x: 4, y: (bounds.height - buttonSize) / 2, width: buttonSize, height: buttonSize)
    }

    private var confirmRect: NSRect {
        NSRect(x: bounds.width - buttonSize - 4, y: (bounds.height - buttonSize) / 2,
               width: buttonSize, height: buttonSize)
    }

    private var meterCapsuleRect: NSRect {
        switch mode {
        case .holding:
            return bounds.insetBy(dx: 4, dy: (bounds.height - buttonSize) / 2)
        case .processing:
            let x = cancelRect.maxX + capsuleGap
            return NSRect(x: x, y: (bounds.height - buttonSize) / 2,
                          width: max(44, bounds.width - x - 4), height: buttonSize)
        default:
            let x = cancelRect.maxX + capsuleGap
            return NSRect(x: x, y: (bounds.height - buttonSize) / 2,
                          width: max(44, confirmRect.minX - capsuleGap - x), height: buttonSize)
        }
    }

    private func updateSpinner() {
        if mode == .processing {
            let capsule = meterCapsuleRect
            spinner.frame = NSRect(x: capsule.midX - 8, y: capsule.midY - 8, width: 16, height: 16)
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
            let capsule = meterCapsuleRect
            spinner.frame = NSRect(x: capsule.midX - 8, y: capsule.midY - 8, width: 16, height: 16)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        switch mode {
        case .idle:
            addCursorRect(bounds, cursor: .pointingHand)
        case .recording:
            addCursorRect(cancelRect, cursor: .pointingHand)
            addCursorRect(confirmRect, cursor: .pointingHand)
        case .processing:
            addCursorRect(cancelRect, cursor: .pointingHand)
        case .holding:
            break
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let next: Tracking
        if mode == .recording || mode == .processing, cancelRect.contains(pt) {
            next = .cancelButton
        } else if mode == .recording, confirmRect.contains(pt) {
            next = .confirmButton
        } else {
            next = .none
        }
        if next != hoveredButton {
            hoveredButton = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredButton != .none {
            hoveredButton = .none
            needsDisplay = true
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        switch mode {
        case .idle:
            let rect = bounds.insetBy(dx: 2, dy: 2)
            let radius = rect.height * 0.28
            let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            TFColor.bubbleSurface.setFill()
            squircle.fill()
            TFColor.bubbleEdge.setStroke()
            squircle.lineWidth = 1
            squircle.stroke()
            TFWaveMarkView.drawMark(in: rect.insetBy(dx: 11, dy: 11), color: TFColor.paper)

        case .recording:
            drawCapsule(cancelRect, highlighted: tracking == .cancelButton || hoveredButton == .cancelButton)
            drawCancelIcon(in: cancelRect)
            drawCapsule(meterCapsuleRect, highlighted: false)
            drawLevelBars(in: meterCapsuleRect.insetBy(dx: 14, dy: 10), count: 9, accentActive: true)
            drawCapsule(confirmRect, highlighted: tracking == .confirmButton || hoveredButton == .confirmButton, limeRing: hoveredButton == .confirmButton)
            drawConfirmIcon(in: confirmRect)

        case .holding:
            let capsule = meterCapsuleRect
            drawCapsule(capsule, highlighted: false, limeRing: true)
            let dotSize: CGFloat = 10
            let dotRect = NSRect(x: capsule.maxX - 18 - dotSize / 2, y: capsule.midY - dotSize / 2,
                                 width: dotSize, height: dotSize)
            TFColor.lime.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            let meterArea = NSRect(x: capsule.minX + 14, y: capsule.minY + 10,
                                   width: max(20, dotRect.minX - capsule.minX - 24),
                                   height: capsule.height - 20)
            drawLevelBars(in: meterArea, count: 11, accentActive: true)

        case .processing:
            drawCapsule(cancelRect, highlighted: tracking == .cancelButton || hoveredButton == .cancelButton)
            drawCancelIcon(in: cancelRect)
            drawCapsule(meterCapsuleRect, highlighted: false)
        }
    }

    private func drawCapsule(_ rect: NSRect, highlighted: Bool, limeRing: Bool = false) {
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        let fill = highlighted
            ? NSColor(srgbRed: 0x2A / 255.0, green: 0x2B / 255.0, blue: 0x28 / 255.0, alpha: 0.96)
            : TFColor.bubbleSurface
        fill.setFill()
        path.fill()
        let border = limeRing ? TFColor.lime.withAlphaComponent(0.75) : TFColor.bubbleEdge
        border.setStroke()
        path.lineWidth = limeRing ? 1.25 : 1
        path.stroke()
    }

    private func drawLevelBars(in rect: NSRect, count: Int, accentActive: Bool) {
        guard count > 0, rect.width > 8 else { return }
        let barW: CGFloat = 3.0
        let step = rect.width / CGFloat(count)
        let slice = Array(samples.suffix(count))
        for i in 0..<count {
            let val = i < slice.count ? CGFloat(slice[i]) : 0
            let h = max(3.0, min(rect.height, 3.0 + val * (rect.height - 3.0)))
            let x = rect.minX + (CGFloat(i) + 0.5) * step - barW / 2
            let bar = NSRect(x: x, y: rect.midY - h / 2, width: barW, height: h)
            let color = (accentActive && val > 0.25) ? TFColor.lime : TFColor.paper.withAlphaComponent(0.92)
            color.setFill()
            NSBezierPath(roundedRect: bar, xRadius: barW / 2, yRadius: barW / 2).fill()
        }
    }

    private func drawCancelIcon(in rect: NSRect) {
        let box = rect.insetBy(dx: 16, dy: 16)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: box.minX, y: box.minY))
        path.line(to: NSPoint(x: box.maxX, y: box.maxY))
        path.move(to: NSPoint(x: box.minX, y: box.maxY))
        path.line(to: NSPoint(x: box.maxX, y: box.minY))
        TFColor.paper.setStroke()
        path.lineWidth = 2.0
        path.lineCapStyle = .round
        path.stroke()
    }

    private func drawConfirmIcon(in rect: NSRect) {
        let box = rect.insetBy(dx: 14.5, dy: 15.5)
        let check = NSBezierPath()
        check.move(to: NSPoint(x: box.minX, y: box.midY - 0.5))
        check.line(to: NSPoint(x: box.minX + box.width * 0.36, y: box.minY))
        check.line(to: NSPoint(x: box.maxX, y: box.maxY))
        TFColor.lime.setStroke()
        check.lineWidth = 2.3
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.stroke()
    }

    // MARK: Mouse tracking

    private func cancelHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch mode {
        case .idle:
            tracking = .idlePress
            mouseDownPoint = point
            lastScreenPoint = NSEvent.mouseLocation
            isDragging = false
            cancelHoldTimer()
            let timer = Timer(timeInterval: 0.17, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.holdTimerFired() }
            }
            RunLoop.main.add(timer, forMode: .common)
            holdTimer = timer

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

        case .holding:
            tracking = .holdActive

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

    private func holdTimerFired() {
        holdTimer = nil
        guard tracking == .idlePress, !isDragging, mode == .idle else { return }
        tracking = .holdActive
        delegate?.bubbleViewHoldBegan(self)
    }

    override func mouseDragged(with event: NSEvent) {
        switch tracking {
        case .idlePress:
            let point = convert(event.locationInWindow, from: nil)
            if !isDragging && hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) > 6 {
                cancelHoldTimer()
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
        cancelHoldTimer()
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
                delegate?.bubbleViewTapped(self)
            }
        case .holdActive:
            delegate?.bubbleViewHoldReleased(self)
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
