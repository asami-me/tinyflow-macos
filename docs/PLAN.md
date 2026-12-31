# TinyFlow for macOS — Plan & Build Log

Status: **M0, M1, M2, M3 and M4 complete — v0.1.0 packaged (ad-hoc signed, not notarized).** Android remains the primary product; macOS is a native companion
reusing the same offline TinyASR stack and pack format.

**Ownership & license decision:** this is a **new public repo** (`asami-me/tinyflow-macos`) with
its own git history — not a GitHub fork of the GPL Android repo. It is authored fresh in
Swift/AppKit and released under **GPL-3.0-or-later** for consistency with TinyFlow Android and to
keep the community/copyleft ethos. Only Apache-2.0 TinyASR (engine, public C headers, runtime
models, pack format) is reused, with its license/NOTICE texts preserved. Public repo, public
issues, simple contributions (no CLA).

## Product goal

A tiny, native, menu-bar-resident macOS dictation app that floats above whatever app has focus —
no window clutter, no cloud, no keyboard replacement:

- Native **Swift/AppKit** (not Electron, no WebView), menu-bar-only (`LSUIElement`), no Dock icon.
- Small floating **`NSPanel` bubble** (non-activating, joins all Spaces/full-screen) with live
  two-tone caption, drag, ✕ / ✓ controls, hold-to-talk and tap-to-start hands-free.
- **100% offline**: no network code/entitlements, no account, no telemetry; audio stays in memory.
  Language packs are downloaded in a browser and imported with a file picker, same as Android.
- **Manual ✓ finish by default**; optional long-pause auto-finish; model unloads after 5 minutes
  idle; no microphone polling at rest.
- **Insertion:** Accessibility API first (never reads surrounding content; skips secure fields),
  clipboard + ⌘V fallback with clipboard restore, copyable **Last dictation** (2 min) if insertion
  is rejected.
- Same language/model data as Android: pinned TinyASR revision, bundled Silero VAD / TinyPar /
  TinyLID, verified `.tzf.gz` packs, auto language detection, context words, filler removal,
  replacement rules and terminal-friendly cleanup/commands where reliable.

## Decision log (defaults, adjustable)

| Decision | Choice |
| :--- | :--- |
| Language / UI | Swift 6 + AppKit, programmatic UI (no storyboard/XIB) |
| Package layout | Root SwiftPM package + shell scripts that assemble/sign `build/TinyFlow.app` (standalone repo, no nested `macos/` folder) |
| Architecture | Apple Silicon `arm64` first; Intel/universal deferred |
| Deployment target | macOS 14+ (build with installed Xcode 26.3 / Swift 6.2.4) |
| ASR | Pinned TinyASR Rust crate `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`, built with `--features c-api` as `aarch64-apple-darwin` static lib; vendored public headers + Swift bridge |
| Runtime models | Verified files (Silero VAD, TinyPar, TinyLID) from pinned revision; staged/SHA-256 checked at build time into app Resources |
| Language packs | Same `.tzf.gz` files/hashes and pinned Hugging Face revision `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239`; stored under `~/Library/Application Support/TinyFlow/Models/<REV>/`; import via `NSOpenPanel` + gunzip + SHA-256 |
| Capture | `AVAudioEngine` microphone tap → `AVAudioConverter` → 16 kHz mono float32; no mic at idle |
| Threading | Dedicated high-QoS serial queue for inference; TinyASR threads set to performance-core count (`hw.perflevel0.physicalcpu`, 4 on this Mac) |
| Hotkey | Global hotkey via Carbon `RegisterEventHotKey`, default `⌃⌥Space` (changed from `⌥⌘Space`, which macOS Finder reserves for search) for hands-free toggle; bubble press-and-hold works without Input Monitoring. Configurable key-binding UI deferred; keyboard hold-to-talk via event tap is optional later |
| Insertion | Accessibility API focused element role/subrole/editability; `kAXSelectedTextAttribute` insertion; fail closed on secure/non-text fields; clipboard+⌘V fallback and restore; fallback Last dictation |
| License / repo | **GPL-3.0-or-later**, new public repo (own git history; not a GitHub fork), fresh Swift code, TinyASR Apache-2.0 notices preserved |
| Distribution | Local: ad-hoc/Apple Development signed `.app`; friends/family: Developer ID Application + notarized DMG (current machine has only Apple Development cert) |
| Privacy/offline enforcement | No URLSession/Network/WebKit code or URL literals in app targets; local CI source+binary scan; packs only via browser/import |
| macOS parked/alternate engines | Alternate ASR engines remain parked pending accuracy evidence; engine boundary designed for future |

## Code layout (as built)

