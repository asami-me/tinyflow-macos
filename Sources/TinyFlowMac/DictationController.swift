// SPDX-License-Identifier: GPL-3.0-or-later
// Dictation loop: microphone capture -> streaming TinyASR -> TinyLID auto-language -> auto-finish -> result.
// Inference runs on one dedicated high-QoS serial queue; UI callbacks arrive on the main actor.

import Foundation
import TinyFlowASR
import TinyFlowCore

enum DictationPhase: Equatable, Sendable {
    case idle
    case listening
    case processing
}

@MainActor
protocol DictationControllerDelegate: AnyObject {
    func dictationDidChangePhase(_ controller: DictationController, phase: DictationPhase)
    func dictationDidUpdatePartial(_ controller: DictationController, preview: String, committedLength: Int)
    func dictationDidUpdateLevel(_ controller: DictationController, level: Float)
    func dictationDidChooseLanguage(_ controller: DictationController, language: Language, auto: Bool, switchable: Bool)
    func dictationDidFinish(_ controller: DictationController, text: String)
    func dictationDidFail(_ controller: DictationController, message: String)
}

private struct DictationConfig: Sendable {
    let fixedLanguage: Language
    let detectAuto: Bool
    let orderedAuto: [Language]
    let context: String
    let autoFinish: Bool
}

private enum DictationConstants {
    static let detectFirst = 24_000      // 1.5 s at 16 kHz
    static let detectStep = 8_000        // 0.5 s
    static let detectMax = 80_000        // 5 s before speech
    static let detectAccept: Float = 0.5
    static let detectWait = 64_000       // 4 s after first candidate
    static let detectAudioRMS: Float = 200.0 / 32_768.0
    static let lidMaxSamples = 480_000   // newest 30 s
    static let maxReplaySamples = 960_000 // 60 s
    static let autoFinishSeconds: TimeInterval = 6.0
    static let partialThrottle: TimeInterval = 0.08
    static let maxPendingChunks = 250    // 10 s of 40 ms chunks
    static let idleUnloadSeconds: TimeInterval = 5 * 60
    static let dualCacheMinRAM: UInt64 = 6_000_000_000 // 6 GB
}

private enum DictationEngineEvent: Sendable {
    case level(id: UInt64, level: Float)
    case partial(id: UInt64, preview: String, committedLength: Int)
    case language(id: UInt64, code: String, auto: Bool, switchable: Bool)
    case finished(id: UInt64, text: String)
    case failed(id: UInt64, message: String)
}

private enum DictationEngineError: Error, CustomStringConvertible {
    case blocked
    case packNotReady(Language)
    case message(String)

    var description: String {
        switch self {
        case .blocked:
            return "Speech engine is paused after a crash. Open TinyFlow → Languages & Packs → Reset Speech Engine."
        case .packNotReady(let language):
            return "Import the \(language.label) pack in TinyFlow → Languages & Packs first."
        case .message(let message):
            return message
        }
    }
}

private final class ActiveSession {
    let id: UInt64
    let config: DictationConfig
    var finished = false
    var finishing = false
    var holding = false
    var chosenLanguage: Language?
    var chosenAuto = false
    var lidFailed = false
    var buffered: [[Float]] = []
    var bufferedSamples = 0
    var replay: [[Float]] = []
    var replaySamples = 0
    var consumedSamples = 0
    var nextCheck = DictationConstants.detectFirst
    var speechAt = -1
    var audioSinceCheck = false
    var latestChoice: Language?
    var latestScore: Float = -1
    var lastCheckedConsumed = -1
    var stream: DecoderStream?
    var lastPreview = ""
    var lastCommitted = -1
    var shownPreview = ""
    var shownCommitted = 0
    var postedAt: TimeInterval = 0
    var sawSpeech = false
    var lastActivityAt: TimeInterval = 0

    init(id: UInt64, config: DictationConfig) {
        self.id = id
        self.config = config
    }
}

