// SPDX-License-Identifier: GPL-3.0-or-later
// Shared TinyFlow visual identity tokens and native AppKit components matching TinyFlow mobile.

import AppKit
import Foundation

@MainActor
enum TFColor {
    static let ink = NSColor(srgbRed: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x19 / 255.0, alpha: 1)
    static let lime = NSColor(srgbRed: 0xDA / 255.0, green: 0xFA / 255.0, blue: 0x87 / 255.0, alpha: 1)
    static let paper = NSColor(srgbRed: 0xF6 / 255.0, green: 0xF6 / 255.0, blue: 0xF1 / 255.0, alpha: 1)
    static let night = NSColor(srgbRed: 0x10 / 255.0, green: 0x11 / 255.0, blue: 0x10 / 255.0, alpha: 1)
    static let darkSurface = NSColor(srgbRed: 0x24 / 255.0, green: 0x25 / 255.0, blue: 0x22 / 255.0, alpha: 1)
    static let heroSubtitle = NSColor(srgbRed: 0xC8 / 255.0, green: 0xCA / 255.0, blue: 0xC0 / 255.0, alpha: 1)
    static let warning = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.45, alpha: 1)
    static let danger = NSColor(srgbRed: 0.82, green: 0.24, blue: 0.22, alpha: 1)
    static let bubbleSurface = ink.withAlphaComponent(0.92)
    static let bubbleEdge = NSColor.white.withAlphaComponent(0.22)
    static let captionPartial = paper.withAlphaComponent(0.58)

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        }
    }

    static let canvas = dynamic(light: paper, dark: night)
    static let card = dynamic(light: .white, dark: darkSurface)
    static let fieldBackground = dynamic(
        light: NSColor(srgbRed: 0xFB / 255.0, green: 0xFB / 255.0, blue: 0xF8 / 255.0, alpha: 1),
        dark: NSColor(srgbRed: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x19 / 255.0, alpha: 1))
    static let cardBorder = dynamic(
        light: ink.withAlphaComponent(0.08),
        dark: paper.withAlphaComponent(0.10))
    static let fieldBorder = dynamic(
        light: ink.withAlphaComponent(0.18),
        dark: paper.withAlphaComponent(0.20))
    static let divider = dynamic(
        light: ink.withAlphaComponent(0.09),
        dark: paper.withAlphaComponent(0.10))
    static let segmentTrack = dynamic(
        light: NSColor(srgbRed: 0xE7 / 255.0, green: 0xE7 / 255.0, blue: 0xE0 / 255.0, alpha: 1),
        dark: NSColor(srgbRed: 0x1E / 255.0, green: 0x1F / 255.0, blue: 0x1C / 255.0, alpha: 1))
    static let segmentActive = dynamic(
        light: .white,
        dark: NSColor(srgbRed: 0x2F / 255.0, green: 0x31 / 255.0, blue: 0x2D / 255.0, alpha: 1))
    static let textPrimary = dynamic(light: ink, dark: paper)
    static let textSecondary = dynamic(
        light: NSColor(srgbRed: 0x61 / 255.0, green: 0x63 / 255.0, blue: 0x5B / 255.0, alpha: 1),
        dark: NSColor(srgbRed: 0xBC / 255.0, green: 0xBE / 255.0, blue: 0xB6 / 255.0, alpha: 1))
    static let primaryFill = dynamic(light: ink, dark: lime)
    static let primaryText = dynamic(light: .white, dark: ink)
    static let switchOffTrack = dynamic(
        light: NSColor(srgbRed: 0xD4 / 255.0, green: 0xD5 / 255.0, blue: 0xCE / 255.0, alpha: 1),
        dark: NSColor(srgbRed: 0x3E / 255.0, green: 0x40 / 255.0, blue: 0x3A / 255.0, alpha: 1))
}

@MainActor
final class TFFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Rounded surface card matching TinyFlow mobile cards (light Paper/White, dark Charcoal, or fixed Ink hero).
@MainActor
final class TFCardView: NSView {
    let isHero: Bool
    private let radius: CGFloat

