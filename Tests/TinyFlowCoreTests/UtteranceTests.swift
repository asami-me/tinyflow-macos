// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class UtteranceTests: XCTestCase {
    func testPlainTextStaysText() {
        XCTAssertEqual(Utterance.process(raw: "  Hello world  ", commands: true), .text("Hello world"))
    }

    func testCommandsAreWholeUtteranceAndIgnoreCaseAndTrailingPunctuation() {
        XCTAssertEqual(Utterance.process(raw: "New line.", commands: true), .text("\n"))
        XCTAssertEqual(Utterance.process(raw: "next paragraph", commands: true), .text("\n\n"))
        XCTAssertEqual(Utterance.process(raw: "Delete that!", commands: true), .undoLast)
        XCTAssertEqual(Utterance.process(raw: "scratch that", commands: true), .undoLast)
        XCTAssertEqual(Utterance.process(raw: "undo", commands: true), .undoLast)
        XCTAssertEqual(Utterance.process(raw: "delete word", commands: true), .deleteWord)
        XCTAssertEqual(Utterance.process(raw: "delete last word", commands: true), .deleteWord)
        XCTAssertEqual(Utterance.process(raw: "backspace", commands: true), .backspace)
        XCTAssertEqual(Utterance.process(raw: "Back space.", commands: true), .backspace)
        XCTAssertEqual(Utterance.process(raw: "delete everything", commands: true), .clearField)
        XCTAssertEqual(Utterance.process(raw: "clear all.", commands: true), .clearField)
        XCTAssertEqual(Utterance.process(raw: "select all", commands: true), .selectAll)
        XCTAssertEqual(Utterance.process(raw: "copy that", commands: true), .copy)
        XCTAssertEqual(Utterance.process(raw: "copy", commands: true), .copy)
        XCTAssertEqual(Utterance.process(raw: "cut", commands: true), .cut)
        XCTAssertEqual(Utterance.process(raw: "paste that", commands: true), .paste)
        XCTAssertEqual(Utterance.process(raw: "send that", commands: true), .enter)
        XCTAssertEqual(Utterance.process(raw: "submit", commands: true), .enter)
        XCTAssertEqual(Utterance.process(raw: "period", commands: true), .text("."))
        XCTAssertEqual(Utterance.process(raw: "full stop", commands: true), .text("."))
        XCTAssertEqual(Utterance.process(raw: "comma", commands: true), .text(","))
        XCTAssertEqual(Utterance.process(raw: "Question mark?", commands: true), .text("?"))
        XCTAssertEqual(Utterance.process(raw: "exclamation point", commands: true), .text("!"))
        XCTAssertEqual(Utterance.process(raw: "exclamation mark", commands: true), .text("!"))
    }

    func testCommandsCanBeDisabled() {
        XCTAssertEqual(Utterance.process(raw: "new line", commands: false), .text("new line"))
    }

    func testLiteralEscapeTypesCommandWords() {
        XCTAssertEqual(Utterance.process(raw: "literal new line", commands: true), .text("new line"))
        XCTAssertEqual(Utterance.process(raw: "Literal  hello  ", commands: true), .text("hello"))
    }

    func testBlankInputIsIgnored() {
        XCTAssertNil(Utterance.process(raw: "   ", commands: true))
        XCTAssertNil(Utterance.process(raw: "\n", commands: false))
    }

    func testReplacementRulesApplyPhrasesAndRegex() {
        let rules = ReplacementRule.parse("""
            # comment
            gonna => going to
            re:\\b(um|uh)\\b\\s* =>
            re:(\\w+)cat => $1CAT
            invalid line without arrow
            """)
        XCTAssertEqual(rules.count, 3)
        XCTAssertEqual(Utterance.process(raw: "I am gonna test", commands: false, replacements: rules),
                       .text("I am going to test"))
        XCTAssertEqual(Utterance.process(raw: "well um done", commands: false, replacements: rules),
                       .text("well done"))
        XCTAssertEqual(Utterance.process(raw: "tomcat", commands: false, replacements: rules),
                       .text("tomCAT"))
    }

    func testReplacementSupportsEscapesAndLiteralDollar() {
        let rules = ReplacementRule.parse("""
            price => $5\n
            re:cat => \\$1
            """)
        XCTAssertEqual(rules.count, 2)
        XCTAssertEqual(Utterance.process(raw: "the price", commands: false, replacements: rules), .text("the $5"))
        XCTAssertEqual(Utterance.process(raw: "cat", commands: false, replacements: rules), .text("$1"))
    }

    func testReplacementRunsBeforeCommandCheck() {
        let rules = ReplacementRule.parse("full stop => period")
        XCTAssertEqual(Utterance.process(raw: "full stop", commands: true, replacements: rules), .text("."))
    }

    func testInvalidRegexRuleIsSkipped() {
        let rules = ReplacementRule.parse("re:(unclosed => x\ngood => fine")
        XCTAssertEqual(rules.count, 1)
        XCTAssertEqual(rules[0].pattern, "good")
    }

    func testTerminalModeLowercasesAndDropsTrailingPunctuationBeforeReplacements() {
        let rules = ReplacementRule.parse("get status => git status")
        XCTAssertEqual(Utterance.process(raw: "Echo Hello world...", commands: true, terminal: true),
                       .text("echo hello world"))
        XCTAssertEqual(Utterance.process(raw: "Get status.", commands: true, replacements: rules, terminal: true),
                       .text("git status"))
        XCTAssertEqual(Utterance.process(raw: "Press enter.", commands: true, terminal: true), .enter)
        XCTAssertEqual(Utterance.process(raw: "New line.", commands: true, terminal: true), .text("\n"))
        XCTAssertEqual(Utterance.process(raw: "Period.", commands: true, terminal: true), .text("."))
    }

    func testTerminalBundlesAndFillerLanguages() {
        XCTAssertTrue(Utterance.isTerminalBundle("com.apple.Terminal"))
        XCTAssertTrue(Utterance.isTerminalBundle("com.googlecode.iterm2"))
        XCTAssertTrue(Utterance.isTerminalBundle("com.mitchellh.ghostty"))
        XCTAssertFalse(Utterance.isTerminalBundle("com.apple.TextEdit"))
        XCTAssertFalse(Utterance.isTerminalBundle(nil))
        XCTAssertTrue(Utterance.supportsFillerRemoval(languageCode: "en"))
        XCTAssertTrue(Utterance.supportsFillerRemoval(languageCode: "en-US"))
        XCTAssertTrue(Utterance.supportsFillerRemoval(languageCode: "ar_EG"))
        XCTAssertFalse(Utterance.supportsFillerRemoval(languageCode: "ru"))
        XCTAssertFalse(Utterance.supportsFillerRemoval(languageCode: nil))
    }

    func testSpacingSeparatesConsecutiveDictationsOnly() {
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello.", next: "World"), " ")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello", next: "\"quoted\""), " ")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello", next: "@user"), " ")
        XCTAssertEqual(Utterance.spacingBefore(previous: "", next: "Hello"), "")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello ", next: "World"), "")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello.", next: "\n"), "")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello.", next: "."), "")
        XCTAssertEqual(Utterance.spacingBefore(previous: "Hello.", next: ""), "")
    }

    func testFillersAreRemovedWithoutRewording() {
        XCTAssertEqual(Utterance.process(raw: "Um, I think, uh, we should go.", commands: true),
                       .text("I think, we should go."))
        XCTAssertEqual(Utterance.process(raw: "We should go, um.", commands: true), .text("We should go."))
        XCTAssertEqual(Utterance.process(raw: "I think um we should go", commands: true),
                       .text("I think we should go"))
        XCTAssertEqual(Utterance.process(raw: "Um, let's go.", commands: true), .text("Let's go."))
        XCTAssertEqual(Utterance.process(raw: "I think, um, uh, we should go.", commands: true),
                       .text("I think, we should go."))
        XCTAssertEqual(Utterance.process(raw: "I think. Ah, we should ship it tomorrow.", commands: true),
                       .text("I think. We should ship it tomorrow."))
    }

    func testFillerRemovalKeepsAmbiguousArabicWords() {
        XCTAssertEqual(Utterance.process(raw: "أمم، يعني إيه؟", commands: true), .text("يعني إيه؟"))
        XCTAssertEqual(Utterance.process(raw: "اممم أنا في الطريق إلى البيت.", commands: true),
                       .text("أنا في الطريق إلى البيت."))
        XCTAssertEqual(Utterance.process(raw: "كأس أمم أفريقيا", commands: true), .text("كأس أمم أفريقيا"))
    }

    func testFillerRemovalKeepsTerminalDotfilesAndRealWords() {
        XCTAssertEqual(Utterance.process(raw: "cat .env", commands: true, terminal: true), .text("cat .env"))
        XCTAssertEqual(Utterance.process(raw: "cd ..", commands: true, terminal: true), .text("cd .."))
        XCTAssertEqual(Utterance.process(raw: "git add .", commands: true, terminal: true), .text("git add ."))
        XCTAssertEqual(Utterance.process(raw: "vim :wq", commands: true, terminal: true), .text("vim :wq"))
        XCTAssertEqual(Utterance.process(raw: "cat .env um", commands: true, terminal: true), .text("cat .env"))
        XCTAssertEqual(Utterance.process(raw: "5 mm lens", commands: true), .text("5 mm lens"))
        XCTAssertEqual(Utterance.process(raw: "ER diagram", commands: true), .text("ER diagram"))
    }

    func testFillerOwnSentenceDoesNotLeaveDoublePunctuation() {
        XCTAssertEqual(Utterance.process(raw: "Hello. Um. How are you?", commands: true),
                       .text("Hello. How are you?"))
        XCTAssertEqual(Utterance.process(raw: "Hello. uh. how are you?", commands: true),
                       .text("Hello. How are you?"))
        XCTAssertEqual(Utterance.process(raw: "I think um.", commands: true), .text("I think."))
    }

    func testFillersCanBeDisabledAndLiteralEscapeKeepsFillerWords() {
        XCTAssertEqual(Utterance.process(raw: "Um, hello.", commands: true, fillers: false), .text("Um, hello."))
        XCTAssertEqual(Utterance.process(raw: "literal um", commands: true), .text("um"))
        XCTAssertNil(Utterance.process(raw: "um, uh.", commands: true))
    }

    func testTerminalModeStripsFillersAndKeepsLowercase() {
        XCTAssertEqual(Utterance.process(raw: "Um, Echo Hello world...", commands: true, terminal: true),
                       .text("echo hello world"))
    }
}