/// Serial-queue worker owning TinyASR models, streaming sessions and TinyLID.
private final class StreamingEngine: @unchecked Sendable {
    typealias EventHandler = @Sendable (DictationEngineEvent) -> Void

    private let queue = DispatchQueue(label: "org.tinyflow.inference", qos: .userInitiated)
    private let store: PackStore
    private let engineGuard: EngineGuard
    private let eventHandler: EventHandler
    private let stateLock = NSLock()
    private var pendingCounts: [UInt64: Int] = [:]
    private var currentID: UInt64 = 0
    private var session: ActiveSession?
    // Small LRU cache ordered oldest -> most-recently-used (up to 2 packs in Auto-detect on >=6 GB Macs).
    private var decoders: [(key: String, decoder: Decoder)] = []
    private var activeDecoderKey: String?
    private var lid: LanguageDetector?
    private var lidUnavailable = false
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    init(store: PackStore, engineGuard: EngineGuard, eventHandler: @escaping EventHandler) {
        self.store = store
        self.engineGuard = engineGuard
        self.eventHandler = eventHandler
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: queue)
        source.setEventHandler { [weak self] in self?.handleMemoryPressure() }
        source.resume()
        self.memoryPressureSource = source
    }

    deinit {
        memoryPressureSource?.cancel()
    }

    // MARK: Thread-safe entry points

    func begin(id: UInt64, config: DictationConfig, holding: Bool) {
        stateLock.lock()
        pendingCounts.removeValue(forKey: id)
        stateLock.unlock()
        queue.async { [weak self] in self?.handleBegin(id: id, config: config, holding: holding) }
    }

    func setHolding(id: UInt64, holding: Bool) {
        queue.async { [weak self] in
            guard let self, self.currentID == id, let active = self.session, !active.finished else { return }
            active.holding = holding
        }
    }

    func switchLanguage(id: UInt64) {
        queue.async { [weak self] in self?.handleSwitchLanguage(id: id) }
    }

    func push(id: UInt64, samples: [Float], level: Float) {
        stateLock.lock()
        let current = pendingCounts[id] ?? 0
        if current < 0 {
            stateLock.unlock()
            return
        }
        let next = current + 1
        if next > DictationConstants.maxPendingChunks {
            pendingCounts[id] = -1
            stateLock.unlock()
            eventHandler(.failed(id: id, message: "Speech recognition fell behind. Try a shorter recording."))
            return
        }
        pendingCounts[id] = next
        stateLock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            defer { self.decrementPending(id) }
            self.handlePush(id: id, samples: samples, level: level)
        }
    }

    func finish(id: UInt64) {
        queue.async { [weak self] in self?.handleFinish(id: id) }
    }

    func cancel(id: UInt64) {
        clearPending(id)
        queue.async { [weak self] in
            guard let self else { return }
            if self.currentID == id || self.session?.id == id {
                self.session?.stream = nil
                self.session?.replay.removeAll()
                self.session?.buffered.removeAll()
                self.session = nil
                self.activeDecoderKey = nil
                self.currentID = 0
            }
            self.clearPending(id)
        }
    }

    func unloadModels() {
        clearAllPending()
        queue.async { [weak self] in
            guard let self else { return }
            self.currentID = 0
            self.session?.stream = nil
            self.session?.replay.removeAll()
            self.session?.buffered.removeAll()
            self.session = nil
            self.activeDecoderKey = nil
            self.decoders.removeAll()
            self.lid = nil
            self.lidUnavailable = false
            self.clearAllPending()
        }
    }

    private func handleMemoryPressure() {
        if session == nil {
            activeDecoderKey = nil
            decoders.removeAll()
            lid = nil
            lidUnavailable = false
        } else {
            trimDecoders(maxCount: 1)
        }
    }

    private func maxCachedDecoders(forAuto: Bool) -> Int {
        guard forAuto, ProcessInfo.processInfo.physicalMemory >= DictationConstants.dualCacheMinRAM else {
            return 1
        }
        return 2
    }

    private func trimDecoders(maxCount: Int) {
        while decoders.count > maxCount {
            if let victim = decoders.firstIndex(where: { $0.key != activeDecoderKey }) {
                decoders.remove(at: victim)
            } else {
                break
            }
        }
    }

    private func decrementPending(_ id: UInt64) {
        stateLock.lock()
        if let current = pendingCounts[id], current > 0 {
            let next = current - 1
            if next == 0 { pendingCounts.removeValue(forKey: id) } else { pendingCounts[id] = next }
        }
        stateLock.unlock()
    }

    private func clearPending(_ id: UInt64) {
        stateLock.lock()
        pendingCounts.removeValue(forKey: id)
        stateLock.unlock()
    }

    private func clearAllPending() {
        stateLock.lock()
        pendingCounts.removeAll()
        stateLock.unlock()
    }

    private func emit(_ event: DictationEngineEvent) {
        eventHandler(event)
    }

    // MARK: Queue-confined session handling

    private func handleBegin(id: UInt64, config: DictationConfig, holding: Bool) {
        currentID = id
        lidUnavailable = false
        let newSession = ActiveSession(id: id, config: config)
        newSession.holding = holding
        session = newSession
        if !config.detectAuto {
            do {
                try chooseLanguage(newSession, config.fixedLanguage, auto: false)
            } catch {
                fail(newSession, error)
            }
        }
    }

    private func appendReplay(_ active: ActiveSession, samples: [Float]) {
        guard active.config.detectAuto && active.config.orderedAuto.count > 1 else { return }
        active.replay.append(samples)
        active.replaySamples += samples.count
        while active.replay.count > 1 && active.replaySamples > DictationConstants.maxReplaySamples {
            active.replaySamples -= active.replay.removeFirst().count
        }
    }

    private func handlePush(id: UInt64, samples: [Float], level: Float) {
        guard id == currentID, let active = session, !active.finished else { return }
        emit(.level(id: id, level: level))
        if active.chosenLanguage == nil {
            if active.config.detectAuto && !active.lidFailed {
                handleAutoAudio(active, samples: samples)
                return
            }
            do {
                try chooseLanguage(active, active.config.fixedLanguage, auto: false)
            } catch {
                fail(active, error)
                return
            }
        }
        appendReplay(active, samples: samples)
        if let stream = active.stream {
            processChunk(active, stream: stream, samples: samples)
            maybeAutoFinish(active)
        }
    }

    private func handleSwitchLanguage(id: UInt64) {
        guard id == currentID, let active = session, !active.finished, !active.finishing else { return }
        let candidates = active.config.orderedAuto
        guard active.config.detectAuto, candidates.count > 1 else { return }
        let current = active.chosenLanguage ?? active.latestChoice ?? active.config.fixedLanguage
        let idx = candidates.firstIndex(of: current) ?? 0
        let next = candidates[(idx + 1) % candidates.count]

        // Consolidate any pre-detection buffer into replay before re-decoding on the next pack.
        if !active.buffered.isEmpty {
            for chunk in active.buffered { appendReplay(active, samples: chunk) }
            active.buffered.removeAll()
            active.bufferedSamples = 0
        }
        active.stream = nil
        active.lastPreview = ""
        active.lastCommitted = -1
        active.shownPreview = ""
        active.shownCommitted = 0
        active.postedAt = 0

        do {
            let pack = store.pack(for: next)
            guard pack.isReady else { throw DictationEngineError.packNotReady(next) }
            let loadedDecoder = try loadDecoder(for: next, pack: pack, autoMode: true)
            let stream = try loadedDecoder.makeStream(language: next, context: active.config.context)
            active.chosenLanguage = next
            active.chosenAuto = true
            active.stream = stream
            emit(.language(id: active.id, code: next.code, auto: true, switchable: true))
            let chunks = active.replay
            for chunk in chunks {
                processChunk(active, stream: stream, samples: chunk, allowPartial: false)
            }
            active.shownPreview = active.lastPreview
            active.shownCommitted = max(0, active.lastCommitted)
            active.postedAt = ProcessInfo.processInfo.systemUptime
            emit(.partial(id: active.id, preview: active.shownPreview, committedLength: active.shownCommitted))
        } catch {
            fail(active, error)
        }
    }

    private func handleFinish(id: UInt64) {
        guard id == currentID, let active = session, !active.finished else { return }
        active.finishing = true
        if active.chosenLanguage == nil {
            if active.config.detectAuto && !active.lidFailed {
                if active.bufferedSamples > 0 && active.consumedSamples != active.lastCheckedConsumed {
                    if let detected = detectLanguage(active) {
                        active.latestChoice = detected.language
                        active.latestScore = detected.score
                    }
                }
                let choice = active.latestChoice ?? active.config.fixedLanguage
                do {
                    try chooseLanguage(active, choice, auto: active.latestChoice != nil)
                } catch {
                    fail(active, error)
                    return
                }
            } else {
                let fallback = active.latestChoice ?? active.config.fixedLanguage
                do {
                    try chooseLanguage(active, fallback, auto: active.latestChoice != nil)
                } catch {
                    fail(active, error)
                    return
                }
            }
        }
        guard let stream = active.stream else {
            finishSession(active, text: "")
            return
        }
        do {
            let text = try stream.finish()
            finishSession(active, text: text)
        } catch {
            fail(active, error)
        }
    }

    private func finishSession(_ active: ActiveSession, text: String) {
        let id = active.id
        active.finished = true
        active.stream = nil
        active.replay.removeAll()
        active.buffered.removeAll()
        session = nil
        activeDecoderKey = nil
        currentID = 0
        clearPending(id)
        emit(.finished(id: id, text: text))
    }

    private func fail(_ active: ActiveSession, _ error: Error) {
        let message: String
        if let engineError = error as? DictationEngineError {
            message = engineError.description
        } else if let packError = error as? PackError {
            switch packError {
            case .missingFile: message = "Import your language pack in TinyFlow → Languages & Packs first."
            default: message = "Could not load speech engine: \(packError.description)"
            }
        } else if let tinyError = error as? TinyASRError {
            message = "Could not transcribe: \(tinyError.description)"
        } else {
            message = "Could not transcribe. Check your language pack in TinyFlow."
        }
        let id = active.id
        active.finished = true
        active.stream = nil
        active.replay.removeAll()
        active.buffered.removeAll()
        session = nil
        activeDecoderKey = nil
        currentID = 0
        clearPending(id)
        emit(.failed(id: id, message: message))
    }

    // MARK: Language detection and engine loading

    private func handleAutoAudio(_ active: ActiveSession, samples: [Float]) {
        active.buffered.append(samples)
        active.bufferedSamples += samples.count
        active.consumedSamples += samples.count
        if active.bufferedSamples > DictationConstants.maxReplaySamples {
            // Very long pre-detection audio: keep the rolling tail for LID; replay cap keeps memory bounded.
            while active.buffered.count > 1 && active.bufferedSamples > DictationConstants.maxReplaySamples {
                active.bufferedSamples -= active.buffered.removeFirst().count
            }
        }
        if !active.audioSinceCheck {
            var sum: Float = 0
            for sample in samples { sum += sample * sample }
            let rms = samples.isEmpty ? 0 : sqrt(sum / Float(samples.count))
            if rms >= DictationConstants.detectAudioRMS { active.audioSinceCheck = true }
        }
        if active.speechAt < 0 {
            while active.buffered.count > 1 && active.bufferedSamples > DictationConstants.detectMax {
                active.bufferedSamples -= active.buffered.removeFirst().count
            }
        }
        guard active.consumedSamples >= active.nextCheck else { return }
        if active.audioSinceCheck || active.speechAt >= 0 {
            if let detected = detectLanguage(active) {
                active.latestChoice = detected.language
                active.latestScore = detected.score
                if active.speechAt < 0 { active.speechAt = active.consumedSamples }
                let waitedEnough = active.speechAt >= 0
                    && active.consumedSamples - active.speechAt >= DictationConstants.detectWait
                if detected.score >= DictationConstants.detectAccept || waitedEnough {
                    active.lastCheckedConsumed = active.consumedSamples
                    active.audioSinceCheck = false
                    do {
                        try chooseLanguage(active, detected.language, auto: true)
                    } catch {
                        fail(active, error)
                    }
                    return
                }
            } else if active.lidFailed {
                active.lastCheckedConsumed = active.consumedSamples
                let fallback = active.latestChoice ?? active.config.fixedLanguage
                do {
                    try chooseLanguage(active, fallback, auto: active.latestChoice != nil)
                } catch {
                    fail(active, error)
                }
                return
            }
            active.lastCheckedConsumed = active.consumedSamples
            active.audioSinceCheck = false
        }
        active.nextCheck = active.consumedSamples + DictationConstants.detectStep
    }

    private func detectLanguage(_ active: ActiveSession) -> (language: Language, score: Float)? {
        if active.lidFailed || lidUnavailable { return nil }
        if lid == nil {
            do {
                lid = try LanguageDetector(
                    modelPath: store.fileURL(Models.lid.name).path,
                    vadPath: store.fileURL(Models.vad.name).path)
            } catch {
                active.lidFailed = true
                lidUnavailable = true
                return nil
            }
        }
        guard let detector = lid else { return nil }
        let samples = tailSamples(active.buffered, maxCount: DictationConstants.lidMaxSamples)
        guard !samples.isEmpty else { return nil }
        let candidates = active.config.orderedAuto.map(\.code).joined(separator: ",")
        guard let result = detector.detect(samples: samples, candidates: candidates) else { return nil }
        guard let match = matchLanguage(result.language, in: active.config.orderedAuto) else { return nil }
        return (match, result.probability)
    }

    private func matchLanguage(_ code: String, in languages: [Language]) -> Language? {
        if let exact = languages.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }) {
            return exact
        }
        func base(_ value: String) -> String {
            value.split(separator: "-").first?.split(separator: "_").first?.lowercased() ?? value.lowercased()
        }
        let target = base(code)
        return languages.first { base($0.code) == target }
    }

    private func tailSamples(_ chunks: [[Float]], maxCount: Int) -> [Float] {
        var total = 0
        for chunk in chunks { total += chunk.count }
        let wanted = min(total, maxCount)
        guard wanted > 0 else { return [] }
        var pieces: [[Float]] = []
        var remaining = wanted
        for chunk in chunks.reversed() where remaining > 0 {
            if chunk.count <= remaining {
                pieces.append(chunk)
                remaining -= chunk.count
            } else {
                pieces.append(Array(chunk.suffix(remaining)))
                remaining = 0
            }
        }
        var samples: [Float] = []
        samples.reserveCapacity(wanted)
        for piece in pieces.reversed() { samples.append(contentsOf: piece) }
        return samples
    }

    private func chooseLanguage(_ active: ActiveSession, _ language: Language, auto: Bool) throws {
        let pack = store.pack(for: language)
        guard pack.isReady else { throw DictationEngineError.packNotReady(language) }
        let loadedDecoder = try loadDecoder(for: language, pack: pack, autoMode: active.config.detectAuto)
        let stream = try loadedDecoder.makeStream(language: language, context: active.config.context)
        active.chosenLanguage = language
        active.chosenAuto = auto
        active.stream = stream
        let switchable = active.config.detectAuto && active.config.orderedAuto.count > 1
        emit(.language(id: active.id, code: language.code, auto: auto, switchable: switchable))
        let buffered = active.buffered
        active.buffered.removeAll()
        active.bufferedSamples = 0
        for chunk in buffered {
            appendReplay(active, samples: chunk)
            processChunk(active, stream: stream, samples: chunk, allowPartial: !active.finishing)
        }
        if !active.finishing { maybeAutoFinish(active) }
    }

    private func loadDecoder(for language: Language, pack: Pack, autoMode: Bool) throws -> Decoder {
        let key = pack.asrURL.path
        let limit = maxCachedDecoders(forAuto: autoMode)
        if let idx = decoders.firstIndex(where: { $0.key == key }) {
            let entry = decoders.remove(at: idx)
            decoders.append(entry)
            activeDecoderKey = key
            trimDecoders(maxCount: limit)
            return entry.decoder
        }
        trimDecoders(maxCount: max(0, limit - 1))
        if engineGuard.isBlocked { throw DictationEngineError.blocked }
        try engineGuard.markLoading()
        do {
            let loaded = try Decoder(pack: pack)
            engineGuard.clearLoading()
            decoders.append((key: key, decoder: loaded))
            activeDecoderKey = key
            return loaded
        } catch {
            engineGuard.clearLoading()
            throw error
        }
    }

    // MARK: Streaming and auto-finish

    private func processChunk(_ active: ActiveSession, stream: DecoderStream, samples: [Float],
                              allowPartial: Bool = true) {
        guard let update = try? stream.push(samples) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let changed = update.preview != active.lastPreview || update.committedLength != active.lastCommitted
        if changed {
            active.lastPreview = update.preview
            active.lastCommitted = update.committedLength
            if active.config.autoFinish { active.lastActivityAt = now }
            if !update.preview.isEmpty || update.committedLength > 0 { active.sawSpeech = true }
        }
        guard allowPartial else { return }
        let committedChanged = update.committedLength != active.shownCommitted
        if (update.preview != active.shownPreview || committedChanged)
            && (now - active.postedAt >= DictationConstants.partialThrottle
                || update.preview.isEmpty || committedChanged) {
            active.shownPreview = update.preview
            active.shownCommitted = update.committedLength
            active.postedAt = now
            emit(.partial(id: active.id, preview: update.preview, committedLength: update.committedLength))
        }
    }

    private func maybeAutoFinish(_ active: ActiveSession) {
        guard active.config.autoFinish, !active.finishing, !active.holding, active.sawSpeech,
              let stream = active.stream else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - active.lastActivityAt >= DictationConstants.autoFinishSeconds else { return }
        active.finishing = true
        do {
            let text = try stream.finish()
            finishSession(active, text: text)
        } catch {
            fail(active, error)
        }
    }
}

