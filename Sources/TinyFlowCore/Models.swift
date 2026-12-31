// SPDX-License-Identifier: GPL-3.0-or-later
// Runtime model catalog, pack verification/import and storage.
// No network APIs live here: packs are downloaded in a browser and imported from a local file.

import CryptoKit
import Foundation
import zlib

public enum Models {
    /// Pinned Hugging Face revision for all `.tzf.gz` language packs.
    public static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    // Bundled Apache-2.0 runtime models, verified against pinned SHA-256 values.
    public static let vad = ModelFile(
        name: "silero_vad.onnx", bytes: 2_204_103,
        sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31")
    public static let para = ModelFile(
        name: "tinypar.tpar", bytes: 809_036,
        sha256: "0a1d94dd4580a67ba3a38946ff66681e2640bf02e411604410a12b6103896ac9")
    public static let lid = ModelFile(
        name: "tinylid.bin", bytes: 4_443_098,
        sha256: "fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc")
    public static let runtimeModels: [ModelFile] = [vad, para, lid]

    /// SHA-256 of unpacked pack files for installs predating checksum sidecars.
    public static let extractedHashes: [String: String] = [
        "ar.tzf": "9d7104277ee5cb5e6e2b66ad135ea1eea841ea43b1eb4108227e1ad47bcfaf41",
        "en-ru-uk.tzf": "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69",
    ]
}

public enum PackError: Error, CustomStringConvertible, LocalizedError {
    case missingFile(String)
    case badSize(String, expected: Int64, actual: Int64)
    case checksumMismatch(String, expected: String, actual: String)
    case decompressionFailed(String)
    case unknownPack(String)
    case io(String)

    public var description: String {
        switch self {
        case .missingFile(let path): return "Missing file: \(path)"
        case .badSize(let name, let expected, let actual):
            return "Unexpected size for \(name): expected \(expected) bytes, got \(actual)"
        case .checksumMismatch(let name, let expected, let actual):
            return "SHA-256 mismatch for \(name): expected \(expected), got \(actual)"
        case .decompressionFailed(let name): return "Could not decompress \(name)"
        case .unknownPack(let name): return "Unknown language pack: \(name)"
        case .io(let message): return "I/O error: \(message)"
        }
    }

    public var errorDescription: String? { description }
}

public struct Pack: Sendable {
    public let root: URL
    public let language: Language

    public init(root: URL, language: Language) {
        self.root = root
        self.language = language
    }

    public var asrURL: URL { root.appendingPathComponent(language.model.name) }
    public var vadURL: URL { root.appendingPathComponent(Models.vad.name) }
    public var paraURL: URL { root.appendingPathComponent(Models.para.name) }
    public var lidURL: URL { root.appendingPathComponent(Models.lid.name) }

    public var isReady: Bool {
        let fm = FileManager.default
        for url in [asrURL, vadURL, paraURL] {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
                  (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0 > 0
            else { return false }
        }
        return true
    }
}

public enum Hashing {
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256(file url: URL) throws -> String {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch {
            throw PackError.io("Cannot read \(url.path): \(error.localizedDescription)")
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data
            do { chunk = try handle.read(upToCount: 65_536) ?? Data() } catch {
                throw PackError.io("Cannot read \(url.path): \(error.localizedDescription)")
            }
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

public struct InstalledPack: Hashable, Sendable, Identifiable {
    public let name: String
    public let bytes: Int64
    public let languages: [Language]

    public var id: String { name }
}

public struct PackStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static func defaultRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TinyFlow/Models/\(Models.revision)", isDirectory: true)
    }

    public func pack(for language: Language) -> Pack {
        Pack(root: root, language: language)
    }

    public func fileURL(_ name: String) -> URL {
        root.appendingPathComponent(name, isDirectory: false)
    }

    /// Installed language packs present on disk, grouped by pack file and sorted by name.
    public func installedPacks() -> [InstalledPack] {
        let grouped = Dictionary(grouping: Language.all, by: { $0.model.name })
        return grouped.compactMap { name, languages in
            let url = fileURL(name)
            guard FileManager.default.fileExists(atPath: url.path),
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0
            else { return nil }
            return InstalledPack(name: name, bytes: Int64(size), languages: languages)
        }.sorted { $0.name < $1.name }
    }

    /// Remove an installed pack and its checksum sidecar.
    public func deletePack(name: String) throws {
        guard PackCatalog.packs.values.contains(where: { $0.name == name }) else {
            throw PackError.unknownPack(name)
        }
        let fm = FileManager.default
        let file = fileURL(name)
        if fm.fileExists(atPath: file.path) {
            do { try fm.removeItem(at: file) } catch {
                throw PackError.io("Cannot delete \(name): \(error.localizedDescription)")
            }
        }
        try? fm.removeItem(at: fileURL(name + ".sha256"))
        try? fm.removeItem(at: fileURL(name + ".sha256.part"))
        try? fm.removeItem(at: fileURL(name + ".part"))
    }

    /// Verify one runtime model file against its pinned size and SHA-256.
    public func verifyRuntime(_ model: ModelFile, in directory: URL? = nil) throws -> Bool {
        let url = (directory ?? root).appendingPathComponent(model.name)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size == model.bytes else { return false }
        return try Hashing.sha256(file: url) == model.sha256
    }

    /// Copy verified runtime models (VAD, TinyPar, TinyLID) beside the language pack if missing or wrong.
    public func ensureRuntime(from sourceDirectory: URL?) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for model in Models.runtimeModels {
            if try verifyRuntime(model) { continue }
            guard let sourceDirectory else {
                throw PackError.missingFile(root.appendingPathComponent(model.name).path)
            }
            let source = sourceDirectory.appendingPathComponent(model.name)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw PackError.missingFile(source.path)
            }
            let size = Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            guard size == model.bytes else {
                throw PackError.badSize(model.name, expected: model.bytes, actual: size)
            }
            let digest = try Hashing.sha256(file: source)
            guard digest == model.sha256 else {
                throw PackError.checksumMismatch(model.name, expected: model.sha256, actual: digest)
            }
            let destination = fileURL(model.name)
            let partial = fileURL(model.name + ".part")
            try? FileManager.default.removeItem(at: partial)
            do {
                try FileManager.default.copyItem(at: source, to: partial)
                try Self.install(partial: partial, at: destination)
            } catch {
                try? FileManager.default.removeItem(at: partial)
                throw PackError.io("Cannot install \(model.name): \(error.localizedDescription)")
            }
        }
    }

