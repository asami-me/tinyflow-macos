// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class InsertionPolicyTests: XCTestCase {
    func testSecureAlwaysWins() {
        XCTAssertEqual(
            InsertionPolicy.classify(role: "AXTextField", subrole: "AXSecureTextField", editable: true),
            .secure)
        XCTAssertEqual(
            InsertionPolicy.classify(role: "AXSecureTextField", subrole: nil, editable: true),
            .secure)
        XCTAssertFalse(InsertionPolicy.shouldFallbackToClipboard(
            role: "AXTextField", subrole: "AXSecureTextField", editable: true, axInsertionSucceeded: false))
    }

    func testEditableClassification() {
        XCTAssertEqual(InsertionPolicy.classify(role: "AXTextArea", subrole: nil, editable: nil), .editable)
        XCTAssertEqual(InsertionPolicy.classify(role: "AXTextField", subrole: nil, editable: false), .editable)
        XCTAssertEqual(InsertionPolicy.classify(role: "AXGroup", subrole: nil, editable: true), .editable)
        XCTAssertEqual(InsertionPolicy.classify(role: "AXButton", subrole: nil, editable: false), .notEditable)
        XCTAssertEqual(InsertionPolicy.classify(role: nil, subrole: nil, editable: nil), .notEditable)
    }

    func testClipboardFallbackOnlyForEditableFailure() {
        XCTAssertTrue(InsertionPolicy.shouldFallbackToClipboard(
            role: "AXTextArea", subrole: nil, editable: true, axInsertionSucceeded: false))
        XCTAssertFalse(InsertionPolicy.shouldFallbackToClipboard(
            role: "AXTextArea", subrole: nil, editable: true, axInsertionSucceeded: true))
        XCTAssertFalse(InsertionPolicy.shouldFallbackToClipboard(
            role: "AXButton", subrole: nil, editable: false, axInsertionSucceeded: false))
    }
}
