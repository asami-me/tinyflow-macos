// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class LiveCaptionTests: XCTestCase {
    func testShortPreviewUnchanged() {
        let out = LiveCaption.tail(preview: "Hello world", committedLength: 5, maxCharacters: 110)
        XCTAssertEqual(out.text, "Hello world")
        XCTAssertEqual(out.committedLength, 5)
    }

    func testLongPreviewKeepsNewestWordsAndAdjustsCommittedLength() {
        let committed = "One two three four five six seven eight nine ten eleven twelve "
        let partial = "thirteen fourteen fifteen"
        let preview = committed + partial
        let out = LiveCaption.tail(preview: preview, committedLength: committed.utf16.count, maxCharacters: 30)
        XCTAssertLessThanOrEqual(out.text.count, 30)
        XCTAssertTrue(out.text.hasSuffix("fifteen"))
        XCTAssertTrue(preview.hasSuffix(out.text))
        XCTAssertEqual(out.committedLength, 0)
        XCTAssertLessThanOrEqual(out.committedLength, out.text.utf16.count)
    }

    func testCommittedLengthClampedWhenWholeCommittedStillInTail() {
        let preview = "committed words stay here and partial text follows at the end"
        let committedLength = "committed words stay here ".utf16.count
        let out = LiveCaption.tail(preview: preview, committedLength: committedLength, maxCharacters: 40)
        XCTAssertLessThanOrEqual(out.committedLength, out.text.utf16.count)
        XCTAssertGreaterThanOrEqual(out.committedLength, 0)
    }

    func testUnicodeCommittedLengthUsesUTF16() {
        let preview = String(repeating: "مرحبا ", count: 10) + "العالم"
        let out = LiveCaption.tail(preview: preview, committedLength: preview.utf16.count - 6, maxCharacters: 25)
        XCTAssertLessThanOrEqual(out.committedLength, out.text.utf16.count)
        XCTAssertGreaterThanOrEqual(out.committedLength, 0)
        XCTAssertTrue(preview.hasSuffix(out.text))
    }
}
