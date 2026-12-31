// SPDX-License-Identifier: GPL-3.0-or-later
// Streaming decode wrapper: chunks -> TinyASR events -> Transcript state -> final text.

import Foundation
import TinyFlowCore

public final class Decoder {
    public let model: TinyASRModel
    public let beam: UInt32

    public init(pack: Pack, threads: Int? = nil, beam: UInt32 = 4) throws {
        self.model = try TinyASRModel(
            asrPath: pack.asrURL.path,
            vadPath: pack.vadURL.path,
            paraPath: pack.paraURL.path,
            threads: threads)
        self.beam = beam
    }

    public func transcribe(
        pcm: [Float],
        language: Language,
        context: String = "",
        chunkSize: Int = 800,
        onPartial: (String, Int) -> Void = { _, _ in },
        onEou: (Float) -> Void = { _ in },
        onEvents: ([String]) -> Void = { _ in },
        onRawEvents: (String) -> Void = { _ in }
    ) throws -> String {
        precondition(chunkSize > 0, "chunkSize must be positive")
        let session = try model.makeSession(language: language.code, beam: beam)
        if !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            session.setContext(context)
        }
        var transcript = Transcript()
        var shownPreview = ""
        var shownCommitted = 0
        var offset = 0
        while offset < pcm.count {
            let end = min(offset + chunkSize, pcm.count)
            let chunk = Array(pcm[offset..<end])
            offset = end
            guard let json = session.push(chunk) else { continue }
            onRawEvents(json)
            let kinds = try transcript.accept(json)
            onEvents(kinds)
            let eou = transcript.takeEou()
            if eou > 0.5 { onEou(eou) }
            let preview = transcript.preview()
            let committed = transcript.committedLength
            if preview != shownPreview || committed != shownCommitted {
                shownPreview = preview
                shownCommitted = committed
                onPartial(preview, committed)
            }
        }
        guard let finalJSON = session.finish() else { throw TinyASRError.missingResult }
        onRawEvents(finalJSON)
        onEvents(try transcript.accept(finalJSON))
        _ = transcript.takeEou()
        return transcript.finalText
    }
}