```
Package.swift
Sources/
  CTinyASR/              # vendored public tinyasr.h / tinylid.h headers (Apache-2.0) + linker flags
  TinyFlowCore/          # pure Swift: Language/PackCatalog, Models/PackStore, Transcript,
                         # AudioLoader, InsertionPolicy, LiveCaption tail/two-tone math
  TinyFlowASR/           # Swift bridge: TinyASRModel/Session, Decoder, LanguageDetector
  TinyFlowMac/           # AppKit shell: status item/menu, settings window (General,
                         # Languages & Packs, Voice, Permissions), permissions helpers,
                         # AX/clipboard insertion, AppModel, Last dictation UI,
                         # AudioCapture (AVAudioEngine→AVAudioConverter), DictationController,
                         # BubbleView/BubbleController (NSPanel bubble + two-tone caption),
                         # HotKeyManager (Carbon)
  tinyflow-cli/          # offline CLI: info, import-pack, decode, lid, hold
Tests/TinyFlowCoreTests/
scripts/
  build-tinyasr.sh       # fetch pinned revision into ignored build/tinyasr; cargo build arm64 static lib
  prepare-runtime-models.sh # stage + SHA-256 verify VAD/TinyPar/TinyLID
  build-app.sh           # swift build, icon, assemble + sign build/TinyFlow.app
  make-icon.swift        # programmatic icon iconset generator (no binary artwork committed)
  make-test-audio.sh     # say + afconvert 16 kHz mono test fixtures
  ci.sh                  # swift test + build + bundle/sign checks + no-network scan + SHA-256
Resources/Info.plist
third_party/TinyASR-LICENSE.txt
docs/{PLAN,ARCHITECTURE,STATE}.md
```

Build outputs, downloaded models/packs and test audio stay git-ignored. No APKs/models/secrets/
device data in git.

## Milestones

### M0 — Technical spike (complete)
Goal: prove the hard parts before building full UX.
1. SwiftPM skeleton + build script that builds the pinned TinyASR static lib for
   `aarch64-apple-darwin` and links it into CLI and bare status-item `.app`. **Done.**
2. Decode real speech through TinyASR: `say` + `afconvert` 16 kHz mono audio, verified en/ar pack
   from local cache, streaming `partial`/`commit`/`replace` events + final text, TinyLID on the
   same audio. **Done (see STATE.md).**
3. Prove insertion path in bare menu-bar app: Accessibility API into focused text field and
   clipboard+⌘V fallback; secure-field rejection. **Done (see STATE.md).**
4. Measure: app/binary size, RSS with/without model, load time, real-time factor, idle CPU.
   **Done and recorded in STATE.md.**
5. README build/run instructions + docs recreated. **Done.**

Acceptance: one command builds the app; CLI decodes English + Arabic correctly; menu-bar test
insert lands in another app; measurements recorded; no network APIs in app target. **Met.**

### M1 — Shell & models (complete)
SwiftPM package layout; `.app` bundler + Info.plist/resources/icon; permissions onboarding
(Microphone, Accessibility; Input Monitoring only if keyboard hold added); pack import UI with
size/SHA verification and pack manager; settings/preferences; menu-bar menu; status item toggle;
last-dictation UI; local CI script.

Delivered: generated `TinyFlow.icns`; `NSMicrophoneUsageDescription`; programmatic AppKit
settings window (General / Languages & Packs / Voice / Permissions) with sidebar; searchable
94-language picker; `NSOpenPanel` gzip import with progress, exact size/SHA-256 verification and
wrong-pack guard; installed pack table with Verify/Delete/Reset Speech Engine; auto-detect
checklist enforcing two acoustically distinct ready languages; UserDefaults preferences with
tested defaults; permissions status/request/System Settings links; menu-bar enable toggle;
memory-only 2-minute Last dictation with Copy/Dismiss; 24 unit tests; CI expanded to check icon,
microphone usage description, bundle/signing and no-network invariants. See STATE.md for M1
verification evidence and measurements.

### M2 — Dictation loop & bubble (complete)
AVAudioEngine capture/resampling; streaming decoder with partials; `NSPanel` bubble + caption;
hold/tap gestures; global hotkey; auto-language TinyLID; context biasing; optional auto-finish;
idle unload; cancellation/error handling; test with `say` and microphone.

Delivered: `AudioCapture` (`AVAudioEngine` tap → `AVAudioConverter` → 16 kHz mono float, 640-sample
chunks, nonisolated realtime callback, interruption handling); `DecoderStream` + `StreamUpdate`
for streaming previews/commits/replace events; `DictationController` with serial high-QoS
`StreamingEngine`, backpressure, decoder cache, EngineGuard, TinyLID cadence (1.5 s first / 0.5 s
poll / 5 s pre-speech window / 4 s wait / p ≥ 0.5 / 30 s tail / 60 s replay), context biasing,
optional 6 s auto-finish, 5-minute idle unload, cancel/fail generation guards and Last dictation
on rejected insertion; `BubbleView` + `BubbleController` (non-activating all-Spaces `NSPanel`
bubble, level waveform, ✕/✓, drag with saved position, two-line two-tone caption via
`LiveCaption`, hold/tap gestures with event-timestamp 170 ms threshold); Carbon `HotKeyManager`
default `⌃⌥Space` (Finder owns `⌥⌘Space`); 28 unit tests. Verified with `say` audio files and a
real 48 kHz USB microphone; see STATE.md for evidence and measurements.

