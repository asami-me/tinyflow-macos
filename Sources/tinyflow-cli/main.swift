// SPDX-License-Identifier: GPL-3.0-or-later
// Offline M0 CLI: import verified packs, decode 16 kHz audio, and run TinyLID.

import Foundation
import TinyFlowASR
import TinyFlowCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func usage() -> Never {
    print("""
    tinyflow-cli — TinyFlow for macOS offline tools

    USAGE
      tinyflow-cli info
      tinyflow-cli import-pack --models <dir> --runtime <dir> --language <code> --file <pack.tzf.gz>
      tinyflow-cli decode --models <dir> --language <code> --audio <file> [options]
      tinyflow-cli lid --models <dir> --audio <file> --candidates <en,ar> [options]
      tinyflow-cli hold --models <dir> --language <code> [--seconds <n>]

    DECODE OPTIONS
      --context <text>   Context-biasing words
      --chunk <n>        Samples per push (default 800)
      --beam <n>         Beam width (default 4)
      --repeat <n>       Decode the same audio n times (default 1)
      --verbose          Print streaming partial previews
      --raw              Print raw TinyASR JSON event arrays

    MODELS
      --models <dir>     Pack/runtime directory (default: ~/Library/Application Support/TinyFlow/Models/<REV>)
      --runtime <dir>    Directory with verified silero_vad.onnx, tinypar.tpar, tinylid.bin
    """)
    exit(2)
}

func parseOptions(_ args: ArraySlice<String>) -> [String: String] {
    var options: [String: String] = [:]
    var iterator = args.makeIterator()
    while let arg = iterator.next() {
        if arg.hasPrefix("--") {
            let key = String(arg.dropFirst(2))
            if key == "verbose" || key == "raw" {
                options[key] = "true"
            } else if let value = iterator.next() {
                options[key] = value
            } else {
                fail("missing value for \(arg)")
            }
        } else {
            fail("unexpected argument: \(arg)")
        }
    }
    return options
}

func modelsRoot(_ options: [String: String]) -> URL {
    if let path = options["models"] { return URL(fileURLWithPath: path, isDirectory: true) }
    return PackStore.defaultRoot()
}