@MainActor
final class DictationController {
    weak var delegate: DictationControllerDelegate?
    var log: ((String) -> Void)?

    private let preferences: Preferences
    private let engineGuard: EngineGuard
    private let capture = AudioCapture()
    private let fileSource: FileAudioSource?
    private var activeSource: (any DictationAudioSource)?
    private lazy var engine: StreamingEngine = {
        StreamingEngine(store: preferences.store, engineGuard: engineGuard) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }()

    private(set) var phase: DictationPhase = .idle
    private(set) var activeLanguage: Language?
    private(set) var activeAuto = false
    private var generation: UInt64 = 0
    private var idleUnloadTimer: Timer?
    private var maxRecordingTimer: Timer?
    private(set) var lastFinishWasLimit = false

    init(preferences: Preferences, engineGuard: EngineGuard) {
        self.preferences = preferences
        self.engineGuard = engineGuard
        let args = CommandLine.arguments
        let environment = ProcessInfo.processInfo.environment
        var audioPaths: [String] = []
        if let sequencePath = environment["TINYFLOW_AUDIO_SEQUENCE"], !sequencePath.isEmpty,
           let contents = try? String(contentsOfFile: sequencePath, encoding: .utf8) {
            audioPaths = contents.split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        if audioPaths.isEmpty, let audioFile = environment["TINYFLOW_AUDIO_FILE"], !audioFile.isEmpty {
            audioPaths = [audioFile]
        }
        if let index = args.firstIndex(of: "--audio-file"), index + 1 < args.count {
            audioPaths = [args[index + 1]]
        }
        fileSource = audioPaths.isEmpty ? nil : FileAudioSource(paths: audioPaths)
        capture.onInterruption = { [weak self] message in
            self?.failAndReset(message)
        }
        fileSource?.onInterruption = { [weak self] message in
            self?.failAndReset(message)
        }
    }

    /// Validate pack/permission prerequisites without opening the microphone or changing phase.
    func preflight() -> Bool {
        if let error = startPreconditionError() {
            failAndReset(error)
            return false
        }
        return true
    }

    private func startPreconditionError() -> String? {
        guard buildConfig() != nil else {
            return "Import a language pack in TinyFlow → Languages & Packs first."
        }
        if fileSource == nil, !MicrophonePermission.isAuthorized {
            return AudioCaptureError.permissionDenied.description
        }
        return nil
    }

    /// Start microphone capture + streaming decode. Returns false and reports an error if prerequisites fail.
    @discardableResult
    func start(holding: Bool = false) -> Bool {
        guard phase == .idle else { return false }
        guard preferences.enabled else { return false }
        if let error = startPreconditionError() {
            failAndReset(error)
            return false
        }
        guard let config = buildConfig() else {
            failAndReset("Import a language pack in TinyFlow → Languages & Packs first.")
            return false
        }
        let source: any DictationAudioSource = fileSource ?? capture
        cancelIdleUnloadTimer()
        lastFinishWasLimit = false
        generation &+= 1
        let id = generation
        activeLanguage = config.fixedLanguage
        activeAuto = config.detectAuto
        setPhase(.listening)
        engine.begin(id: id, config: config, holding: holding)
        let engine = self.engine
        activeSource = source
        do {
            try source.start { samples, level in
                engine.push(id: id, samples: samples, level: level)
            }
        } catch {
            cancelRecordingLimit()
            generation &+= 1
            activeSource = nil
            engine.cancel(id: id)
            setPhase(.idle)
            scheduleIdleUnload()
            let message = (error as? AudioCaptureError)?.description ?? "\(error)"
            log?("capture failed: \(message)")
            delegate?.dictationDidFail(self, message: message)
            return false
        }
        scheduleRecordingLimit()
        log?("dictation started (auto=\(config.detectAuto), autoFinish=\(config.autoFinish), contextChars=\(config.context.count))")
        return true
    }

    private func scheduleRecordingLimit() {
        maxRecordingTimer?.invalidate()
        let override = ProcessInfo.processInfo.environment["TINYFLOW_MAX_RECORDING_SECONDS"].flatMap(Double.init)
        let interval = override.flatMap { $0 > 0 ? $0 : nil } ?? 300
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.recordingLimitReached() }
        }
        RunLoop.main.add(timer, forMode: .common)
        maxRecordingTimer = timer
    }

    private func recordingLimitReached() {
        guard phase == .listening else { return }
        lastFinishWasLimit = true
        log?("recording limit reached")
        finish()
    }

    private func cancelRecordingLimit() {
        maxRecordingTimer?.invalidate()
        maxRecordingTimer = nil
    }

    func finish() {
        guard phase == .listening else { return }
        cancelRecordingLimit()
        let id = generation
        setPhase(.processing)
        activeSource?.stop(flush: true)
        activeSource = nil
        engine.finish(id: id)
        log?("dictation finishing")
    }

    func cancel() {
        guard phase != .idle else { return }
        cancelRecordingLimit()
        let id = generation
        generation &+= 1
        activeSource?.stop(flush: false)
        activeSource = nil
        engine.cancel(id: id)
        setPhase(.idle)
        scheduleIdleUnload()
        log?("dictation cancelled")
    }

    func setHolding(_ holding: Bool) {
        guard phase == .listening else { return }
        engine.setHolding(id: generation, holding: holding)
    }

    func switchLanguage() {
        guard phase == .listening, activeAuto else { return }
        engine.switchLanguage(id: generation)
    }

    func unloadModels() {
        if phase != .idle { cancel() }
        cancelRecordingLimit()
        cancelIdleUnloadTimer()
        engine.unloadModels()
        log?("dictation models unloaded")
    }

    private func buildConfig() -> DictationConfig? {
        let selected = preferences.selectedLanguage
        let auto = preferences.isAuto
        let autoLanguages = auto ? preferences.autoLanguages() : []
        let store = preferences.store
        let fixed: Language
        if autoLanguages.count == 1 {
            fixed = autoLanguages[0]
        } else if auto {
            if store.pack(for: selected).isReady && autoLanguages.contains(selected) {
                fixed = selected
            } else {
                fixed = autoLanguages.first ?? selected
            }
        } else {
            fixed = selected
        }
        guard store.pack(for: fixed).isReady else { return nil }

        var orderedAuto: [Language] = []
        if auto && autoLanguages.count > 1 {
            var seen = Set<String>()
            let candidates = ([selected].filter { autoLanguages.contains($0) } + autoLanguages)
            for language in candidates where seen.insert(language.lidKey).inserted {
                orderedAuto.append(language)
            }
        }
        let detect = auto && orderedAuto.count > 1 && Set(orderedAuto.map(\.lidKey)).count > 1
        return DictationConfig(
            fixedLanguage: fixed,
            detectAuto: detect,
            orderedAuto: orderedAuto,
            context: preferences.contextWords,
            autoFinish: preferences.autoFinish)
    }

    private func handle(_ event: DictationEngineEvent) {
        switch event {
        case .level(let id, let level):
            guard id == generation, phase == .listening else { return }
            delegate?.dictationDidUpdateLevel(self, level: level)
        case .partial(let id, let preview, let committedLength):
            guard id == generation else { return }
            delegate?.dictationDidUpdatePartial(self, preview: preview, committedLength: committedLength)
        case .language(let id, let code, let auto, let switchable):
            guard id == generation else { return }
            if let language = Language.byCode(code) {
                activeLanguage = language
                activeAuto = auto
                log?("language=\(language.code) auto=\(auto)")
                delegate?.dictationDidChooseLanguage(self, language: language, auto: auto, switchable: switchable)
            }
        case .finished(let id, let text):
            guard id == generation else { return }
            cancelRecordingLimit()
            generation &+= 1
            activeSource?.stop(flush: false)
            activeSource = nil
            setPhase(.idle)
            scheduleIdleUnload()
            log?("dictation finished chars=\(text.count)")
            delegate?.dictationDidFinish(self, text: text)
        case .failed(let id, let message):
            guard id == generation else { return }
            cancelRecordingLimit()
            generation &+= 1
            engine.cancel(id: id)
            activeSource?.stop(flush: false)
            activeSource = nil
            setPhase(.idle)
            scheduleIdleUnload()
            log?("dictation failed: \(message)")
            delegate?.dictationDidFail(self, message: message)
        }
    }

    private func failAndReset(_ message: String) {
        cancelRecordingLimit()
        activeSource?.stop(flush: false)
        activeSource = nil
        if phase != .idle {
            let id = generation
            generation &+= 1
            engine.cancel(id: id)
            setPhase(.idle)
            scheduleIdleUnload()
        }
        log?("dictation failed: \(message)")
        delegate?.dictationDidFail(self, message: message)
    }

    private func setPhase(_ next: DictationPhase) {
        guard phase != next else { return }
        phase = next
        delegate?.dictationDidChangePhase(self, phase: next)
    }

    private func scheduleIdleUnload() {
        idleUnloadTimer?.invalidate()
        let override = ProcessInfo.processInfo.environment["TINYFLOW_IDLE_UNLOAD_SECONDS"].flatMap(Double.init)
        let interval = override.flatMap { $0 > 0 ? $0 : nil } ?? DictationConstants.idleUnloadSeconds
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.unloadModels() }
        }
        RunLoop.main.add(timer, forMode: .common)
        idleUnloadTimer = timer
    }

    private func cancelIdleUnloadTimer() {
        idleUnloadTimer?.invalidate()
        idleUnloadTimer = nil
    }
}