### M3 — Insertion & post-processing (complete)
Accessibility insertion and clipboard fallback/restore; secure-field fail-closed; track only own
inserted text for spacing/delete commands; port `Utterance` (fillers, replacements, terminal
cleanup, commands where reliable) with Swift unit tests mirroring Android behaviour; multi-display/
Spaces positioning; polish.

Delivered: single-use `TargetSession` guard with metadata identity (pid, role/subrole,
editability, `AXIdentifier`, frame), 0.12 s listening monitor and 1.2 s finalization retry;
`AccessibilityBridge.captureTarget` (fail-closed secure/non-editable/no-trust) and
`kAXSelectedTextAttribute` settable precheck before AX write so non-settable custom AX elements
fall back to clipboard + ⌘V with pasteboard restore; rejected text saved to Last dictation;
`Utterance` (terminal bundle detection + explicit `voice.terminal`, replacement rules with
literal `$` escaping and regex `$1` templates, conservative EN/AR filler removal, whole-utterance
commands, `literal` prefix, `back space` ASR alias); `InsertedBuffer` own-text tracking for
spacing, delete-that/delete-word/backspace; `CommandExecutor` synthetic-key execution for editing
commands; `BubblePlacement` pure multi-display bubble/caption clamping; 5-minute recording cap
saving timed-out transcripts to Last dictation; `FileAudioSource` multi-WAV sequence + 0.3 s lead;
Voice settings **Terminal mode everywhere** checkbox; 54 unit tests (26 new: UtteranceTests,
InsertedBufferTests, BubblePlacementTests; terminal preference default assertion). Verified end-to-end with
proof hosts (target change abort, secure start block, secure finalization rejection → Last
dictation, fallback paste, terminal/replacements/fillers, commands, own-text safety, recording
cap, drag/persist); see STATE.md for evidence and measurements.

### M4 — Hardening & distribution (complete)
Crash/edge-case checks, memory/CPU profiling, local CI green; manual insertion app matrix
(native AppKit, Electron/VS Code, Termius, Safari); README/install docs; sign/notarize if
Developer ID available; DMG + SHA-256; tag/release. Do not commit build artifacts.

Delivered: hard-coded crash marker recovery verified end-to-end; disable-during-listening
cancel; multi-item/custom-type pasteboard snapshot/restore; safe AX element casts; `focusedElement`
application fallback + start retries for lazy browser AX; Electron activation preparation
(`AXManualAccessibility` via `NSWorkspace` activation/launch with delayed retries); web-content
detection (`AXWebArea` parent chain) with clipboard-paste preference fixing silent Safari/Electron
AX write success; CRLF replacement-rule parsing fix; `HardeningTests` (9 edge tests, 63 total);
`package-release.sh` (compressed DMG + verified mount/signature + SHA-256, optional notarization
path), CI packaging check; `NSHumanReadableCopyright`; `docs/RELEASE.md` install/release guide;
real app matrix: TextEdit (AX), Safari (clipboard, verified via page title), Obsidian Electron
(clipboard, saved note verified, clipboard restored), Terminal.app (auto terminal cleanup,
verified in `cat > file`); VS Code/Termius unavailable on this machine. Profile: 8 consecutive
dictations no RSS growth trend (peak 181,280 KiB, end 170,416 KiB, after unload 165,088 KiB),
~2.66 s CPU time per 4.3 s audio; idle 44,288 KiB / 0.0% CPU. Packaged `TinyFlow-0.1.0.dmg`
(7,833,799 B; SHA-256 `34ba2af4…678ac0`), ad-hoc signed/not notarized because no Developer ID
certificate is installed; tagged `v0.1.0`. See STATE.md and RELEASE.md.

## Known risks / open questions

- **Accessibility insertion varies by app:** native AppKit uses AX; Safari/web content and
  Electron/Chromium use clipboard paste because their AX trees can report success while ignoring
  writes. TextEdit, Safari, Obsidian and Terminal.app were verified in M4; VS Code, Termius and
  other forks remain untested. Electron apps get `AXManualAccessibility` enabled on activation;
  an already-focused Electron app may need one click in the field before its first dictation.
- **Global hotkey permissions:** Carbon hotkey avoids Input Monitoring for toggle; event-tap
  hold-to-talk needs Input Monitoring. Accessibility permission is required for AX insertion.
- **NSPanel across Spaces/full-screen and multiple displays:** `BubblePlacement` clamps bubble
  and caption to visible frames across screens in unit tests; physical multi-display/full-screen
  verification still needs a multi-monitor host (single display here).
- **Audio input formats / Bluetooth devices:** `AVAudioConverter` handles 44.1/48 kHz; verify
  default-device changes and input permission TCC prompt.
- **No keyboard metadata like Android's `inputType`:** terminal detection uses the frontmost
  app bundle ID (known terminal bundle list) or the explicit Terminal mode setting; unknown
  terminal forks need the explicit setting.
- **Notarization:** clean sharing with family needs Apple Developer ID Application certificate;
  current machine has Apple Development only. Build/verify locally first.
- **Model/pack licensing:** TinyASR Apache-2.0; verify model pack/model licenses before bundling
  or recommending; keep `NOTICE` updated for macOS.