    init(hero: Bool = false, cornerRadius: CGFloat = 18) {
        self.isHero = hero
        self.radius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        applyAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = radius
            layer?.masksToBounds = true
            if isHero {
                layer?.backgroundColor = TFColor.ink.cgColor
                layer?.borderWidth = 1
                layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
            } else {
                layer?.backgroundColor = TFColor.card.cgColor
                layer?.borderWidth = 1
                layer?.borderColor = TFColor.cardBorder.cgColor
            }
        }
    }
}

/// Exact 5-bar TinyFlow logo mark (matches Android ic_wave.xml).
@MainActor
final class TFWaveMarkView: NSView {
    var tintColor: NSColor = TFColor.textPrimary {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    override func draw(_ dirtyRect: NSRect) {
        Self.drawMark(in: bounds, color: tintColor)
    }

    static func drawMark(in rect: NSRect, color: NSColor, slashed: Bool = false) {
        let factors: [CGFloat] = [0.28, 0.56, 0.90, 0.52, 0.28]
        let barW = max(1.8, rect.width * 0.105)
        let gap = rect.width * 0.082
        let total = CGFloat(factors.count) * barW + CGFloat(factors.count - 1) * gap
        let startX = rect.midX - total / 2
        let maxH = rect.height * 0.84
        color.setFill()
        for (i, f) in factors.enumerated() {
            let h = max(barW, maxH * f)
            let x = startX + CGFloat(i) * (barW + gap)
            let bar = NSRect(x: x, y: rect.midY - h / 2, width: barW, height: h)
            NSBezierPath(roundedRect: bar, xRadius: barW / 2, yRadius: barW / 2).fill()
        }
        if slashed {
            let slash = NSBezierPath()
            slash.move(to: NSPoint(x: rect.minX + rect.width * 0.15, y: rect.minY + rect.height * 0.15))
            slash.line(to: NSPoint(x: rect.maxX - rect.width * 0.15, y: rect.maxY - rect.height * 0.15))
            slash.lineWidth = max(1.5, rect.width * 0.09)
            slash.lineCapStyle = .round
            color.setStroke()
            slash.stroke()
        }
    }

    static func templateImage(size: CGFloat = 18, slashed: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            Self.drawMark(in: rect.insetBy(dx: 1, dy: 1), color: .black, slashed: slashed)
            return true
        }
        img.isTemplate = true
        return img
    }
}