final class InsertedBufferTests: XCTestCase {
    func testTrackAndSpacing() {
        var buffer = InsertedBuffer()
        XCTAssertEqual(buffer.spacingBefore("Hello"), "")
        buffer.track("Hello")
        XCTAssertEqual(buffer.spacingBefore("world"), " ")
        buffer.track(" " + "world")
        XCTAssertEqual(buffer.text, "Hello world")
        XCTAssertEqual(buffer.spacingBefore("!"), "")
    }

    func testUndoLastConsumesLastChunkOnly() {
        var buffer = InsertedBuffer()
        buffer.track("Hello")
        buffer.track(" world")
        XCTAssertEqual(buffer.consumeUndoLast(), 6)
        XCTAssertEqual(buffer.text, "Hello")
        XCTAssertEqual(buffer.consumeUndoLast(), 0)
        XCTAssertEqual(buffer.text, "Hello")
    }

    func testDeleteWordRemovesTrailingWhitespaceAndWord() {
        var buffer = InsertedBuffer()
        buffer.track("Hello world ")
        XCTAssertEqual(buffer.consumeDeleteWord(), 6)
        XCTAssertEqual(buffer.text, "Hello ")
        buffer.track("again")
        XCTAssertEqual(buffer.consumeDeleteWord(), 5)
        XCTAssertEqual(buffer.text, "Hello ")
        XCTAssertEqual(buffer.consumeDeleteWord(), 6)
        XCTAssertEqual(buffer.text, "")
    }

