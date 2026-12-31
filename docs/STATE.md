# Project State, M0 Results & Build Log

Last updated: **2026-12-31** — M0 technical spike complete.

## Current snapshot

| Item | Value |
| :--- | :--- |
| Public repo | https://github.com/asami-me/tinyflow-macos |
| License | GPL-3.0-or-later (fresh Swift/AppKit code; Apache-2.0 TinyASR notices preserved) |
| Status | **M0 complete; M1 (shell & models) next** |
| Milestone doc | [PLAN.md](PLAN.md) · [ARCHITECTURE.md](ARCHITECTURE.md) |
| Toolchain | macOS 27.3.1 (Apple M4, 16 GB), Xcode 26.3.0, Swift 6.2.4, Cargo 1.100.0, Rust target `aarch64-apple-darwin` |
| Pinned TinyASR | `c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0, C API version 10) |
| Pinned models | Hugging Face rev `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239` |
| Unit tests | 16 tests in `Tests/TinyFlowCoreTests`, all passing |
| Local CI | `./scripts/ci.sh` green (TinyASR build, tests, release build, app bundle/sign, LSUIElement, resources, no-network scan) |
| App signing | Ad-hoc (`codesign --sign -`); `TINYFLOW_SIGN_IDENTITY` supported for a real identity |

## M0 deliverables

- **SwiftPM skeleton** at repo root: `CTinyASR` (vendored public headers + static link), `TinyFlowCore`
  (pure Swift models/packs/transcript/audio/policy), `TinyFlowASR` (engine/session/decoder/TinyLID
  bridge), `TinyFlowMac` (menu-bar AppKit shell), `tinyflow-cli` (M0 offline CLI).
- **TinyASR arm64 static link:** `scripts/build-tinyasr.sh` sparse-checks out the pinned revision
  into git-ignored `build/tinyasr/`, verifies clean tree + header equality, runs
  `cargo build --release --lib --features c-api --target aarch64-apple-darwin`, copies
  `libtinyasr.a` (22 MB, arm64) to `build/tinyasr/lib/`. Links into the CLI and bare app.
- **Verified pack import + real decode:** `tinyflow-cli import-pack` enforces gzip size/SHA-256,
  zlib-decompresses, verifies known extracted hashes, atomically installs and writes a sidecar.
  Packs live only in `~/Library/Application Support/TinyFlow/Models/<REV>/` (git-ignored; not in
  repo). `say` + `afconvert` generated fixtures decode with streaming events and correct text.
- **Bare menu-bar insertion proof:** `TinyFlow.app` (`LSUIElement=true`, status item, no Dock icon)
  with AX-first insertion (`kAXSelectedTextAttribute`; reads only role/subrole/editability),
  clipboard+⌘V fallback with pasteboard snapshot/restore, and fail-closed secure-field rejection.
- **Docs:** `README.md`, `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/STATE.md`, `NOTICE`,
  `third_party/TinyASR-LICENSE.txt`.
- **Build tooling:** `scripts/{build-tinyasr,prepare-runtime-models,build-app,make-test-audio,ci}.sh`.

## M0 measurements (Apple M4, arm64, release)

| Metric | Result |
| :--- | :--- |
| App bundle size (`build/TinyFlow.app`) | 9,029,898 bytes (~8.61 MiB; includes 7,456,237 B runtime models) |
| App executable size (`TinyFlowMac`) | 1,520,528 bytes (~1.45 MiB) |
| CLI executable size (`tinyflow-cli`) | 1,452,768 bytes (~1.39 MiB) |
| TinyASR static lib (build-only) | 22 MB `libtinyasr.a` (linked statically, not shipped separately) |
| Runtime models | `silero_vad.onnx` 2,204,103 B · `tinypar.tpar` 809,036 B · `tinylid.bin` 4,443,098 B |
| Model load time (en pack, threads=4, beam=4) | median 72.9 ms over 5 runs (cold first run 121.2 ms; earlier runs 73–141 ms) |
| English decode (`say` Samantha, 4.296 s) | RTF **0.077–0.088** (≈11.4–12.9× realtime); median 0.078 |
| Arabic decode (`say` Majed, 7.729 s) | RTF **0.092–0.093** (≈10.8–10.9× realtime); median 0.092 |
| Long paragraph decode (21.618 s, >300 chars) | RTF 0.089 (≈11.2× realtime); exercises TinyPar `replace` |
| TinyLID load / detect | load 12.1 ms; en detected `en|0.7070` in 8.8–9.2 ms; ar `ar|0.9528` in 15.7–16.0 ms |
| RSS — CLI baseline (`info`, no model) | max RSS 3,997,696 B (~3.8 MiB) |
| RSS — CLI model loaded, idle (`hold`) | 73,248 KiB (~71.5 MiB) |
| RSS — CLI decode peak | max RSS 121,929,728 B (~116.3 MiB) |
| RSS — bare app idle (no model loaded) | 43,344 KiB (~42.3 MiB) |
| Idle CPU — bare menu-bar app | 0.0% (`ps`/`top` sample over 5 s, 4 threads, 0:00.08 CPU time) |

Measurement notes: RTF = decode wall seconds ÷ audio seconds, measured from `tinyflow-cli decode`
after model load (chunk=800 samples, beam=4, 4 performance-core threads). RSS is `/usr/bin/time -l`
maximum resident set size for CLI commands and `ps`/`top` for the launched `.app`. App idle was
measured with the bare menu-bar status item and no model/microphone active.

## M0 decode evidence

Fixtures: `./scripts/make-test-audio.sh` (`say` + `afconvert -f WAVE -d LEI16@16000 -c 1`).
Pack import output (both gzip and extracted hashes verified; matches Android pinned values):

- `en-ru-uk.tzf.gz`: 33,400,935 B, SHA-256
  `5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53` →
  `en-ru-uk.tzf` extracted SHA-256
  `78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69`,
  sidecar written, `verifyPack: true`.
- `ar.tzf.gz`: 31,288,180 B, SHA-256
  `ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3` →
  `ar.tzf` extracted SHA-256
  `9d7104277ee5cb5e6e2b66ad135ea1eea841ea43b1eb4108227e1ad47bcfaf41`,
  sidecar written, `verifyPack: true`.

English (`en.wav`, 68,739 samples, 4.296 s):

```
events: partial=12 commit=1 replace=0 eou=1, partial updates=10
FINAL: As a quick brown fox jumps over the lazy dog, today is a beautiful day.
```

(The TTS fixture says “The quick…” and TinyASR rendered “As a quick…”; the expected `fox`, `dog`
and `beautiful` words are present, matching the Android acceptance fixture. Streaming partials
changed from empty → “The quick brown.” → … → final sentence; events `commit`, `eou`, `partial`
confirmed.)

Arabic (`ar.wav`, 123,660 samples, 7.729 s):

```
events: partial=16 commit=2 replace=0 eou=0, partial updates=14
FINAL: مرحبا، هذا اختبار للتعرف على الكلام باللغة العربية. كيف حالك اليوم؟
```

Replace event (`en_para.wav`, 345,893 samples, 21.618 s, >300 chars, TinyPar loaded):

```
events: partial=56 commit=4 replace=1 eou=4, partial updates=54
FINAL: As a quick brown fox jumps over the lazy dog and runs across the wide green field. Today is a beautiful day for a long walk in the park with friends and family. Tomorrow we will meet at the library to review the notes and plan the next steps for our project. Please remember to bring the blue notebook, a pen, and some water so we can stay focused.
```

TinyLID on the same clips with candidates `en,ar`: en → `en|0.7070`, ar → `ar|0.9528`.

## M0 insertion evidence

The proof used `TinyFlow.app/Contents/MacOS/TinyFlowMac --probe-auto/--probe-clipboard` against a
temporary AppKit test host (in `/tmp`, not committed) with a regular `NSTextField`,
`NSSecureTextField`, and standard Edit menu; AX permission was granted to the probe process
(`accessibilityTrusted=true`). Results:

| Scenario | Outcome | Target field / clipboard |
| :--- | :--- | :--- |
| Regular field, auto (AX first) | `method=accessibility`, reason `-`, target `role=AXTextField subrole=nil editable=nil kind=editable` | Host text became `AXPROOF-123` |
| Regular field, clipboard-only | `method=clipboard`, reason `-`, same target | Host text became `CLIPPROOF-456`; clipboard restored from `CLIP-SENTINEL-ORIGINAL` to `CLIP-SENTINEL-ORIGINAL` |
| Secure field, auto | `method=rejected`, `reason=secure text field rejected (fail closed)`, target `role=AXTextField subrole=AXSecureTextField editable=nil kind=secure` | Both fields empty; clipboard unchanged |

The menu-bar app itself launched via `open -n build/TinyFlow.app` with `LSUIElement=true`; the
status item appeared and the process idled at 0.0% CPU. The AX-failure → clipboard-fallback branch
is additionally covered by `InsertionPolicyTests`; a real app that exposes an editable role but
rejects `kAXSelectedTextAttribute` was not available for end-to-end proof in M0.

## Known limitations / notes

- M0 app is intentionally bare: no model loading, microphone capture, bubble, hotkey, settings or
  pack UI yet; those are M1–M3.
- Bare app is ad-hoc signed; Developer ID/notarization deferred (only Apple Development cert on this
  machine currently).
- TinyPar `replace` was observed on >300-character text (its paragraph/reflow path); short clips
  finish with `commit`/`eou`/`partial` only.
- Clipboard fallback requires a target app with a working paste responder (standard Edit menu);
  verified with a standard Edit menu test host.
- Test audio, packs and the temporary proof host are not committed; `build/` and downloaded models
  are git-ignored.
- No network APIs/URL literals in app targets, and the binary links no CFNetwork/Network/WebKit
  framework (`scripts/ci.sh` enforces both).

## Next: M1 — Shell & models

Recreate/continue the M1 scope from [PLAN.md](PLAN.md): app bundler polish + icon, permissions
onboarding (Microphone, Accessibility), pack import UI via `NSOpenPanel` with progress/size/SHA
verification and pack manager (verify/delete/reset), settings/preferences backed by UserDefaults,
menu-bar menu/status toggle, Last dictation UI (2 min, memory only), and local CI expansion.
