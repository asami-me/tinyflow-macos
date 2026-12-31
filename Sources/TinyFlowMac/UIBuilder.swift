// SPDX-License-Identifier: GPL-3.0-or-later
// Programmatic AppKit layout helpers built on TinyFlow's shared Theme tokens.

import AppKit

@MainActor
enum UI {
    static func label(
        _ text: String,
        size: CGFloat = 13,
        weight: NSFont.Weight = .regular,
        color: NSColor = TFColor.textPrimary
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.isSelectable = false
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    static func heading(_ text: String) -> NSTextField {
        label(text, size: 19, weight: .semibold, color: TFColor.textPrimary)
    }

    static func sectionTitle(_ text: String) -> NSTextField {
        label(text, size: 15, weight: .semibold, color: TFColor.textPrimary)
    }

    static func note(_ text: String) -> NSTextField {
        label(text, size: 12, weight: .regular, color: TFColor.textSecondary)
    }

    static func verticalStack(spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func horizontalStack(spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func addFullWidth(_ view: NSView, to stack: NSStackView) {
        stack.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    static func hairline() -> NSView {
        let line = HairlineView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    static func spacer(_ height: CGFloat) -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        return v
    }

    static func flexSpacer() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    /// Scrollable centered vertical column so no section ever clips when the window is resized.
    static func scrollableStackView(spacing: CGFloat = 14) -> (NSScrollView, NSStackView) {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let doc = TFFlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false

        let stack = verticalStack(spacing: spacing)
        doc.addSubview(stack)
        scroll.documentView = doc

        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),

            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -24),
        ])
        return (scroll, stack)
    }

    /// Wrap content inside a rounded TFCardView with standard mobile-matched padding.
    static func card(hero: Bool = false, cornerRadius: CGFloat = 18, padding: CGFloat = 16,
                     spacing: CGFloat = 10) -> (TFCardView, NSStackView) {
        let card = TFCardView(hero: hero, cornerRadius: cornerRadius)
        let inner = verticalStack(spacing: spacing)
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: padding),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -padding),
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: padding),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -padding),
        ])
        return (card, inner)
    }

    /// Two-column row: flexible leading view on the left, fixed-size control pinned flush right.
    static func leadingTrailingRow(leading: NSView, trailing: NSView, spacing: CGFloat = 14) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        leading.translatesAutoresizingMaskIntoConstraints = false
        trailing.translatesAutoresizingMaskIntoConstraints = false
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        leading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        leading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        container.addSubview(leading)
        container.addSubview(trailing)
        NSLayoutConstraint.activate([
            leading.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            leading.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor),
            leading.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
            leading.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            trailing.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            trailing.leadingAnchor.constraint(equalTo: leading.trailingAnchor, constant: spacing),
            trailing.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor),
            trailing.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
            trailing.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    /// Standard TinyFlow toggle row: title + subtitle on left, Lime TFSwitch pinned flush right.
    static func toggleRow(
        title: String,
        detail: String,
        toggle: TFSwitch
    ) -> NSView {
        let textCol = verticalStack(spacing: 3)
        let titleLabel = label(title, size: 13.5, weight: .semibold, color: TFColor.textPrimary)
        let detailLabel = note(detail)
        addFullWidth(titleLabel, to: textCol)
        addFullWidth(detailLabel, to: textCol)
        return leadingTrailingRow(leading: textCol, trailing: toggle)
    }

    static func roundedFieldContainer(for content: NSView, height: CGFloat? = nil) -> NSView {
        let box = FieldBoxView()
        box.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            content.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
        ])
        if let height {
            box.heightAnchor.constraint(equalToConstant: height).isActive = true
        }
        return box
    }

    static func bytesString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

@MainActor
private final class HairlineView: NSView {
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
            layer?.backgroundColor = TFColor.divider.cgColor
        }
    }
}

@MainActor
private final class FieldBoxView: NSView {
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
            layer?.cornerRadius = 14
            layer?.masksToBounds = true
            layer?.backgroundColor = TFColor.fieldBackground.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = TFColor.fieldBorder.cgColor
        }
    }
}