/// Dual-peak Lime waveform graphic matching Android MainActivity.kt WaveArt().
@MainActor
final class TFWaveArtView: NSView {
    var active: Bool = true {
        didSet { if active != oldValue { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 18, dy: 10)
        guard inset.width > 12, inset.height > 8 else { return }
        let step: CGFloat = 6.5
        let count = max(1, Int(inset.width / step))
        let color = TFColor.lime.withAlphaComponent(active ? 1.0 : 0.45)
        color.setFill()
        let barW: CGFloat = 2.8
        for i in 0...count {
            let t = CGFloat(i) / CGFloat(count)
            let p1 = (t - 0.33) * 8.0
            let p2 = (t - 0.68) * 10.0
            let shape = exp(-(p1 * p1)) + 0.7 * exp(-(p2 * p2))
            let halfH = inset.height * (0.045 + shape * (0.23 + 0.21 * abs(sin(CGFloat(i) * 0.92))))
            let x = inset.minX + inset.width * t - barW / 2
            let rect = NSRect(x: x, y: inset.midY - halfH, width: barW, height: max(barW, halfH * 2))
            NSBezierPath(roundedRect: rect, xRadius: barW / 2, yRadius: barW / 2).fill()
        }
    }
}

/// Custom pill toggle switch with TinyFlow's Lime-on-Ink active styling.
@MainActor
final class TFSwitch: NSControl {
    var isOn: Bool = false {
        didSet {
            if isOn != oldValue { needsDisplay = true }
        }
    }
    var onHero: Bool = false {
        didSet { needsDisplay = true }
    }
    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    init(isOn: Bool = false, onHero: Bool = false, target: AnyObject? = nil, action: Selector? = nil) {
        self.isOn = isOn
        self.onHero = onHero
        super.init(frame: NSRect(x: 0, y: 0, width: 46, height: 26))
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.checkBox)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: 46, height: 26) }
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let trackRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let track = NSBezierPath(roundedRect: trackRect, xRadius: trackRect.height / 2, yRadius: trackRect.height / 2)
        let trackColor: NSColor
        let thumbColor: NSColor
        if !isEnabled {
            trackColor = onHero
                ? NSColor(srgbRed: 0x33 / 255.0, green: 0x35 / 255.0, blue: 0x30 / 255.0, alpha: 1)
                : TFColor.switchOffTrack.withAlphaComponent(0.5)
            thumbColor = onHero
                ? NSColor(srgbRed: 0x99 / 255.0, green: 0x9B / 255.0, blue: 0x92 / 255.0, alpha: 1)
                : NSColor.white.withAlphaComponent(0.6)
        } else if isOn {
            trackColor = TFColor.lime
            thumbColor = TFColor.ink
        } else {
            trackColor = onHero
                ? NSColor(srgbRed: 0x42 / 255.0, green: 0x44 / 255.0, blue: 0x3E / 255.0, alpha: 1)
                : TFColor.switchOffTrack
            thumbColor = onHero ? TFColor.paper : .white
        }
        trackColor.setFill()
        track.fill()

        let pad: CGFloat = 3
        let diameter = trackRect.height - pad * 2
        let thumbX = isOn ? (trackRect.maxX - pad - diameter) : (trackRect.minX + pad)
        let thumbRect = NSRect(x: thumbX, y: trackRect.minY + pad, width: diameter, height: diameter)
        thumbColor.setFill()
        NSBezierPath(ovalIn: thumbRect).fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isOn.toggle()
        sendAction(action, to: target)
    }

    override func keyDown(with event: NSEvent) {
        if isEnabled, event.charactersIgnoringModifiers == " " {
            isOn.toggle()
            sendAction(action, to: target)
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Pill-shaped button matching TinyFlow mobile's OutlinedButton / FilledButton / TextButton.
@MainActor
final class TFPillButton: NSControl {
    enum Style {
        case primary
        case outline
        case ghost
        case destructive
    }

    var title: String {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }
    var style: Style {
        didSet { needsDisplay = true }
    }
    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }
    private var isPressed = false {
        didSet { needsDisplay = true }
    }
    private var isHovered = false {
        didSet { needsDisplay = true }
    }
    private var trackingArea: NSTrackingArea?
    private let horizontalPad: CGFloat
    private let controlHeight: CGFloat

    init(
        _ title: String,
        style: Style = .outline,
        height: CGFloat = 32,
        horizontalPadding: CGFloat = 15,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) {
        self.title = title
        self.style = style
        self.controlHeight = height
        self.horizontalPad = horizontalPadding
        super.init(frame: .zero)
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var labelFont: NSFont {
        NSFont.systemFont(ofSize: controlHeight >= 38 ? 14 : 12.5, weight: style == .primary ? .semibold : .medium)
    }

    override var intrinsicContentSize: NSSize {
        let textSize = (title as NSString).size(withAttributes: [.font: labelFont])
        return NSSize(width: ceil(textSize.width) + horizontalPad * 2, height: controlHeight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        let wasPressed = isPressed
        isPressed = false
        guard isEnabled, wasPressed else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            sendAction(action, to: target)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        let alpha: CGFloat = isEnabled ? (isPressed ? 0.78 : 1.0) : 0.42

        let fill: NSColor
        let stroke: NSColor?
        let fg: NSColor
        switch style {
        case .primary:
            fill = TFColor.primaryFill.withAlphaComponent(isHovered && isEnabled ? 0.90 : alpha)
            stroke = nil
            fg = TFColor.primaryText.withAlphaComponent(alpha)
        case .outline:
            fill = isHovered && isEnabled ? TFColor.textPrimary.withAlphaComponent(0.06) : .clear
            stroke = TFColor.fieldBorder.withAlphaComponent(alpha)
            fg = TFColor.textPrimary.withAlphaComponent(alpha)
        case .ghost:
            fill = isHovered && isEnabled ? TFColor.textPrimary.withAlphaComponent(0.07) : .clear
            stroke = nil
            fg = TFColor.textPrimary.withAlphaComponent(alpha)
        case .destructive:
            fill = isHovered && isEnabled ? TFColor.danger.withAlphaComponent(0.10) : .clear
            stroke = TFColor.danger.withAlphaComponent(0.55 * alpha)
            fg = TFColor.danger.withAlphaComponent(alpha)
        }

        fill.setFill()
        path.fill()
        if let stroke {
            stroke.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: fg]
        let size = (title as NSString).size(withAttributes: attrs)
        let point = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        (title as NSString).draw(at: point, withAttributes: attrs)
    }
}

/// Outlined pill badge ("Offline", "Setup", shortcut chip).
@MainActor
final class TFPillBadge: NSView {
    private let label = NSTextField(labelWithString: "")

    var text: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            invalidateIntrinsicContentSize()
        }
    }

    init(_ text: String = "") {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = TFColor.textSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
        applyAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderWidth = 1
            layer?.borderColor = TFColor.textSecondary.withAlphaComponent(0.28).cgColor
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}

/// Circular step / Lime checkmark badge matching Android's PermissionRow.
@MainActor
final class TFStepBadge: NSView {
    var stepText: String = "1" { didSet { needsDisplay = true } }
    var granted: Bool = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: 32, height: 32) }

    override func draw(_ dirtyRect: NSRect) {
        let oval = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        let fill = granted ? TFColor.lime : TFColor.segmentTrack
        fill.setFill()
        oval.fill()

        if granted {
            let check = NSBezierPath()
            let b = bounds.insetBy(dx: 9.5, dy: 10.5)
            check.move(to: NSPoint(x: b.minX, y: b.midY))
            check.line(to: NSPoint(x: b.minX + b.width * 0.36, y: b.minY))
            check.line(to: NSPoint(x: b.maxX, y: b.maxY))
            TFColor.ink.setStroke()
            check.lineWidth = 2.1
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: TFColor.textPrimary,
            ]
            let size = (stepText as NSString).size(withAttributes: attrs)
            let pt = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
            (stepText as NSString).draw(at: pt, withAttributes: attrs)
        }
    }
}

