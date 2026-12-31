# TinyFlow for macOS

A tiny, native, **100% offline** menu-bar dictation app for macOS, built fresh in Swift 6 and
AppKit on Apple Silicon. It floats above whatever app has focus — no cloud, no account, no
telemetry, no keyboard replacement.

This is a new, standalone public repository with its own git history (not a fork of the
GPL Android repo). It reuses only the pinned Apache-2.0 [TinyASR](https://github.com/dkaraush/tinyasr)
engine, API headers, runtime models and language-pack format; all macOS code is original Swift.
Licensed **GPL-3.0-or-later**; third-party notices are in [NOTICE](NOTICE).

**Status:** M0 technical spike complete (SwiftPM skeleton, arm64 TinyASR static link, real
`say`-audio decode + TinyLID, menu-bar AX/clipboard insertion proof, measurements). M1 shell and
model UI is next.

**Docs:** [Plan & milestones](docs/PLAN.md) · [Architecture & behaviour spec](docs/ARCHITECTURE.md) ·
[Project state, measurements & build log](docs/STATE.md)

## Build & run (M0)

Requirements: macOS 14+, Xcode/Swift 6.2+, Rust with the `aarch64-apple-darwin` target
(`rustup target add aarch64-apple-darwin`). Build scripts fetch the pinned TinyASR revision and
verify/stage the small Apache-2.0 runtime models (from a sibling Android checkout or the pinned
Hugging Face revision); no language packs or build artifacts are committed.

```bash
./scripts/ci.sh                 # build TinyASR, run tests, assemble + sign build/TinyFlow.app
open build/TinyFlow.app         # menu-bar icon (no Dock icon); grant Accessibility when asked
```

The CLI builds with the package:

```bash
swift build -c release --product tinyflow-cli
.build/release/tinyflow-cli info
```

For the M0 decode proof, download a pinned language pack in a browser, import it locally (size
and SHA-256 verified), then decode generated speech:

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
  editor contents and rejects secure fields (fail closed).
- No secrets, language packs, APKs or personal device data are committed to this repo.
