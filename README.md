# TinyFlow for macOS

A tiny, native, **100% offline** menu-bar dictation app for macOS, built fresh in Swift 6 and
AppKit on Apple Silicon. It floats above whatever app has focus — no cloud, no account, no
telemetry, no keyboard replacement.

This is a new, standalone public repository with its own git history (not a fork of the
GPL Android repo). It reuses only the pinned Apache-2.0 [TinyASR](https://github.com/dkaraush/tinyasr)
engine, API headers, runtime models and language-pack format; all macOS code is original Swift.
Licensed **GPL-3.0-or-later**; third-party notices are in [NOTICE](NOTICE).

**Status:** M2 dictation loop & bubble complete — live microphone dictation, floating bubble with
two-line two-tone caption, hold/tap/cancel/drag gestures, Carbon global hotkey, auto language
detection, context biasing, optional auto-finish and idle model unload. M3 (insertion guards &
post-processing) is next.

**Docs:** [Plan & milestones](docs/PLAN.md) · [Architecture & behaviour spec](docs/ARCHITECTURE.md) ·
[Project state, measurements & build log](docs/STATE.md)

## What works now (M2)

- **Floating bubble:** non-activating `NSPanel` joining all Spaces/full-screen; compact idle
  circle, expanded recording pill with ✕ / level-reactive waveform / ✓, draggable with remembered
  position, hidden when disabled.
- **Two-line live caption:** non-interactive floating pill above/below the bubble showing the
  newest ~120 characters; committed text in white, in-progress guess in cyan; Arabic RTL works.
- **Gestures:** press-and-hold ≥170 ms finishes on release (hold-to-talk); a tap starts hands-free
  and stays recording until ✓ or the hotkey; ✕ cancels; drag moves the bubble.
- **Global hotkey:** Carbon `RegisterEventHotKey`, default **⌃⌥Space**, toggles hands-free without
  Input Monitoring or stealing focus. (`⌥⌘Space` is reserved by macOS Finder search, so the
  original default was changed.) Configurable key-binding UI is deferred.
- **Audio capture:** `AVAudioEngine` input tap → `AVAudioConverter` → 16 kHz mono float32 in
  40 ms chunks; microphone opens only while dictating; interruption/config-change errors surface
  in the caption. Verified with a real 48 kHz USB microphone and `say` playback.
- **Streaming dictation:** dedicated serial high-QoS inference queue, streaming TinyASR partials
  throttled to ~80 ms (commits flush immediately), bounded backpressure; final full-context text
  inserted only on finish.
- **Auto language (TinyLID):** buffers audio until speech, first check at 1.5 s, polls every
  0.5 s, accepts p ≥ 0.5 or after a 4 s wait, keeps newest 30 s tail, replays buffered audio into
  the chosen decoder; falls back safely if TinyLID is unavailable.
- **Voice options:** context words passed to TinyASR context biasing; optional 6 s transcript
  inactivity auto-finish (off by default, manual ✓ is default); models unload after 5 minutes
  idle.
- **Error/last-dictation handling:** clear caption messages for missing pack, permission, no
  speech and capture failures; rejected insertion (including secure fields, fail closed) stores
  the text in memory-only Last dictation for 2 minutes.
- **M1 shell still included:** `LSUIElement` menu-bar app with icon, menu-bar menu, settings
  window (General / Languages & Packs / Voice / Permissions), 94-language picker, verified
  `.tzf.gz` import via `NSOpenPanel`, pack verify/delete/reset, permissions onboarding and Last
  dictation Copy/Dismiss.
- **Offline CLI:** `tinyflow-cli info | import-pack | decode | lid | hold`.

## Build & run

Requirements: macOS 14+, Xcode/Swift 6.2+, Rust with the `aarch64-apple-darwin` target
(`rustup target add aarch64-apple-darwin`). Build scripts fetch the pinned TinyASR revision and
verify/stage the small Apache-2.0 runtime models (from a sibling Android checkout or the pinned
Hugging Face revision); no language packs or build artifacts are committed.

```bash
./scripts/ci.sh                 # build TinyASR, run 28 unit tests, assemble + sign build/TinyFlow.app
open build/TinyFlow.app         # menu-bar icon (no Dock icon); onboarding window on first run
```

Download a language pack in your browser, then import it from **TinyFlow → Languages & Packs**
(or the CLI below). To try decoding with generated speech:

```bash
./scripts/make-test-audio.sh
REV=0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239
MODELS="$HOME/Library/Application Support/TinyFlow/Models/$REV"
.build/release/tinyflow-cli import-pack --models "$MODELS" \
  --runtime build/runtime-models --language en --file /path/to/en-ru-uk.tzf.gz
.build/release/tinyflow-cli decode --models "$MODELS" --language en --audio build/test-audio/en.wav --verbose
.build/release/tinyflow-cli lid --models "$MODELS" --audio build/test-audio/en.wav --candidates en,ar
```

### QA hooks (no effect unless set)

- `TINYFLOW_AUDIO_FILE=/path/16k-mono.wav` (or `--audio-file <wav>`) feeds a 16 kHz WAV through
  the same streaming dictation loop in real time followed by 7 s of silence, for deterministic
  bubble/auto-finish/language tests without microphone hardware. Microphone permission is skipped
  for this QA source only.
- `TINYFLOW_IDLE_UNLOAD_SECONDS=<n>` shortens the 5-minute idle model unload timer for testing.
- `TINYFLOW_LOG_FILE=/path/log` appends diagnostic lines (no audio or editor content).

## Privacy & offline invariants

- No `URLSession`/Network/WebKit code or URL literals in app targets; local CI scans sources and
  checks the binary's linked frameworks. Packs are downloaded only in a browser and imported from
  a local file with size/SHA-256 verification.
- Audio stays in memory; no recordings are written to disk. The app never reads surrounding
  editor contents and rejects secure fields (fail closed). Last dictation is memory-only (2 min).
- No secrets, language packs, APKs or personal device data are committed to this repo.