/// Pill segmented tab bar matching Android's Main · Voice · Style · Guide control.
@MainActor
final class TFPillSegmentControl: NSView {
    private let items: [String]
    private let onSelect: (Int) -> Void
    private var hoveredIndex: Int?
    private var trackingArea: NSTrackingArea?

    var selectedIndex: Int = 0 {
        didSet { if selectedIndex != oldValue { needsDisplay = true } }
    }

    init(items: [String], selectedIndex: Int = 0, onSelect: @escaping (Int) -> Void) {
        self.items = items
        self.selectedIndex = selectedIndex
        self.onSelect = onSelect
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private func index(at point: NSPoint) -> Int? {
        guard !items.isEmpty, bounds.contains(point) else { return nil }
        let inner = bounds.insetBy(dx: 4, dy: 4)
        let w = inner.width / CGFloat(items.count)
        guard w > 0 else { return nil }
        return min(items.count - 1, max(0, Int((point.x - inner.minX) / w)))
    }

    override func mouseMoved(with event: NSEvent) {
        let next = index(at: convert(event.locationInWindow, from: nil))
        if next != hoveredIndex {
            hoveredIndex = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil {
            hoveredIndex = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let idx = index(at: convert(event.locationInWindow, from: nil)) else { return }
        if idx != selectedIndex {
            selectedIndex = idx
            onSelect(idx)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        TFColor.segmentTrack.setFill()
        track.fill()

        guard !items.isEmpty else { return }
        let inner = bounds.insetBy(dx: 4, dy: 4)
        let segW = inner.width / CGFloat(items.count)

        for (i, title) in items.enumerated() {
            let rect = NSRect(x: inner.minX + CGFloat(i) * segW, y: inner.minY, width: segW, height: inner.height)
            let pill = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
            if i == selectedIndex {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowOffset = NSSize(width: 0, height: -1)
                shadow.shadowBlurRadius = 3
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.10)
                shadow.set()
                TFColor.segmentActive.setFill()
                pill.fill()
                NSGraphicsContext.restoreGraphicsState()
            } else if i == hoveredIndex {
                TFColor.textPrimary.withAlphaComponent(0.05).setFill()
                pill.fill()
            }

            let labelFont = NSFont.systemFont(ofSize: 13, weight: i == selectedIndex ? .semibold : .medium)
            let fg = i == selectedIndex ? TFColor.textPrimary : TFColor.textSecondary
            let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: fg]
            let size = (title as NSString).size(withAttributes: attrs)
            let pt = NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
            (title as NSString).draw(at: pt, withAttributes: attrs)
        }
    }
}
