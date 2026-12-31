// SPDX-License-Identifier: GPL-3.0-or-later
// Offline audio loading: 16 kHz mono PCM16 WAV or raw PCM16 to float samples in [-1, 1].

import Foundation

public enum AudioError: Error, CustomStringConvertible {
    case missingFile(String)
    case unsupported(String)
    case invalidWAV(String)

    public var description: String {
        switch self {
        case .missingFile(let path): return "Missing audio file: \(path)"
        case .unsupported(let message): return "Unsupported audio: \(message)"
        case .invalidWAV(let message): return "Invalid WAV: \(message)"
        }
    }
}

public struct AudioBuffer: Sendable {
    public let samples: [Float]
    public let sampleRate: Int

    public init(samples: [Float], sampleRate: Int = 16_000) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    public var duration: Double {
        Double(samples.count) / Double(sampleRate)
    }
}

public enum AudioLoader {
    public static let targetSampleRate = 16_000

    public static func load(path: String) throws -> AudioBuffer {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AudioError.missingFile(path)
        }
        switch url.pathExtension.lowercased() {
        case "wav":
            return try loadWAV(url)
        case "pcm":
            return try loadRawPCM16(url)
        default:
            throw AudioError.unsupported("expected a 16 kHz mono PCM16 .wav or .pcm file")
        }
    }

    public static func samples(fromPCM16 data: Data) -> [Float] {
        let bytes = [UInt8](data)
        var samples: [Float] = []
        samples.reserveCapacity(bytes.count / 2)
        var i = 0
        while i + 1 < bytes.count {
            let raw = UInt16(bytes[i]) | (UInt16(bytes[i + 1]) << 8)
            samples.append(Float(Int16(bitPattern: raw)) / 32_768.0)
            i += 2
        }
        return samples
    }

    public static func loadRawPCM16(_ url: URL) throws -> AudioBuffer {
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw AudioError.unsupported("cannot read \(url.path): \(error.localizedDescription)")
        }
        guard !data.isEmpty else { throw AudioError.unsupported("empty PCM file") }
        return AudioBuffer(samples: samples(fromPCM16: data), sampleRate: targetSampleRate)
    }

    public static func loadWAV(_ url: URL) throws -> AudioBuffer {
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw AudioError.unsupported("cannot read \(url.path): \(error.localizedDescription)")
        }
        let bytes = [UInt8](data)
        guard bytes.count >= 12,
              String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF",
              String(bytes: bytes[8..<12], encoding: .ascii) == "WAVE"
        else { throw AudioError.invalidWAV("missing RIFF/WAVE header") }

        func u16(_ offset: Int) -> UInt16 {
            UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
        }

        var format: UInt16?
        var channels: UInt16?
        var sampleRate: UInt32?
        var bits: UInt16?
        var payload: ArraySlice<UInt8>?

        var offset = 12
        while offset + 8 <= bytes.count {
            let id = String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? ""
            let size = Int(u32(offset + 4))
            let body = offset + 8
            guard size >= 0, body + size <= bytes.count else {
                throw AudioError.invalidWAV("truncated \(id) chunk")
            }
            if id == "fmt " {
                guard size >= 16 else { throw AudioError.invalidWAV("short fmt chunk") }
                format = u16(body)
                channels = u16(body + 2)
                sampleRate = u32(body + 4)
                bits = u16(body + 14)
            } else if id == "data" {
                payload = bytes[body..<(body + size)]
            }
            offset = body + size + (size & 1)
        }

        guard format == 1, let channels, let sampleRate, let bits, let payload else {
            throw AudioError.invalidWAV("expected uncompressed PCM with fmt and data chunks")
        }
        guard channels == 1, sampleRate == UInt32(targetSampleRate), bits == 16 else {
            throw AudioError.unsupported(
                "WAV must be 16 kHz mono PCM16 (got \(sampleRate) Hz, \(channels) ch, \(bits)-bit)")
        }
        return AudioBuffer(samples: samples(fromPCM16: Data(payload)), sampleRate: targetSampleRate)
    }
}
