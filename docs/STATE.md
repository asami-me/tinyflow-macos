# Project State, M1 Results & Build Log

Last updated: **2026-12-31** — M1 shell & models complete; M2 next.

## Current snapshot

| Item | Value |
| :--- | :--- |
| Public repo | https://github.com/asami-me/tinyflow-macos |
| License | GPL-3.0-or-later (fresh Swift/AppKit code; Apache-2.0 TinyASR notices preserved) |
| Status | **M0 complete · M1 complete · M2 (dictation loop & bubble) next** |
| Milestone doc | [PLAN.md](PLAN.md) · [ARCHITECTURE.md](ARCHITECTURE.md) |
| Toolchain | macOS 27.3.1 (Apple M4, 16 GB), Xcode 26.3.0, Swift 6.2.4, Cargo 1.100.0, Rust target `aarch64-apple-darwin` |
| Pinned TinyASR | `c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0, C API version 10) |
| Pinned models | Hugging Face rev `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239` |
| Unit tests | 24 tests in `Tests/TinyFlowCoreTests`, all passing |
| Local CI | `./scripts/ci.sh` green (TinyASR build, tests, release build, icon, app bundle/sign, `LSUIElement`, microphone usage string, resources, no-network scan) |
| App signing | Ad-hoc (`codesign --sign -`); `TINYFLOW_SIGN_IDENTITY` supported for a real identity |

## M1 deliverables

- **App shell:** `TinyFlow.app` with generated programmatic icon (`scripts/make-icon.swift` →
  `TinyFlow.icns`, 281,656 B), `LSUIElement=true`, `NSMicrophoneUsageDescription`, bundled verified
  runtime models, LICENSE/NOTICE/TinyASR license; first launch opens General, later launches stay
  menu-bar-only.
- **Menu-bar menu:** status item icon (slashed when disabled), Open TinyFlow…, TinyFlow Enabled
  toggle (persists `app.enabled`), Copy/Dismiss Last Dictation, Mic/Accessibility summary,
  Permissions & Onboarding…, Insertion Test submenu (AX → clipboard fallback / clipboard-only),
  last action line, Quit.
- **Programmatic AppKit settings window:** sidebar with **General**, **Languages & Packs**,
  **Voice**, **Permissions**; no storyboard/XIB.
  - General: enable checkbox, language/auto-detect + pack-readiness summary, quick links, Last
    dictation box with Copy/Dismiss.
  - Languages & Packs: searchable 94-language picker sheet; `NSOpenPanel` `.tzf.gz` import with
    size/SHA-256 verification, progress/status and wrong-pack guard; auto-detect checkbox and
    checklist enforcing ≥2 distinct ready `lidKey`s; installed-pack table with Verify (background
    SHA-256), Delete (confirmation, removes pack+sidecar, reconciles preferences, resets
    EngineGuard) and Reset Speech Engine.
  - Voice: Spoken commands (on), Remove fillers (on), Finish after long pause 6 s (off), Context
    words, Replacement rules; saved immediately to UserDefaults.
  - Permissions: Microphone status/request/System Settings (`AVFoundation`), Accessibility
    status/prompt/System Settings; refresh on window activation; Input Monitoring not requested.
- **Core additions:** `Preferences` (defaults, language/auto-detect logic, pack reconciliation),
  `LastDictation` (memory-only 120 s expiry), `EngineGuard` (load/blocked markers + reset),
  `PackStore.installedPacks()`/`deletePack(name:)`, `PackStore` now `Sendable`.
- **Docs:** README, PLAN, ARCHITECTURE and STATE updated for M1.

## Measurements (Apple M4, arm64, release)

### M1 app/build sizes (after shell + icon)

| Metric | Result |
| :--- | :--- |
| App bundle size (`build/TinyFlow.app`) | 9,646,705 B (~9.2 MiB; includes 7,456,237 B runtime models + icon/licences) |
| App executable size (`TinyFlowMac`) | 1,855,216 B (~1.77 MiB) |
| CLI executable size (`tinyflow-cli`) | 1,540,944 B (~1.47 MiB) |
| App icon (`TinyFlow.icns`) | 281,656 B |
| TinyASR static lib (build-only) | 22 MB `libtinyasr.a` (linked statically, not shipped separately) |
| Runtime models | `silero_vad.onnx` 2,204,103 B · `tinypar.tpar` 809,036 B · `tinylid.bin` 4,443,098 B |

### M0 engine/spike measurements (unchanged)

| Metric | Result |
| :--- | :--- |
| Model load time (en pack, threads=4, beam=4) | median 72.9 ms over 5 runs (cold first run 121.2 ms) |
| English decode (`say` Samantha, 4.296 s) | RTF **0.077–0.088** (≈11.4–12.9× realtime); median 0.078 |
| Arabic decode (`say` Majed, 7.729 s) | RTF **0.092–0.093** (≈10.8–10.9× realtime); median 0.092 |
| Long paragraph decode (21.618 s, >300 chars) | RTF 0.089; exercises TinyPar `replace` |
| TinyLID load / detect | load 12.1 ms; en `en|0.7070` in 8.8–9.2 ms; ar `ar|0.9528` in 15.7–16.0 ms |
| RSS — CLI baseline (`info`, no model) | max RSS 3,997,696 B (~3.8 MiB) |
| RSS — CLI model loaded, idle (`hold`) | 73,248 KiB (~71.5 MiB) |
| RSS — CLI decode peak | max RSS 121,929,728 B (~116.3 MiB) |
| RSS — M0 bare app idle (no window, no model) | 43,344 KiB (~42.3 MiB) |
| RSS — M1 app with settings window open, idle (no model) | 83,504 KiB (~81.5 MiB), 0.0% CPU over 6 s sample |
| Idle CPU — menu-bar shell / window | 0.0% (`ps`/`top` sample, 4–5 threads) |

Measurement notes: RTF = decode wall seconds ÷ audio seconds from `tinyflow-cli decode` after
model load (chunk=800, beam=4, 4 performance-core threads). RSS is `/usr/bin/time -l` for CLI and
`ps`/`top` for the app. Packs and test audio are local cache/build only and never committed.

## M1 verification evidence

Automated unit tests: **24/24 passing** (`swift test`), including new `PreferencesTests`
(defaults, select/auto-detect requires two distinct ready `lidKey`s, one-pack auto-off,
reconcile after deletion, installed pack listing/sizes/languages), `LastDictationTests`
(set/expiry/clear/empty), `EngineGuardTests` (markers/reset), plus all M0 tests.

UI/behaviour verification on the built `TinyFlow.app` (driven via Accessibility automation and
screenshots; test fixtures in `/tmp`, no personal data committed):

| Scenario | Verified behaviour |
| :--- | :--- |
| App launch / first run | `TinyFlow.app` launches with `LSUIElement=true` (no Dock icon); General window opens first run; status item and window render cleanly across all 4 sections |
| Status item enable toggle | Menu item “TinyFlow Enabled” toggles `app.enabled` 1 → 0 → 1; icon switches waveform / waveform.slash; setting persists |
| Language picker sheet | “Choose…” opens searchable sheet (94 languages, installed ✓ marks); typing “Egypt” + Return selects Arabic (Egypt), updates “Language: Arabic (Egypt) (ar-EG)” and expected pack `ar.tzf.gz` |
| Pack Verify | Selecting `ar.tzf` + Verify runs background SHA-256 and shows “ar.tzf: checksum verified.” |
| Pack Import via UI | `NSOpenPanel` import of `en-ru-uk.tzf.gz` verifies + re-imports; status shows “Imported en-ru-uk.tzf — size and SHA-256 verified.” Wrong-pack guard triggers when `ar.tzf.gz` is chosen while English is selected |
| Auto-detect UI | Checking English + Arabic shows state 1 checkboxes; auto checkbox becomes enabled, turns on, hint updates to TinyLID picks among checked languages; auto turns off when fewer than two distinct remain (unit-tested + UI) |
| Reset Speech Engine | Button shows “Speech engine reset: load markers cleared.” |
| Permissions UI | Shows `Mic: Not requested yet` / `Accessibility: Not granted` (ad-hoc app bundle requires user grant); Request/Open System Settings buttons and status colours present; Info.plist microphone usage description present; Input Monitoring intentionally absent |
| Last dictation UI | Secure-field test host focused; menu “Insert Test Phrase (AX → clipboard fallback)” rejected fail-closed and stored phrase in Last dictation; General text view showed it; Copy put it on clipboard; Dismiss restored “Nothing yet.” |
| Security/no network | `scripts/ci.sh` no-network source scan (no URL literals/APIs) + `otool -L` check (no CFNetwork/Network/WebKit) pass; `LSUIElement` and microphone usage string checks pass; bundle signed and verifies |

M0 decode evidence remains valid: pinned packs `en-ru-uk.tzf.gz` (33,400,935 B, SHA-256
`5215d4e6…f2f53`) and `ar.tzf.gz` (31,288,180 B, SHA-256 `ab77dcb6…e4e3`) import with extracted
hash sidecars; English/Arabic `say` audio decode correctly with streaming events (including
TinyPar `replace` on >300-char text) and TinyLID returns `en|0.7070` / `ar|0.9528`.

## Known limitations / notes (M1)

- M1 is shell & models only: no microphone capture, streaming dictation, floating bubble,
  global hotkey or post-processing pipeline yet — those are M2/M3. Audio/engine is not loaded by
  the app until dictation starts.
- Permissions onboarding is implemented, but the automated test did not grant TCC permissions to
  the ad-hoc app bundle (status correctly shows Not requested/Not granted; user must click Request
  / Open System Settings). Terminal-launched M0 proof had Accessibility trust.
- Language packs and runtime models are local cache/build artifacts only; not in git. Packs can be
  deleted/re-imported in the UI; `build/downloads/` holds dev downloads ignored by git.
- Delete uses a modal confirmation alert; Verify and import hash/verify off the main thread.
- M0 app/ad-hoc signing remains; Developer ID/notarization deferred to M4.

## Next: M2 — Dictation loop & bubble

From PLAN.md: `AVAudioEngine` microphone capture + `AVAudioConverter` to 16 kHz mono float;
streaming `Decoder` with live partials; non-activating `NSPanel` bubble joining all Spaces/
full-screen with ✕ / level meter / ✓ and two-line two-tone caption; hold/tap/drag gestures;
Carbon global hotkey (default `⌥⌘Space`); auto-language TinyLID cadence; context biasing;
optional 6 s auto-finish; 5-minute idle model unload; cancellation/error handling; wire Last
dictation storage on rejected insertion from real dictation.
