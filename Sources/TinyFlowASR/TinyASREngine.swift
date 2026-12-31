// SPDX-License-Identifier: GPL-3.0-or-later
// Swift bridge to the pinned Apache-2.0 TinyASR C API (tinyasr.h + tinylid.h).

import CTinyASR
import Dispatch
import Foundation
import TinyFlowCore

public enum TinyASRError: Error, CustomStringConvertible {
    case loadFailed(String)
    case sessionFailed(String)
    case lidLoadFailed
    case missingResult

    public var description: String {
        switch self {
        case .loadFailed(let reason): return "Could not load TinyASR models: \(reason)"
        case .sessionFailed(let reason): return "Could not start TinyASR session: \(reason)"
        case .lidLoadFailed: return "Could not load TinyLID models"
        case .missingResult: return "TinyASR returned no result"
        }
    }
}

public enum TinyASRInfo {
    public static var version: UInt32 { tinyasr_version() }

    /// Performance-core count from hw.perflevel0.physicalcpu, falling back to active processors.
    public static var performanceCoreCount: Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0, value > 0 {
            return Int(value)
        }
        return max(1, ProcessInfo.processInfo.activeProcessorCount)
    }
}

private func cString(_ buffer: [CChar]) -> String {
    buffer.withUnsafeBufferPointer { raw in
        guard let base = raw.baseAddress else { return "" }
        return String(cString: base)
    }
}

/// Shared GCD parallel_for callback matching tinyasr_parallel_for / tinylid_parallel_for.
/// Lets cached TinyASR models and TinyLID share Apple's GCD performance workqueue with zero extra threads.
private func gcdParallelFor(
    _ user: UnsafeMutableRawPointer?,
    _ count: Int,
    _ task: (@convention(c) (UnsafeMutableRawPointer?, Int) -> Void)?,
    _ ctx: UnsafeMutableRawPointer?
) {
    guard let task, count > 0 else { return }
    let ctxAddress = UInt(bitPattern: ctx)
    DispatchQueue.concurrentPerform(iterations: count) { index in
        task(UnsafeMutableRawPointer(bitPattern: ctxAddress), index)
    }
}

public final class TinyASRModel {
    private let pointer: OpaquePointer
    public let threads: Int

    public init(asrPath: String, vadPath: String, paraPath: String? = nil, threads: Int? = nil) throws {
        var error = [CChar](repeating: 0, count: 512)
        let loaded = asrPath.withCString { asr in
            vadPath.withCString { vad in
                tinyasr_load_file(asr, vad, &error, error.count)
            }
        }
        guard let loaded else {
            throw TinyASRError.loadFailed(cString(error))
        }
        if let paraPath {
            let ok = paraPath.withCString { para in
                tinyasr_set_para_file(loaded, para, &error, error.count)
            }
            if ok == 0 {
                tinyasr_free(loaded)
                throw TinyASRError.loadFailed(cString(error))
            }
        }
        let count = max(1, min(4, threads ?? TinyASRInfo.performanceCoreCount))
        if count > 1 {
            tinyasr_set_parallel_for(loaded, gcdParallelFor, nil, UInt32(count))
        } else {
            tinyasr_set_threads(loaded, 1)
        }
        self.pointer = loaded
        self.threads = count
    }

    deinit {
        tinyasr_free(pointer)
    }

    public var languageCodes: [String] {
        let count = tinyasr_lang_count(pointer)
        var codes: [String] = []
        for i in 0..<count {
            if let raw = tinyasr_lang(pointer, i) {
                codes.append(String(cString: raw))
            }
        }
        return codes
    }

    public var chunkMilliseconds: Int {
        Int(tinyasr_chunk_ms(pointer))
    }

    public func makeSession(language: String, beam: UInt32 = 4, lowCpu: Bool = true) throws -> TinyASRSession {
        var error = [CChar](repeating: 0, count: 512)
        let session = language.withCString { lang in
            tinyasr_session_new(pointer, lang, nil, beam, lowCpu ? 1 : 0, &error, error.count)
        }
        guard let session else {
            throw TinyASRError.sessionFailed(cString(error))
        }
        return TinyASRSession(pointer: session, model: self)
    }
}

public final class TinyASRSession {
    private let pointer: OpaquePointer
    private let model: TinyASRModel

    fileprivate init(pointer: OpaquePointer, model: TinyASRModel) {
        self.pointer = pointer
        self.model = model
    }

    deinit {
        tinyasr_session_free(pointer)
    }

    public func setContext(_ text: String?) {
        guard let text, !text.isEmpty else {
            tinyasr_session_set_context(pointer, nil, nil, nil, 0)
            return
        }
        text.withCString { raw in
            tinyasr_session_set_context(pointer, raw, nil, nil, 0)
        }
    }

    /// Push 16 kHz mono float samples; returns the JSON event array owned/copied as a String.
    public func push(_ samples: [Float]) -> String? {
        guard !samples.isEmpty else { return nil }
        let result = samples.withUnsafeBufferPointer { buffer in
            tinyasr_session_push(pointer, buffer.baseAddress, samples.count)
        }
        return result.map { String(cString: $0) }
    }

    public func finish() -> String? {
        tinyasr_session_finish(pointer).map { String(cString: $0) }
    }
}

public final class LanguageDetector {
    private let pointer: OpaquePointer
    public let threads: Int

    public init(modelPath: String, vadPath: String, threads: Int? = nil) throws {
        let modelData: Data
        let vadData: Data
        do {
            modelData = try Data(contentsOf: URL(fileURLWithPath: modelPath))
            vadData = try Data(contentsOf: URL(fileURLWithPath: vadPath))
        } catch {
            throw TinyASRError.loadFailed("cannot read TinyLID/VAD files: \(error.localizedDescription)")
        }
        let loaded: OpaquePointer? = modelData.withUnsafeBytes { modelBytes in
            vadData.withUnsafeBytes { vadBytes in
                guard let modelBase = modelBytes.bindMemory(to: UInt8.self).baseAddress,
                      let vadBase = vadBytes.bindMemory(to: UInt8.self).baseAddress,
                      let lid = tinylid_load(modelBase, modelBytes.count)
                else { return nil }
                if tinylid_set_vad(lid, vadBase, vadBytes.count) != 0 {
                    tinylid_free(lid)
                    return nil
                }
                return lid
            }
        }
        guard let loaded else { throw TinyASRError.lidLoadFailed }
        let count = max(1, min(4, threads ?? TinyASRInfo.performanceCoreCount))
        if count > 1 {
            tinylid_set_parallel_for(loaded, gcdParallelFor, nil, UInt32(count))
        } else {
            tinylid_set_threads(loaded, 1)
        }
        self.pointer = loaded
        self.threads = count
    }

    deinit {
        tinylid_free(pointer)
    }

    public func detect(samples: [Float], sampleRate: UInt32 = 16_000,
                       candidates: String) -> (language: String, probability: Float)? {
        guard !samples.isEmpty else { return nil }
        let count = min(samples.count, 480_000) // TinyLID uses at most 30 s at 16 kHz.
        var langOut = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let result: Int32 = samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return 0 }
            return candidates.withCString { cand in
                tinylid_detect(pointer, base, count, cand, &langOut, langOut.count, &probability)
            }
        }
        guard result == 1 else { return nil }
        return (cString(langOut), probability)
    }
}
