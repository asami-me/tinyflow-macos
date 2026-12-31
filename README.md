# TinyFlow for macOS

A tiny, native, **100% offline** menu-bar dictation app for macOS, built fresh in Swift 6 and
AppKit on Apple Silicon. It floats above whatever app has focus — no cloud, no account, no
telemetry, no keyboard replacement.

This is a new, standalone public repository with its own git history (not a fork of the
GPL Android repo). It reuses only the pinned Apache-2.0 [TinyASR](https://github.com/dkaraush/tinyasr)
engine, API headers, runtime models and language-pack format; all macOS code is original Swift.
Licensed **GPL-3.0-or-later**; third-party notices are in [NOTICE](NOTICE).

**Status:** **v0.2.0** packaged and verified (ad-hoc signed, not notarized) — unified visual
identity matching TinyFlow mobile (adaptive Paper/Night theme, Ink + Lime waveform hero, dark
squircle floating bubble, three-capsule recording bar, dark/Lime icon), shared GCD `parallel_for`
+ `low_cpu` streaming (20–22× realtime on M4), 2-pack LRU cache with clickable `EN ⇄` / `AR ⇄`
mid-utterance flip, non-blocking AX/clipboard insertion, and inline **Try dictation** scratchpad.
See the [release & install guide](docs/RELEASE.md).

**Docs:** [Plan & milestones](docs/PLAN.md) · [Architecture & behaviour spec](docs/ARCHITECTURE.md) ·
[Project state, measurements & build log](docs/STATE.md) · [Release & install](docs/RELEASE.md)

## What works now (M0–M4)

- **Single-use target guard:** at dictation start TinyFlow snapshots the focused editable target
  (process, role/subrole, editability, `AXIdentifier`, on-screen frame — never its contents). A
  0.12 s monitor aborts with “Editor changed. Nothing inserted.” if focus or field changes while
  listening. Finalization retries briefly (1.2 s, 80 ms steps) when no focused element is
  available, rejects any other mismatch, and stores rejected text in Last dictation.
- **Safe insertion:** Accessibility insertion requires `kAXSelectedTextAttribute` to be advertised
  settable before writing (some custom AX elements claim a text role but ignore writes); otherwise
  it falls back to clipboard + ⌘V only for an identified editable target, snapshotting and
  restoring the pasteboard. Secure fields are rejected before any write or paste.
- **Post-processing:** deterministic pipeline — terminal cleanup (auto-detected for Terminal,
  iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper, or forced with **Terminal mode
  everywhere**), replacement rules (`phrase => replacement`, `re:pattern => replacement` with
  `$1` groups), conservative English/Arabic filler removal, then whole-utterance commands: new
  line/paragraph, delete that/scratch that/undo, delete word, backspace (accepts macOS ASR “back
  space”), clear all, select all, copy, cut, paste, press enter/send/submit, and punctuation
  (`period`, `comma`, `question mark`, `exclamation mark`). `literal …` bypasses commands/fillers.
- **Own-text tracking:** TinyFlow tracks only the text it inserted to add spacing between
  consecutive dictations and to keep delete-that / delete-word / backspace from touching text it
  did not insert. Clear-all, select-all, copy, cut and paste act on the field as spoken.
- **Recording cap:** dictation auto-finishes at 5 minutes; a timed-out transcript is saved to
  Last dictation instead of inserted.
- **Placement:** bubble/caption clamping math handles multiple displays and visible frames; drag
  position is remembered across launches.
- **Engine & Auto-detect (`v0.2.0`):** shared Apple GCD `parallel_for` worker pool across cached
  TinyASR decoders and TinyLID (zero extra idle threads), `low_cpu` streaming previews with full
  `beam = 4` sentence-end/finish (20.6× realtime EN / 22.5× AR on M4), 2-pack LRU decoder cache on
  ≥6 GB Macs with memory-pressure trimming, and a clickable **`EN ⇄` / `AR ⇄`** live caption badge
  that flips languages mid-utterance and re-decodes up to 60 s of in-memory audio.
- **Mobile-matched visual identity (`v0.2.0`):** native AppKit Light/Dark theme (`Paper #F6F6F1` /
  `Night #101110`, `Ink #1A1B19`, `Lime #DAFA87`), pill segmented navigation (`Main · Languages ·
  Voice · Permissions`), Ink + Lime dual-peak waveform hero card, inline **Try dictation**
  scratchpad, dark squircle floating bubble, three-capsule recording bar, hold-to-talk capsule,
  and matching dark/Lime app & menu-bar icons.
- **Web content & Electron (M4):** Safari and Electron/Chromium web editors receive non-blocking
  clipboard + ⌘V paste with `changeCount`-guarded pasteboard restore because their AX trees can
  accept `AXSelectedText` writes with success while ignoring them. Electron apps get
  `AXManualAccessibility` enabled on activation; async start retries cover lazy browser AX focus.
- **Dictation loop & shell:** live microphone capture (reusable converter buffer, 40 ms frames) or
  QA WAV feed, Carbon global hotkey **⌃⌥Space**, context biasing, optional 6 s auto-finish (never
  cuts off hold-to-talk), 5-minute idle unload, `LSUIElement` menu-bar app, 94-language picker,
  verified `.tzf.gz` import via `NSOpenPanel`, pack verify/delete/reset, permissions onboarding,
  and memory-only 2-minute Last dictation (`ConcealedType` clipboard copy, cleared on screen lock/sleep).
- **Offline CLI:** `tinyflow-cli info | import-pack | decode | lid | hold`.

## Build & run

Requirements: macOS 14+, Xcode/Swift 6.2+, Rust with the `aarch64-apple-darwin` target
(`rustup target add aarch64-apple-darwin`). Build scripts fetch the pinned TinyASR revision and
verify/stage the small Apache-2.0 runtime models (from a sibling Android checkout or the pinned
Hugging Face revision); no language packs or build artifacts are committed.

```bash
./scripts/ci.sh                 # build TinyASR, run 63 unit tests, assemble + sign build/TinyFlow.app, verify DMG
./scripts/package-release.sh    # build and package build/dist/TinyFlow-<version>.dmg + SHA-256
open build/TinyFlow.app         # menu-bar icon (no Dock icon); onboarding window on first run
```

Release artifacts are written to the git-ignored `build/dist/` directory. The current `v0.2.0`
build is ad-hoc signed (Gatekeeper right-click Open on first launch) and not notarized; see
[docs/RELEASE.md](docs/RELEASE.md) for install, checksum and Developer ID/notarization steps.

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
- `TINYFLOW_AUDIO_SEQUENCE=/path/list` feeds one WAV per line, one per dictation, in order.
- `TINYFLOW_AUDIO_TAIL_SECONDS=<n>` overrides the trailing silence (default 7 s);
  `FileAudioSource` prepends 0.3 s of silence so short commands decode reliably.
- `TINYFLOW_IDLE_UNLOAD_SECONDS=<n>` shortens the 5-minute idle model unload timer for testing.
- `TINYFLOW_MAX_RECORDING_SECONDS=<n>` shortens the 5-minute recording cap for testing.
- `TINYFLOW_LOG_FILE=/path/log` appends diagnostic lines (no audio or editor content).

## Privacy & offline invariants

- No `URLSession`/Network/WebKit code or URL literals in app targets; local CI scans sources and
  checks the binary's linked frameworks. Packs are downloaded only in a browser and imported from
  a local file with size/SHA-256 verification.
- Audio stays in memory; no recordings are written to disk. The app never reads surrounding
  editor contents (target checks use only role/editability/identifier/frame metadata) and rejects
  secure fields (fail closed). Last dictation is memory-only (2 min).
- No secrets, language packs, APKs or personal device data are committed to this repo.