func ensureRuntimeIfNeeded(store: PackStore, options: [String: String]) throws {
    let source = options["runtime"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    try store.ensureRuntime(from: source)
}

func formatMs(_ seconds: Double) -> String {
    String(format: "%.1f", seconds * 1000)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { usage() }
let command = arguments[1]
let rest = arguments.dropFirst(2)

do {
    switch command {
    case "info":
        print("TinyFlow for macOS M0 CLI")
        print("TinyASR C API version: \(TinyASRInfo.version)")
        print("TinyASR pinned revision: c2e03f26442ab2e4b9e14c3919a85eede2f86d84")
        print("Models revision: \(Models.revision)")
        print("Performance cores: \(TinyASRInfo.performanceCoreCount)")
        print("Default models root: \(PackStore.defaultRoot().path)")
        print("Languages: \(Language.all.count), packs: \(PackCatalog.packs.count)")

    case "import-pack":
        let options = parseOptions(rest)
        guard let code = options["language"], let file = options["file"] else { usage() }
        guard let language = Language.byCode(code) else { fail("unknown language code: \(code)") }
        let store = PackStore(root: modelsRoot(options))
        let gzip = URL(fileURLWithPath: file)
        let runtime = options["runtime"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        try store.importPack(language: language, gzipURL: gzip, runtimeDirectory: runtime)
        let pack = store.pack(for: language)
        let verified = try store.verifyPack(name: language.model.name)
        print("pack: \(language.model.name) (\(language.code))")
        print("gzip: \(language.model.bytes) bytes, SHA-256 \(language.model.sha256) [verified]")
        print("installed: \(pack.asrURL.path)")
        print("ready: \(pack.isReady), verifyPack: \(verified.map(String.init) ?? "unknown")")
        if let sidecar = try? String(contentsOf: store.fileURL(language.model.name + ".sha256"), encoding: .utf8) {
            print("extracted SHA-256: \(sidecar.trimmingCharacters(in: .whitespacesAndNewlines))")
        }

    case "decode":
        let options = parseOptions(rest)
        guard let code = options["language"], let audioPath = options["audio"] else { usage() }
        guard let language = Language.byCode(code) else { fail("unknown language code: \(code)") }
        let store = PackStore(root: modelsRoot(options))
        try ensureRuntimeIfNeeded(store: store, options: options)
        let pack = store.pack(for: language)
        guard pack.isReady else { fail("pack not ready: \(pack.asrURL.path) (import it first)") }
        let audio = try AudioLoader.load(path: audioPath)
        let chunk = Int(options["chunk"] ?? "800") ?? 800
        let beam = UInt32(options["beam"] ?? "4") ?? 4
        let repeatCount = max(1, Int(options["repeat"] ?? "1") ?? 1)
        let verbose = options["verbose"] == "true"
        let raw = options["raw"] == "true"
        let context = options["context"] ?? ""

        let loadStart = Date()
        let decoder = try Decoder(pack: pack, beam: beam)
        let loadSeconds = Date().timeIntervalSince(loadStart)
        print("loaded model in \(formatMs(loadSeconds)) ms (threads=\(decoder.model.threads), beam=\(beam))")
        print("audio: \(audio.samples.count) samples, \(String(format: "%.3f", audio.duration)) s, chunk=\(chunk)")
        print("model languages: \(decoder.model.languageCodes.joined(separator: ","))")

        var finalText = ""
        for run in 1...repeatCount {
            var counts: [String: Int] = [:]
            var partialUpdates = 0
            var lastPartial = ""
            let start = Date()
            let text = try decoder.transcribe(
                pcm: audio.samples,
                language: language,
                context: context,
                chunkSize: chunk,
                onPartial: { preview, committed in
                    partialUpdates += 1
                    lastPartial = preview
                    if verbose {
                        print("  partial[\(committed)]: \(preview)")
                    }
                },
                onEvents: { kinds in
                    for kind in kinds { counts[kind, default: 0] += 1 }
                },
                onRawEvents: { json in
                    if raw { print("  raw: \(json)") }
                })
            let seconds = Date().timeIntervalSince(start)
            finalText = text
            let rtf = seconds / max(audio.duration, 0.000_001)
            let events = ["partial", "commit", "replace", "eou"].map { "\($0)=\(counts[$0] ?? 0)" }.joined(separator: " ")
            print("run \(run): decode \(String(format: "%.3f", seconds)) s, RTF \(String(format: "%.3f", rtf)) (x\(String(format: "%.2f", 1 / max(rtf, 0.000_001))) realtime)")
            print("events: \(events), partial updates=\(partialUpdates)")
            if verbose { print("  last partial: \(lastPartial)") }
            print("FINAL: \(text)")
        }
        if finalText.isEmpty { fail("decode produced empty text") }

    case "hold":
        let options = parseOptions(rest)
        guard let code = options["language"] else { usage() }
        guard let language = Language.byCode(code) else { fail("unknown language code: \(code)") }
        let store = PackStore(root: modelsRoot(options))
        try ensureRuntimeIfNeeded(store: store, options: options)
        let pack = store.pack(for: language)
        guard pack.isReady else { fail("pack not ready: \(pack.asrURL.path)") }
        let seconds = max(1, Int(options["seconds"] ?? "3") ?? 3)
        let decoder = try Decoder(pack: pack)
        print("pid=\(ProcessInfo.processInfo.processIdentifier) loaded threads=\(decoder.model.threads) holding \(seconds)s")
        fflush(stdout)
        sleep(UInt32(seconds))

    case "lid":
        let options = parseOptions(rest)
        guard let audioPath = options["audio"], let candidates = options["candidates"] else { usage() }
        let store = PackStore(root: modelsRoot(options))
        try ensureRuntimeIfNeeded(store: store, options: options)
        let audio = try AudioLoader.load(path: audioPath)
        let repeatCount = max(1, Int(options["repeat"] ?? "1") ?? 1)
        let loadStart = Date()
        let detector = try LanguageDetector(
            modelPath: store.fileURL(Models.lid.name).path,
            vadPath: store.fileURL(Models.vad.name).path)
        let loadSeconds = Date().timeIntervalSince(loadStart)
        print("loaded TinyLID in \(formatMs(loadSeconds)) ms (threads=\(detector.threads))")
        print("audio: \(audio.samples.count) samples, \(String(format: "%.3f", audio.duration)) s, candidates=\(candidates)")
        for run in 1...repeatCount {
            let start = Date()
            let result = detector.detect(samples: audio.samples, candidates: candidates)
            let seconds = Date().timeIntervalSince(start)
            if let result {
                print("run \(run): LID \(result.language)|\(String(format: "%.4f", result.probability)) in \(formatMs(seconds)) ms")
            } else {
                print("run \(run): LID no decision (no speech or no candidate) in \(formatMs(seconds)) ms")
            }
        }

    default:
        fail("unknown command: \(command)")
    }
} catch {
    fail("error: \(error)")
}
