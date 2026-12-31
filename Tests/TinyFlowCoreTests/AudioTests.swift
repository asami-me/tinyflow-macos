// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import TinyFlowCore

final class AudioTests: XCTestCase {
    private func pcmData(_ values: [Int16]) -> Data {
        var data = Data()
        for value in values {
            let raw = UInt16(bitPattern: value)
            data.append(UInt8(raw & 0xff))
            data.append(UInt8(raw >> 8))
        }
        return data
    }

    private func wavData(_ values: [Int16], sampleRate: UInt32 = 16_000, channels: UInt16 = 1) -> Data {
        let pcm = pcmData(values)
        var data = Data()
        func ascii(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func u16(_ v: UInt16) { data.append(UInt8(v & 0xff)); data.append(UInt8(v >> 8)) }
        func u32(_ v: UInt32) {
            for shift in [0, 8, 16, 24] { data.append(UInt8((v >> UInt32(shift)) & 0xff)) }
        }
        ascii("RIFF"); u32(UInt32(36 + pcm.count)); ascii("WAVE")
        ascii("fmt "); u32(16); u16(1); u16(channels); u32(sampleRate)
        u32(sampleRate * UInt32(channels) * 2); u16(channels * 2); u16(16)
        ascii("data"); u32(UInt32(pcm.count)); data.append(pcm)
        return data
    }

    func testPCM16Conversion() {
        let samples = AudioLoader.samples(fromPCM16: pcmData([0, 16_384, -16_384, -32_768]))
        XCTAssertEqual(samples.count, 4)
        XCTAssertEqual(samples[0], 0, accuracy: 0.0001)
        XCTAssertEqual(samples[1], 0.5, accuracy: 0.0001)
        XCTAssertEqual(samples[2], -0.5, accuracy: 0.0001)
        XCTAssertEqual(samples[3], -1.0, accuracy: 0.0001)
    }

    func testLoadWAV() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("test.wav")
        try wavData([0, 32_767, -32_768]).write(to: url)
        let audio = try AudioLoader.load(path: url.path)
        XCTAssertEqual(audio.sampleRate, 16_000)
        XCTAssertEqual(audio.samples.count, 3)
        XCTAssertEqual(audio.samples[0], 0, accuracy: 0.0001)
        XCTAssertEqual(audio.samples[1], 32_767.0 / 32_768.0, accuracy: 0.0001)
        XCTAssertEqual(audio.duration, 3.0 / 16_000.0, accuracy: 0.000_001)
    }

    func testLoadRawPCMAndRejectUnsupported() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pcm = dir.appendingPathComponent("speech.pcm")
        try pcmData([0, 16_384]).write(to: pcm)
        let audio = try AudioLoader.load(path: pcm.path)
        XCTAssertEqual(audio.samples.count, 2)

        let wav = dir.appendingPathComponent("stereo.wav")
        try wavData([0, 0], sampleRate: 16_000, channels: 2).write(to: wav)
        XCTAssertThrowsError(try AudioLoader.load(path: wav.path))

        let bad = dir.appendingPathComponent("x.aiff")
        try Data().write(to: bad)
        XCTAssertThrowsError(try AudioLoader.load(path: bad.path))
    }
}
