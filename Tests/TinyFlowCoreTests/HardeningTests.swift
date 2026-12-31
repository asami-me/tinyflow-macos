// SPDX-License-Identifier: GPL-3.0-or-later
// M4 edge-case and crash-recovery hardening tests for pure core logic.

import XCTest
@testable import TinyFlowCore

final class HardeningTests: XCTestCase {
    func testReplacementParsingHandlesCRLFAndMalformedLines() {
        let rules = ReplacementRule.parse(
            "gonna => going to\r\n" +
            "re:(\\w+)@(\\w+) => $2 $1\r\n" +
            "# comment\r\n" +
            "missing arrow\r\n" +
            "=> empty pattern\r\n" +
            "\r\n")
        XCTAssertEqual(rules.count, 2)
        XCTAssertEqual(rules[0].apply(to: "Gonna"), "going to")
        XCTAssertEqual(rules[1].apply(to: "alice@example"), "example alice")
        XCTAssertEqual(Utterance.process(raw: "gonna mail alice@example", commands: true,
                                         replacements: rules), .text("going to mail example alice"))
    }

    func testReplacementRulesApplySequentially() {
        let rules = ReplacementRule.parse("a => b\nb => c\n")
        XCTAssertEqual(Utterance.process(raw: "a", commands: true, replacements: rules), .text("c"))
    }

    func testTerminalTextPreservesDotTokens() {
        XCTAssertEqual(Utterance.terminalText("  Git Status.  "), "git status")
        XCTAssertEqual(Utterance.terminalText("echo ."), "echo .")
        XCTAssertEqual(Utterance.terminalText("open .."), "open ..")
        XCTAssertEqual(Utterance.terminalText("cat .env"), "cat .env")
    }

    func testFillerOnlyAndWhitespaceInputsReturnNil() {
        XCTAssertNil(Utterance.process(raw: "   \n\t ", commands: true))
        XCTAssertNil(Utterance.process(raw: "um, uh.", commands: true, fillers: true))
        XCTAssertEqual(Utterance.process(raw: "um, uh.", commands: true, fillers: false),
                       .text("um, uh."))
    }

    func testVeryLongTranscriptIsHandledWithoutCrash() {
        let raw = String(repeating: "word ", count: 4_000)
        let action = Utterance.process(raw: raw, commands: true)
        guard case .text(let text)? = action else {
            return XCTFail("expected text action")
        }
        XCTAssertEqual(text.count, 4_000 * 5 - 1)
    }

    func testInsertedBufferUnicodeDeleteAndSpacing() {
        var buffer = InsertedBuffer()
        buffer.track("مرحبا")
        XCTAssertEqual(buffer.spacingBefore("world"), " ")
        XCTAssertEqual(buffer.consumeBackspace(), 1)
        XCTAssertEqual(buffer.text, "مرحب")
        XCTAssertEqual(buffer.consumeDeleteWord(), 4)
        XCTAssertEqual(buffer.text, "")
        buffer.track("hello")
        XCTAssertEqual(buffer.consumeDeleteWord(), 5)
        XCTAssertEqual(buffer.consumeUndoLast(), 0)
        buffer.track("a")
        buffer.track("b")
        XCTAssertEqual(buffer.consumeUndoLast(), 1)
        XCTAssertEqual(buffer.text, "a")
    }

    func testLastDictationExpiryBoundaryAndWhitespace() {
        var last = LastDictation()
        let start = Date(timeIntervalSince1970: 1_000)
        last.set("  hello  ", now: start)
        XCTAssertEqual(last.activeText(now: start), "hello")
        XCTAssertEqual(last.activeText(now: start.addingTimeInterval(119.9)), "hello")
        XCTAssertNil(last.activeText(now: start.addingTimeInterval(120)))
        XCTAssertNil(last.text)
        last.set("   ", now: start)
        XCTAssertNil(last.text)
    }

    func testEngineGuardCrashRecoverySequence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tinyflow-guard-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let guardState = EngineGuard(directory: dir)
        try guardState.markLoading()
        XCTAssertTrue(guardState.isLoading)
        XCTAssertFalse(guardState.isBlocked)
        try guardState.markBlocked()
        guardState.clearLoading()
        XCTAssertFalse(guardState.isLoading)
        XCTAssertTrue(guardState.isBlocked)
        try guardState.reset()
        XCTAssertFalse(guardState.isLoading)
        XCTAssertFalse(guardState.isBlocked)
    }

    func testBubblePlacementEmptyAndDegenerateScreens() {
        let anchor = BubblePoint(x: 10, y: 10)
        let size = BubbleSize(width: 54, height: 54)
        let ideal = BubblePlacement.bubbleFrame(anchor: anchor, size: size, screens: [])
        XCTAssertEqual(ideal.x, -17)
        XCTAssertEqual(ideal.y, -17)
        let caption = BubblePlacement.captionFrame(
            bubbleFrame: BubbleRect(x: 0, y: 0, width: 54, height: 54),
            size: BubbleSize(width: 360, height: 54), screens: [])
        XCTAssertEqual(caption.x, 27 - 180)
        XCTAssertEqual(caption.y, 54 + BubblePlacement.captionGap)

        let tiny = BubbleScreen(
            frame: BubbleRect(x: 0, y: 0, width: 10, height: 10),
            visibleFrame: BubbleRect(x: 0, y: 0, width: 10, height: 10))
        let clamped = BubblePlacement.bubbleFrame(anchor: BubblePoint(x: 9, y: 9),
                                                  size: size, screens: [tiny])
        XCTAssertEqual(clamped.x, BubblePlacement.edgeMargin)
        XCTAssertEqual(clamped.y, BubblePlacement.edgeMargin)
        XCTAssertEqual(clamped.width, 54)
        XCTAssertEqual(clamped.height, 54)

        let left = BubbleScreen(
            frame: BubbleRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: BubbleRect(x: -1920, y: 0, width: 1920, height: 1080))
        let right = BubbleScreen(
            frame: BubbleRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: BubbleRect(x: 0, y: 0, width: 2560, height: 1440))
        let offScreen = BubblePlacement.bubbleFrame(anchor: BubblePoint(x: -5000, y: 500),
                                                    size: size, screens: [left, right])
        XCTAssertEqual(offScreen.minX, -1920 + BubblePlacement.edgeMargin)
    }
}
