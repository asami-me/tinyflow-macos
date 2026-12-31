// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class ModelsTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TinyFlowCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testCatalogIntegrity() {
        XCTAssertEqual(Models.revision, "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239")
        XCTAssertEqual(PackCatalog.packs.count, 37)
        XCTAssertEqual(Language.all.count, 94)
        XCTAssertEqual(Set(Language.all.map(\.code)).count, Language.all.count)
        for language in Language.all {
            XCTAssertNotNil(PackCatalog.packs[language.packKey], "missing pack for \(language.code)")
            XCTAssertFalse(language.label.isEmpty)
            XCTAssertFalse(language.nativeName.isEmpty)
        }
        XCTAssertEqual(Language.en.model.name, "en-ru-uk.tzf")
        XCTAssertEqual(Language.ar.model.name, "ar.tzf")
        XCTAssertEqual(PackCatalog.packs["ar"]?.bytes, 31_288_180)
        XCTAssertEqual(PackCatalog.packs["en-ru-uk"]?.bytes, 33_400_935)
        XCTAssertEqual(Models.vad.bytes, 2_204_103)
        XCTAssertEqual(Models.para.bytes, 809_036)
        XCTAssertEqual(Models.lid.bytes, 4_443_098)
    }

    func testLanguageHelpers() {
        XCTAssertEqual(Language.en.lidKey, "en")
        XCTAssertEqual(Language.byCode("ar-EG")?.lidKey, "ar")
        XCTAssertTrue(Language.en.supportsFillerRemoval)
        XCTAssertTrue(Language.ar.supportsFillerRemoval)
        XCTAssertFalse(Language.byCode("fr")!.supportsFillerRemoval)
        XCTAssertEqual(Language.byCode("ku-Kurmanji")?.lidKey, "ku-kurmanji")
        XCTAssertEqual(Language.byCode("ku-Sorani")?.lidKey, "ku-sorani")
        XCTAssertEqual(Language.byCode("sr_latn")?.lidKey, "sr")
        XCTAssertEqual(Language.en.badge, "EN")
        XCTAssertEqual(Language.byCode("ar-EG")?.badge, "AR")
        XCTAssertEqual(Language.byCode("ku-Kurmanji")?.badge, "KU-K")
        XCTAssertEqual(Language.byCode("ku-Sorani")?.badge, "KU-S")
        XCTAssertEqual(Language.byCode("zh-Hans")?.badge, "ZH")
        XCTAssertTrue(Language.byCode("en")!.matches("english"))
        XCTAssertTrue(Language.byCode("ar")!.matches("arab"))
    }

    func testVerifyPackSidecarAndFallback() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PackStore(root: root)
        let payload = Data("not-a-real-pack".utf8)
        try payload.write(to: root.appendingPathComponent("ar.tzf"))

        // Missing file is false; existing file with no known checksum is nil.
        XCTAssertEqual(try store.verifyPack(name: "el.tzf"), false)
        try payload.write(to: root.appendingPathComponent("el.tzf"))
        XCTAssertNil(try store.verifyPack(name: "el.tzf"))
        XCTAssertEqual(try store.verifyPack(name: "unknown.tzf"), false)

        // No sidecar: falls back to the pinned extracted hash (mismatch => false).
        XCTAssertEqual(try store.verifyPack(name: "ar.tzf"), false)

        let digest = Hashing.sha256(payload)
        try Data((digest + "\n").utf8).write(to: root.appendingPathComponent("ar.tzf.sha256"))
        XCTAssertEqual(try store.verifyPack(name: "ar.tzf"), true)
        try Data("wrong\n".utf8).write(to: root.appendingPathComponent("ar.tzf.sha256"))
        XCTAssertEqual(try store.verifyPack(name: "ar.tzf"), false)
    }

    func testImportRejectsBadGzipSize() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let gz = root.appendingPathComponent("bad.tzf.gz")
        try Data("too small".utf8).write(to: gz)
        let store = PackStore(root: root)
        XCTAssertThrowsError(try store.importPack(language: .en, gzipURL: gz, runtimeDirectory: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("en-ru-uk.tzf").path))
    }

    func testRuntimeVerificationRejectsWrongSize() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PackStore(root: root)
        try Data([1, 2, 3]).write(to: root.appendingPathComponent(Models.vad.name))
        XCTAssertFalse(try store.verifyRuntime(Models.vad))
    }
}