    /// True if unpacked pack matches recorded checksum, false on mismatch, nil if no checksum known.
    public func verifyPack(name: String) throws -> Bool? {
        guard PackCatalog.packs.values.contains(where: { $0.name == name }) else { return false }
        let url = fileURL(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size > 0 else { return false }
        let sidecar = fileURL(name + ".sha256")
        let recorded = (try? String(contentsOf: sidecar, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = (recorded?.isEmpty == false ? recorded! : Models.extractedHashes[name])?.lowercased()
        guard let expected else { return nil }
        return try Hashing.sha256(file: url) == expected
    }

    private static func install(partial: URL, at destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: partial)
        } else {
            try FileManager.default.moveItem(at: partial, to: destination)
        }
    }

    /// Import a downloaded `.tzf.gz`: verify gzip size/SHA-256, decompress, verify extracted hash,
    /// atomically install the pack and write its `.sha256` sidecar.
    public func importPack(language: Language, gzipURL: URL, runtimeDirectory: URL?) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try ensureRuntime(from: runtimeDirectory)

        let model = language.model
        let source = gzipURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw PackError.missingFile(source.path)
        }
        let actualSize = Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard actualSize == model.bytes else {
            throw PackError.badSize(source.lastPathComponent, expected: model.bytes, actual: actualSize)
        }
        let gzipDigest = try Hashing.sha256(file: source)
        guard gzipDigest == model.sha256 else {
            throw PackError.checksumMismatch(source.lastPathComponent, expected: model.sha256, actual: gzipDigest)
        }

        let destination = fileURL(model.name)
        let partial = fileURL(model.name + ".part")
        try? FileManager.default.removeItem(at: partial)
        defer { try? FileManager.default.removeItem(at: partial) }

        let gz = gzopen(source.path, "rb")
        guard let gz else { throw PackError.missingFile(source.path) }
        defer { gzclose(gz) }

        FileManager.default.createFile(atPath: partial.path, contents: nil)
        let handle: FileHandle
        do { handle = try FileHandle(forWritingTo: partial) } catch {
            throw PackError.io("Cannot write \(partial.path): \(error.localizedDescription)")
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var extractedSize: Int64 = 0
        while true {
            let n = gzread(gz, &buffer, UInt32(buffer.count))
            if n < 0 {
                throw PackError.decompressionFailed(model.name)
            }
            if n == 0 { break }
            let chunk = Data(buffer[0..<Int(n)])
            hasher.update(data: chunk)
            do { try handle.write(contentsOf: chunk) } catch {
                throw PackError.io("Cannot write \(partial.path): \(error.localizedDescription)")
            }
            extractedSize += Int64(n)
        }
        guard extractedSize > 0 else { throw PackError.decompressionFailed(model.name) }
        let extractedDigest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        if let expected = Models.extractedHashes[model.name], expected != extractedDigest {
            throw PackError.checksumMismatch(model.name, expected: expected, actual: extractedDigest)
        }
        try handle.close()

        do {
            try Self.install(partial: partial, at: destination)
        } catch {
            throw PackError.io("Cannot install \(model.name): \(error.localizedDescription)")
        }
        let sidecar = fileURL(model.name + ".sha256")
        let sidecarPart = fileURL(model.name + ".sha256.part")
        do {
            try Data((extractedDigest + "\n").utf8).write(to: sidecarPart, options: .atomic)
            try Self.install(partial: sidecarPart, at: sidecar)
        } catch {
            try? FileManager.default.removeItem(at: sidecarPart)
            throw PackError.io("Cannot write checksum sidecar: \(error.localizedDescription)")
        }
    }
}