    func testBackspaceOnlyDeletesOwnInsertedText() {
        var buffer = InsertedBuffer()
        XCTAssertEqual(buffer.consumeBackspace(), 0)
        buffer.track("abc")
        XCTAssertEqual(buffer.consumeBackspace(), 1)
        XCTAssertEqual(buffer.text, "ab")
        XCTAssertEqual(buffer.consumeUndoLast(), 0)
    }

    func testClearAndTrackEnterNewline() {
        var buffer = InsertedBuffer()
        buffer.track("Hello")
        buffer.track("\n")
        XCTAssertEqual(buffer.spacingBefore("world"), "")
        buffer.clear()
        XCTAssertEqual(buffer.text, "")
        XCTAssertEqual(buffer.spacingBefore("world"), "")
    }
}

final class BubblePlacementTests: XCTestCase {
    private let primary = BubbleScreen(
        frame: BubbleRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: BubbleRect(x: 0, y: 0, width: 1440, height: 875))
    private let secondary = BubbleScreen(
        frame: BubbleRect(x: 1440, y: 0, width: 1920, height: 1080),
        visibleFrame: BubbleRect(x: 1440, y: 0, width: 1920, height: 1055))

    func testScreenSelectionUsesContainingOrNearestScreen() {
        let screens = [primary, secondary]
        XCTAssertEqual(BubblePlacement.screen(containing: BubblePoint(x: 100, y: 100), screens: screens), primary)
        XCTAssertEqual(BubblePlacement.screen(containing: BubblePoint(x: 2500, y: 500), screens: screens), secondary)
        XCTAssertEqual(BubblePlacement.screen(containing: BubblePoint(x: -200, y: 100), screens: screens), primary)
        XCTAssertEqual(BubblePlacement.screen(containing: BubblePoint(x: 4000, y: 100), screens: screens), secondary)
    }

