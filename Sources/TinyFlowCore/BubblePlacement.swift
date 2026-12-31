// SPDX-License-Identifier: GPL-3.0-or-later
// Pure multi-display placement math for the bubble and caption panels (unit-testable without AppKit).

import Foundation

public struct BubblePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct BubbleSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct BubbleRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var midX: Double { x + width / 2 }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midY: Double { y + height / 2 }

    public func contains(_ point: BubblePoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func clamped(to visible: BubbleRect, margin: Double = 0) -> BubbleRect {
        let lowX = visible.minX + margin
        let highX = max(lowX, visible.maxX - width - margin)
        let lowY = visible.minY + margin
        let highY = max(lowY, visible.maxY - height - margin)
        return BubbleRect(
            x: min(max(x, lowX), highX),
            y: min(max(y, lowY), highY),
            width: width,
            height: height)
    }

    public func distance(to point: BubblePoint) -> Double {
        let dx = max(minX - point.x, 0, point.x - maxX)
        let dy = max(minY - point.y, 0, point.y - maxY)
        return hypot(dx, dy)
    }
}

public struct BubbleScreen: Equatable, Sendable {
    public let frame: BubbleRect
    public let visibleFrame: BubbleRect

    public init(frame: BubbleRect, visibleFrame: BubbleRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public enum BubblePlacement {
    public static let edgeMargin: Double = 4
    public static let captionGap: Double = 10
    public static let captionMargin: Double = 8

    /// Screen whose full frame contains the point, else the nearest screen (multi-display safe).
    public static func screen(containing point: BubblePoint, screens: [BubbleScreen]) -> BubbleScreen? {
        if let hit = screens.first(where: { $0.frame.contains(point) }) { return hit }
        return screens.min(by: { $0.frame.distance(to: point) < $1.frame.distance(to: point) })
    }

    /// Bubble frame centered on the persisted anchor, clamped into the nearest screen's visible frame.
    public static func bubbleFrame(
        anchor: BubblePoint,
        size: BubbleSize,
        screens: [BubbleScreen],
        margin: Double = edgeMargin
    ) -> BubbleRect {
        let ideal = BubbleRect(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2,
                               width: size.width, height: size.height)
        guard let screen = screen(containing: anchor, screens: screens) else { return ideal }
        return ideal.clamped(to: screen.visibleFrame, margin: margin)
    }

    /// Caption sits 10 pt above the bubble, flips below when there is no room, and stays on the same screen.
    public static func captionFrame(
        bubbleFrame: BubbleRect,
        size: BubbleSize,
        screens: [BubbleScreen]
    ) -> BubbleRect {
        let anchor = BubblePoint(x: bubbleFrame.midX, y: bubbleFrame.midY)
        let visible = screen(containing: anchor, screens: screens)?.visibleFrame
            ?? screens.first?.visibleFrame
        guard let visible else {
            return BubbleRect(x: bubbleFrame.midX - size.width / 2, y: bubbleFrame.maxY + captionGap,
                              width: size.width, height: size.height)
        }
        let lowX = visible.minX + captionMargin
        let highX = max(lowX, visible.maxX - size.width - captionMargin)
        let x = min(max(bubbleFrame.midX - size.width / 2, lowX), highX)
        var y = bubbleFrame.maxY + captionGap
        if y + size.height > visible.maxY - captionMargin {
            y = bubbleFrame.minY - size.height - captionGap
        }
        let lowY = visible.minY + captionMargin
        let highY = max(lowY, visible.maxY - size.height - captionMargin)
        y = min(max(y, lowY), highY)
        return BubbleRect(x: x, y: y, width: size.width, height: size.height)
    }
}
