// SPDX-License-Identifier: GPL-3.0-or-later
// Microphone capture: AVAudioEngine tap -> AVAudioConverter -> 16 kHz mono float chunks (640 samples = 40 ms).
// The engine is started only while dictating and stopped immediately on finish/cancel.

@preconcurrency import AVFoundation
import Foundation
import TinyFlowCore

enum AudioCaptureError: Error, CustomStringConvertible {
    case permissionDenied
    case noInputDevice
    case converterUnavailable
    case engineStartFailed(String)

    var description: String {
        switch self {
        case .permissionDenied: return "Microphone permission required. Open TinyFlow → Permissions."
        case .noInputDevice: return "No microphone input device available."
        case .converterUnavailable: return "Could not configure audio conversion."
        case .engineStartFailed(let reason): return "Microphone unavailable: \(reason)"
        }
    }
}

private final class ConversionInput: @unchecked Sendable {
    private let buffer: AVAudioPCMBuffer
    private var consumed = false

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func take() -> AVAudioPCMBuffer? {
        guard !consumed else { return nil }
        consumed = true
        return buffer
    }
}

private final class AudioTapProcessor: @unchecked Sendable {
    typealias ChunkHandler = @Sendable ([Float], Float) -> Void

    private let converter: AVAudioConverter
    private let targetFormat: AVAudioFormat
    private let chunkSamples: Int
    private let onChunk: ChunkHandler
    private let lock = NSLock()
    private var conversionBuffer: AVAudioPCMBuffer?
    private var residual: [Float] = []
    private var residualHead = 0
    private var stopped = false

    init(targetFormat: AVAudioFormat, converter: AVAudioConverter, onChunk: @escaping ChunkHandler) {
        self.converter = converter
        self.targetFormat = targetFormat
        self.chunkSamples = 640
        self.onChunk = onChunk
        self.residual.reserveCapacity(4096)
    }

    func process(_ buffer: AVAudioPCMBuffer) {
        var readyChunks: [[Float]] = []
        lock.lock()
        if !stopped {
            let ratio = targetFormat.sampleRate / buffer.format.sampleRate
            let needed = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 128
            if needed > 0 {
                let out: AVAudioPCMBuffer?
                if let existing = conversionBuffer, existing.frameCapacity >= needed {
                    existing.frameLength = 0
                    out = existing
                } else {
                    let fresh = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: needed)
                    conversionBuffer = fresh
                    out = fresh
                }
                if let out {
                    var error: NSError?
                    let input = ConversionInput(buffer)
                    let status = converter.convert(to: out, error: &error) { _, outStatus in
                        guard let next = input.take() else {
                            outStatus.pointee = .noDataNow
                            return nil
                        }
                        outStatus.pointee = .haveData
                        return next
                    }
                    if status != .error, out.frameLength > 0, let channel = out.floatChannelData?[0] {
                        residual.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
                        while residual.count - residualHead >= chunkSamples {
                            let end = residualHead + chunkSamples
                            readyChunks.append(Array(residual[residualHead..<end]))
                            residualHead = end
                        }
                        if residualHead >= 4096 || residualHead == residual.count {
                            if residualHead == residual.count {
                                residual.removeAll(keepingCapacity: true)
                            } else {
                                residual.removeFirst(residualHead)
                            }
                            residualHead = 0
                        }
                    }
                }
            }
        }
        lock.unlock()
        for chunk in readyChunks {
            emit(chunk)
        }
    }

    func stop(flush: Bool) {
        lock.lock()
        stopped = true
        let pending: [Float]
        if flush && residualHead < residual.count {
            pending = Array(residual[residualHead..<residual.count])
        } else {
            pending = []
        }
        residual.removeAll(keepingCapacity: false)
        residualHead = 0
        conversionBuffer = nil
        lock.unlock()
        if !pending.isEmpty {
            emit(pending)
        }
    }

    private func emit(_ chunk: [Float]) {
        guard !chunk.isEmpty else { return }
        var sum: Float = 0
        for sample in chunk { sum += sample * sample }
        let rms = sqrt(sum / Float(chunk.count))
        let level = min(1, max(0, rms * 32_768 / 4_500))
        onChunk(chunk, level)
    }
}

@MainActor
protocol DictationAudioSource: AnyObject {
    var onInterruption: ((String) -> Void)? { get set }
    func start(onChunk: @escaping AudioCapture.ChunkHandler) throws
    func stop(flush: Bool)
}

