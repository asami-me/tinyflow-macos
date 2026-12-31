// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class TranscriptTests: XCTestCase {
    func testCommitPartialAndReplace() throws {
        var transcript = Transcript()
        _ = try transcript.accept(#"[{"type":"commit","words":[{"text":"Hello"},{"text":"world"}]}]"#)
        XCTAssertEqual(transcript.preview(), "Hello world")
        XCTAssertEqual(transcript.committedLength, 11)

        _ = try transcript.accept(#"[{"type":"partial","open":[{"text":"how"}],"tail":[{"text":"are","join":false}]}]"#)
        XCTAssertEqual(transcript.preview(), "Hello world how are")
        XCTAssertEqual(transcript.committedLength, 11)

        _ = try transcript.accept(#"[{"type":"eou","at":1.2,"p":0.3}]"#)
        XCTAssertEqual(transcript.takeEou(), 0.3, accuracy: 0.0001)
        XCTAssertEqual(transcript.takeEou(), 0)

        _ = try transcript.accept(#"[{"type":"replace","words":[{"text":"Hello"},{"text":",","join":true},{"text":"world"},{"text":"\n","join":true}]}]"#)
        XCTAssertEqual(transcript.preview(), "Hello, world\n")
        XCTAssertEqual(transcript.finalText, "Hello, world")
    }

    func testPartialJoinFlagAndUnicodeCommittedLength() throws {
        var transcript = Transcript()
        _ = try transcript.accept(#"[{"type":"commit","words":[{"text":"مرحبا"},{"text":"بالعالم"}]}]"#)
        XCTAssertEqual(transcript.preview(), "مرحبا بالعالم")
        XCTAssertEqual(transcript.committedLength, "مرحبا بالعالم".utf16.count)

        _ = try transcript.accept(#"[{"type":"partial","open":[{"text":"😀","join":true}],"tail":[]}]"#)
        XCTAssertEqual(transcript.preview(), "مرحبا بالعالم😀")

        var second = Transcript()
        _ = try second.accept(#"[{"type":"commit","words":[{"text":"abc"}]}]"#)
        _ = try second.accept(#"[{"type":"partial","open":[{"text":"def","join":true}],"tail":[{"text":"ghi"}]}]"#)
        XCTAssertEqual(second.preview(), "abcdef ghi")
    }

    func testReplaceClearsPartialAndEOUMax() throws {
        var transcript = Transcript()
        _ = try transcript.accept(#"[{"type":"commit","words":[{"text":"draft"}]}]"#)
        _ = try transcript.accept(#"[{"type":"partial","open":[{"text":"live"}],"tail":[]}]"#)
        XCTAssertEqual(transcript.preview(), "draft live")
        _ = try transcript.accept(#"[{"type":"replace","words":[{"text":"final"}]}]"#)
        XCTAssertEqual(transcript.preview(), "final")
        XCTAssertEqual(transcript.finalText, "final")

        _ = try transcript.accept(#"[{"type":"eou","p":0.4},{"type":"eou","p":0.9}]"#)
        XCTAssertEqual(transcript.takeEou(), 0.9, accuracy: 0.0001)
        XCTAssertEqual(transcript.takeEou(), 0)
    }

    func testInvalidJSONThrows() {
        var transcript = Transcript()
        XCTAssertThrowsError(try transcript.accept("not json"))
    }

    func testEventTypesReturned() throws {
        var transcript = Transcript()
        let kinds = try transcript.accept(#"[{"type":"eou","p":0.6},{"type":"commit","words":[]},{"type":"unknown"}]"#)
        XCTAssertEqual(kinds, ["eou", "commit"])
    }
}