    func testBubbleFrameClampsOnEachDisplay() {
        let screens = [primary, secondary]
        let size = BubbleSize(width: 168, height: 54)
        let onPrimary = BubblePlacement.bubbleFrame(anchor: BubblePoint(x: 1430, y: 30), size: size, screens: screens)
        XCTAssertEqual(onPrimary.maxX, 1436)
        XCTAssertEqual(onPrimary.minY, 4)
        let onSecondary = BubblePlacement.bubbleFrame(anchor: BubblePoint(x: 1470, y: 1060), size: size, screens: screens)
        XCTAssertEqual(onSecondary.minX, 1444)
        XCTAssertEqual(onSecondary.maxY, 1051)
    }

    func testCaptionFlipsBelowAndClampsOnSameDisplay() {
        let screens = [primary, secondary]
        let caption = BubbleSize(width: 360, height: 54)
        let topBubble = BubbleRect(x: 1300, y: 810, width: 168, height: 54)
        let topCaption = BubblePlacement.captionFrame(bubbleFrame: topBubble, size: caption, screens: screens)
        XCTAssertEqual(topCaption.maxY, 800)
        XCTAssertLessThanOrEqual(topCaption.maxX, 1432)
        let bottomBubble = BubbleRect(x: 1700, y: 100, width: 168, height: 54)
        let bottomCaption = BubblePlacement.captionFrame(bubbleFrame: bottomBubble, size: caption, screens: screens)
        XCTAssertEqual(bottomCaption.minY, 164)
        XCTAssertGreaterThanOrEqual(bottomCaption.minX, 1448)
    }
}