@MainActor
final class AudioCapture: DictationAudioSource {
    typealias ChunkHandler = @Sendable ([Float], Float) -> Void

    private let engine = AVAudioEngine()
    private var processor: AudioTapProcessor?
    private var configObserver: NSObjectProtocol?
    private var running = false
    private var startedAt: TimeInterval = 0
    var onInterruption: ((String) -> Void)?

    var isRunning: Bool { running }

    func start(onChunk: @escaping ChunkHandler) throws {
        stop(flush: false)
        guard MicrophonePermission.isAuthorized else { throw AudioCaptureError.permissionDenied }
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioCaptureError.noInputDevice
        }
        guard let target = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: format, to: target)
        else { throw AudioCaptureError.converterUnavailable }

        let tapProcessor = AudioTapProcessor(
            targetFormat: target, converter: converter, onChunk: onChunk)
        processor = tapProcessor
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTapBlock(tapProcessor))

        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            tapProcessor.stop(flush: false)
            processor = nil
            throw AudioCaptureError.engineStartFailed(error.localizedDescription)
        }
        running = true
        startedAt = ProcessInfo.processInfo.systemUptime
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleConfigurationChange() }
        }
    }

    func stop(flush: Bool = false) {
        if running || processor != nil {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine.reset()
            processor?.stop(flush: flush)
            processor = nil
            running = false
        }
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
            configObserver = nil
        }
    }

    /// Built in a nonisolated context so the realtime audio thread never invokes a MainActor-isolated closure.
    private nonisolated static func makeTapBlock(
        _ processor: AudioTapProcessor
    ) -> (AVAudioPCMBuffer, AVAudioTime) -> Void {
        return { buffer, _ in
            processor.process(buffer)
        }
    }

    private func handleConfigurationChange() {
        // Ignore the notification fired while starting/settling.
        guard running, ProcessInfo.processInfo.systemUptime - startedAt > 0.4 else { return }
        stop(flush: false)
        onInterruption?("Audio input changed. Check your microphone and try again.")
    }
}

enum FileAudioSourceError: Error, CustomStringConvertible {
    case exhausted
    var description: String { "QA audio sequence exhausted." }
}

/// QA source: feeds a 16 kHz mono WAV/PCM file through the same streaming dictation loop in real time,
/// followed by 7 s of silence so auto-finish can be exercised without microphone hardware.
/// With a sequence, each dictation consumes the next file (for consecutive-dictation QA).
@MainActor
final class FileAudioSource: DictationAudioSource {
    var onInterruption: ((String) -> Void)?
    private var queue: [String]
    private let tailSamples: Int
    private var samples: [Float] = []
    private var offset = 0
    private var timer: Timer?
    private var handler: AudioCapture.ChunkHandler?

    init(paths: [String]) {
        self.queue = paths
        let override = ProcessInfo.processInfo.environment["TINYFLOW_AUDIO_TAIL_SECONDS"].flatMap(Double.init)
        let tailSeconds = override.flatMap { $0 >= 0 ? $0 : nil } ?? 7.0
        tailSamples = Int(tailSeconds * 16_000)
    }

    convenience init(path: String) {
        self.init(paths: [path])
    }

    func start(onChunk: @escaping AudioCapture.ChunkHandler) throws {
        guard !queue.isEmpty else { throw FileAudioSourceError.exhausted }
        let path = queue.removeFirst()
        let audio = try AudioLoader.load(path: path)
        // A short leading silence matches natural press-to-speak latency and TinyASR's streaming warm-up.
        let lead = [Float](repeating: 0, count: 4_800)
        samples = lead + audio.samples + [Float](repeating: 0, count: tailSamples)
        offset = 0
        handler = onChunk
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    func stop(flush: Bool) {
        timer?.invalidate()
        timer = nil
        handler = nil
        samples = []
        offset = 0
    }

    private func tick() {
        guard offset < samples.count else {
            timer?.invalidate()
            timer = nil
            return
        }
        let end = min(offset + 640, samples.count)
        let chunk = Array(samples[offset..<end])
        offset = end
        var sum: Float = 0
        for sample in chunk { sum += sample * sample }
        let rms = chunk.isEmpty ? 0 : sqrt(sum / Float(chunk.count))
        let level = min(1, max(0, rms * 32_768 / 4_500))
        handler?(chunk, level)
    }
}
