# TinyFlow for macOS

A tiny, native, **100% offline** menu-bar dictation app for macOS, built fresh in Swift 6 and
AppKit on Apple Silicon. It floats above whatever app has focus — no cloud, no account, no
telemetry, no keyboard replacement.

This is a new, standalone public repository with its own git history (not a fork of the
GPL Android repo). It reuses only the pinned Apache-2.0 [TinyASR](https://github.com/dkaraush/tinyasr)
engine, API headers, runtime models and language-pack format; all macOS code is original Swift.
Licensed **GPL-3.0-or-later**; third-party notices are in [NOTICE](NOTICE).

**Status:** M1 shell & models complete — menu-bar AppKit shell with icon, settings window
(General / Languages & Packs / Voice / Permissions), permissions onboarding, verified pack import
+ pack manager, preferences and Last dictation UI. M2 (audio capture, streaming dictation and
floating bubble) is next.

**Docs:** [Plan & milestones](docs/PLAN.md) · [Architecture & behaviour spec](docs/ARCHITECTURE.md) ·
[Project state, measurements & build log](docs/STATE.md)

## What works now (M1)

- Native `LSUIElement` menu-bar app (no Dock icon), generated app icon, status-item menu with
  enable/disable toggle, Last dictation copy/dismiss, insertion tests and quit.
- Programmatic AppKit settings window: **General**, **Languages & Packs**, **Voice**, **Permissions**.
- Permissions onboarding for Microphone (`AVFoundation` + usage description) and Accessibility
  (`AXIsProcessTrustedWithOptions`), with System Settings shortcuts. Input Monitoring is not requested.
- Language picker (94 languages, searchable), browser-downloaded `.tzf.gz` import via `NSOpenPanel`
  with exact size/SHA-256 verification, auto-detect language checklist, and pack manager
  (verify / delete / reset speech engine).
- Preferences in UserDefaults (manual finish default, commands/fillers on, auto-finish off, context
  words, replacement rules, enable toggle) and memory-only 2-minute Last dictation recovery.
- Offline M0 CLI still available: `tinyflow-cli info | import-pack | decode | lid`.

## Build & run

Requirements: macOS 14+, Xcode/Swift 6.2+, Rust with the `aarch64-apple-darwin` target
(`rustup target add aarch64-apple-darwin`). Build scripts fetch the pinned TinyASR revision and
verify/stage the small Apache-2.0 runtime models (from a sibling Android checkout or the pinned
Hugging Face revision); no language packs or build artifacts are committed.

```bash
./scripts/ci.sh                 # build TinyASR, run 24 unit tests, assemble + sign build/TinyFlow.app
open build/TinyFlow.app         # menu-bar icon (no Dock icon); onboarding window on first run
```

To try decoding with generated speech (download a pinned language pack in your browser first):

```bash
./scripts/make-test-audio.sh
REV=0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239
MODELS="$HOME/Library/Application Support/TinyFlow/Models/$REV"
.build/release/tinyflow-cli import-pack --models "$MODELS" \
  --runtime build/runtime-models --language en --file /path/to/en-ru-uk.tzf.gz
.build/release/tinyflow-cli decode --models "$MODELS" --language en --audio build/test-audio/en.wav --verbose
.build/release/tinyflow-cli lid --models "$MODELS" --audio build/test-audio/en.wav --candidates en,ar
```

## Privacy & offline invariants

- No `URLSession`/Network/WebKit code or URL literals in app targets; local CI scans sources and
  checks the binary's linked frameworks. Packs are downloaded only in a browser and imported from
  a local file with size/SHA-256 verification.
- Audio stays in memory; no recordings are written to disk. The app never reads surrounding
  editor contents and rejects secure fields (fail closed). Last dictation is memory-only (2 min).
- No secrets, language packs, APKs or personal device data are committed to this repo.
