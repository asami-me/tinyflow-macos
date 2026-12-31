# TinyFlow for macOS — Architecture & Behaviour Spec

This is the maintainer map for the macOS app. The Android app's behaviour and
[`docs/ARCHITECTURE.md`](https://github.com/asami-me/tinyflow/blob/main/docs/ARCHITECTURE.md)
were used as the feature spec; the Swift/AppKit implementation is written fresh and copies no
Kotlin/Java/C implementation source. Current milestone state and measurements live in
[STATE.md](STATE.md).

## Product invariants

These are deliberate constraints. Preserve them when fixing bugs or adding features.

- **No keyboard replacement.** TinyFlow floats above whatever app has focus; it never replaces an
  IME or input method.
- **100% offline / no network code.** App targets contain no URL literals, `URLSession`/Network/
  WebKit code or network entitlements. Local CI scans sources and linked frameworks. Language
  packs are downloaded in a browser and imported through a file picker after size + SHA-256 checks.
- **Audio stays in memory.** 16 kHz mono float/PCM16 audio is held only for the active utterance
  and discarded after decoding/cancel. No recordings are written to disk.
- **Never read editor contents.** Insertion inspects only the focused element's role/subrole and
  editability, then writes `kAXSelectedTextAttribute`. It never reads `kAXValueAttribute` or
  surrounding text. Spacing/delete-word/undo tracking (M3) may use only text TinyFlow itself
  inserted.
- **Fail closed.** Secure fields always win over editability and are rejected before any AX write
  or clipboard paste. Unrecognised/non-editable focused elements are rejected. Focus/editor changes
  while dictating cancel rather than inserting into the wrong place. An AX failure falls back to
  clipboard paste only for an identified editable target.
- **Deterministic local post-processing only.** No LLM/cloud rewrite. Filler removal touches only
  conservative English/Arabic hesitation sounds; ambiguous Arabic discourse words (`يعني`, `طب`,
  `بص`, `آه`) stay untouched.
- **User defaults (M1+):** manual ✓ finish; optional 6 s long-pause auto-finish **off**; remove
  fillers **on**; spoken commands **on**; auto-detect requires at least two ready packs covering
  acoustically distinct `lidKey`s.
- **Lean always-ready:** microphone is not opened at idle; models unload after 5 minutes idle;
  recording cap 5 minutes.

## Modules and current layout

```
Sources/CTinyASR/        Vendored Apache-2.0 C headers (tinyasr.h, tinylid.h) + linker flags
Sources/TinyFlowCore/    Pure Swift, no AppKit: Language/PackCatalog, Models/PackStore
                         (import/verify/delete/installedPacks), Transcript parser, AudioLoader
                         (16 kHz PCM16/WAV), InsertionPolicy, LiveCaption (tail/two-tone math),
                         Preferences (UserDefaults-backed), LastDictation (memory-only 2 min),
                         EngineGuard (load markers)
Sources/TinyFlowASR/     Swift bridge: TinyASRModel/Session, Decoder (streaming events),
                         LanguageDetector (TinyLID + Silero VAD)
Sources/TinyFlowMac/     AppKit LSUIElement shell: status item/menu, settings window
                         (General, Languages & Packs, Voice, Permissions), language picker sheet,
                         permissions helpers, AX insertion, clipboard+⌘V fallback/restore,
                         AppModel, UIBuilder, AudioCapture, DictationController, BubbleView,
                         BubbleController, HotKeyManager
Sources/tinyflow-cli/    Offline developer CLI: info, import-pack, decode, lid, hold
Tests/TinyFlowCoreTests/ Unit tests for parser, catalog/pack verification, audio, insertion
                         policy, preferences/auto-detect, Last dictation, EngineGuard
```

`TinyFlowCore` stays independent of AppKit and of the native engine where possible; `TinyFlowASR`
links `libtinyasr.a`; `TinyFlowMac` links AppKit/ApplicationServices/Carbon and contains no network
framework. Build outputs and downloaded models/packs are git-ignored.

## ASR integration (TinyASR C API)

- **Pinned engine:** TinyASR revision `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`, built with
  `cargo build --release --lib --features c-api --target aarch64-apple-darwin`. The script verifies
  the upstream tree is clean at the pinned revision and that the vendored public headers match it
  byte-for-byte.
- **Threads:** the model is configured once at load with `tinyasr_set_threads(m, P)` where `P` is
  `hw.perflevel0.physicalcpu` (4 on the M4 test Mac), falling back to active processors. Inference
  runs on one dedicated `.userInitiated` serial queue (implemented M2).
- **Load:** `tinyasr_load_file(asr, vad, err)` then `tinyasr_set_para_file(model, para, err)`.
  Runtime files are `silero_vad.onnx`, `tinypar.tpar`, `tinylid.bin` beside the language pack.
- **Session:** `tinyasr_session_new(model, language, NULL, beam=4, low_cpu=0)`; optional
  `tinyasr_session_set_context(session, text, ...)` for context biasing (shallow fusion).
- **Push/finish:** `tinyasr_session_push` takes 16 kHz mono float samples in `[-1,1]` and returns
  a JSON event array; `tinyasr_session_finish` flushes remaining/full-context events. M0/CLI uses
  800-sample (50 ms) chunks, matching the planned live cadence.
- **Event semantics (`Transcript`):**
  - `commit`: append final words to committed text, clear the live partial.
  - `replace`: TinyPar full-context reflow at finish replaces all committed words (observed when
    text exceeds ~300 chars with TinyPar loaded).
  - `partial`: `open` + `tail` words replace the previous live guess. Each word has `join`; when
    false, a space is inserted between words if neither side is whitespace. `preview()` combines
    committed text and the partial honoring the partial's `join` flag; `committedLength` is UTF-16
    length (for two-tone caption colouring).
  - `eou`: end-of-turn probability; the parser keeps the maximum until `takeEou()` consumes it.
  - Only final full-context words (`finalText`, trimmed) are ever inserted; partials stay in the
    bubble.
- **TinyLID:** `tinylid_load` + `tinylid_set_vad` (returns 0 on success), threads set to
  performance cores, then `tinylid_detect(samples, n, "en,ar,...", &lang, &p)`. Input is capped at
  480,000 samples (30 s). M0 CLI detects on a whole clip; the M2 live cadence follows Android's
  spec (implemented in M2): buffer/detect after 1.5 s, poll every 0.5 s up to 5 s before speech,
  accept probability ≥ 0.5, wait up to 4 s after a first candidate, keep only the newest 30 s tail
  and replay up to 60 s of pre-detection audio into the chosen decoder.

## Models and language packs

- **Pinned Hugging Face revision:** `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239`. `Language.swift`
  holds the complete 94-language / 37-pack catalog (codes, labels, shared pack mapping, pinned
  compressed bytes and SHA-256).
- **Runtime models (bundled, Apache-2.0, SHA-256 verified at build/ensure time):**
  `silero_vad.onnx` (2,204,103 B), `tinypar.tpar` (809,036 B), `tinylid.bin` (4,443,098 B).
  `scripts/prepare-runtime-models.sh` stages them from an explicit path, a sibling Android
  checkout, or the pinned Hugging Face `.gz` files, then verifies size/SHA-256; `build-app.sh`
  copies them into `TinyFlow.app/Contents/Resources/models/`.
- **Storage:** `~/Library/Application Support/TinyFlow/Models/<REV>/` contains runtime models,
  unpacked `<pack>.tzf` and `<pack>.sha256` sidecars.
- **Import (`PackStore.importPack`):** browser-downloaded `.tzf.gz` → verify exact compressed size
  and SHA-256 → stream-decompress (zlib) while hashing → verify known extracted hash for
  `ar.tzf`/`en-ru-uk.tzf` → atomically install `<pack>.tzf` → write sidecar. `ensureRuntime`
  copies verified runtime files beside packs when missing/wrong. `verifyPack` returns `true`/
  `false` or `nil` when no checksum is known. Pack manager UI lives in Languages & Packs (M1).
- No network API is linked or referenced by app targets.

## Insertion

`AccessibilityBridge` uses the system-wide AX element only to inspect the focused element:
`AXRole`, `AXSubrole`, `AXIsEditable` (never value or surrounding text).

`InsertionPolicy` classifies targets:
- `AXSecureTextField` role or subrole → **secure → reject** (even if claimably editable).
- `AXIsEditable == true`, or role in `AXTextField`/`AXTextArea`/`AXComboBox`/`AXSearchField` →
  **editable**.
- Anything else / no focused element → **not editable → reject**.

For editable targets, auto mode first calls `AXUIElementSetAttributeValue(element,
kAXSelectedTextAttribute, text)`. If that fails, it falls back to `ClipboardInserter`: snapshot
the pasteboard (all items/types/data), place the text as a transient pasteboard item, post ⌘V via
`CGEvent`, wait ~180 ms, then restore the original pasteboard. Clipboard-only mode is available for
proof/testing. Rejections return an explicit reason; rejected real dictation is stored in the
memory-only 2-minute Last dictation and shown in the caption (M2). Target-identity guards and
post-processing are M3; M0 menu-bar actions remain available.

## Audio pipeline

- **M0:** `AudioLoader` reads 16 kHz mono PCM16 `.wav` (RIFF chunks) or raw `.pcm` into float
  samples in `[-1,1]`. `scripts/make-test-audio.sh` generates fixtures with `say` + `afconvert`
  (`LEI16@16000`, mono).
- **M2 implemented:** `AudioCapture` installs an `AVAudioEngine` input tap on the current default
  input format (e.g. 48 kHz mono), converts with `AVAudioConverter` to 16 kHz mono float32, buffers
  residual and emits 640-sample (40 ms) chunks with RMS level. The tap callback is built in a
  nonisolated helper so the realtime audio thread never touches MainActor-isolated code (this
  crashed before it was fixed — see STATE.md). Capture starts only on press (`AudioCapture` opened
  on demand; stopped immediately on finish/cancel/fail); `AVAudioEngineConfigurationChange`
  interrupts recording with a caption error. Cancel discards buffers; finish flushes residual.
- **QA source:** when `TINYFLOW_AUDIO_FILE=<16k mono WAV>` (or `--audio-file <wav>`) is set,
  `FileAudioSource` feeds the same chunk handler in real time followed by 7 s of silence for
  deterministic bubble/auto-finish/LID tests. `TINYFLOW_IDLE_UNLOAD_SECONDS` overrides the idle
  unload delay for QA. Normal app behaviour is unchanged unless these hooks are set.

## Dictation loop, bubble and hotkey (M2 implemented)

- **Controller (`DictationController`, MainActor):** state machine `idle → listening → processing →
  idle`. `start()` validates enabled/preferences/pack, microphone permission, increments a
  generation id, enters `.listening`, queues `engine.begin` and starts the audio source; capture
  failure invalidates the generation, cancels the engine, returns to idle and reports an error.
  `finish()` enters `.processing`, stops/flushed capture and queues `engine.finish`. `cancel()`
  invalidates the generation, stops capture, queues `engine.cancel` and returns to idle. Stale
  events from old generations are ignored, including after engine failures.
- **Inference worker (`StreamingEngine`):** owns the serial `.userInitiated` queue, cached
  `Decoder` per pack path, `LanguageDetector` (TinyLID) and the active `ActiveSession`;
  `EngineGuard.markLoading/clearLoading` wraps model loads and a blocked guard fails the session.
  Audio pushes count pending chunks under a lock and fail with “Speech recognition fell behind”
  if more than 250 chunks (10 s) queue up. The decoder emits streaming previews; partial UI updates
  are throttled to 80 ms, while committed-length changes flush immediately. Only `stream.finish()`
  final text is returned for insertion.
- **Language selection:** fixed mode loads the selected pack immediately. Auto mode builds ordered
  candidates from ready auto-detect languages (distinct `lidKey`s, selected language first) and
  buffers audio until TinyLID accepts a language: first check at 24,000 samples (1.5 s), poll every
  8,000 (0.5 s), rolling 80,000-sample (5 s) pre-speech window, RMS gate
  200/32768, accept p ≥ 0.5, wait up to 64,000 samples (4 s) after the first candidate, newest
  480,000 samples (30 s) tail for LID, replay cap 960,000 (60 s). On selection it creates a stream
  with `preferences.contextWords` as context and replays buffered audio. TinyLID failure or missing
  candidate falls back to the latest/fixed ready language; a missing pack surfaces a caption error.
- **Auto-finish / idle unload:** when `voice.autoFinish` is on, the worker tracks transcript
  activity (preview/committed changes) and finishes after 6 s of inactivity once speech was seen
  (off by default). After finish/cancel/fail a main-actor timer unloads the decoder + TinyLID after
  5 minutes (default; QA override above). No audio is captured while idle.
- **Bubble & caption (`BubbleController`, `BubbleView`, `BubblePanel`/`CaptionPanel`):** two
  borderless `.nonactivatingPanel` `NSPanel`s (`canBecomeKey=false`, `.floating`, collection
  behavior `canJoinAllSpaces + fullScreenAuxiliary + ignoresCycle`, `hidesOnDeactivate=false`).
  Idle bubble 54×54 dark circle with static waveform; recording/processing pill 168×54 with ✕,
  level-reactive 5-bar waveform (smoothed `max(level, prev*0.72)`), ✓ (recording only) or spinner
  (processing). Bubble anchor is an `anchorCenter` clamped to `visibleFrame` so expanding near the
  screen edge does not drift the idle position; dragging updates anchor and saves the idle origin
  in `UserDefaults` (`bubble.x`, `bubble.y`). Caption is a non-interactive 360×54 panel above the
  bubble (below if no room), showing the newest 120 characters via `LiveCaption.tail` at a word
  boundary; committed text is white and in-progress text cyan, aligned by UTF-16
  `committedLength`. Arabic RTL renders in the same pill. Transient messages (no speech, missing
  pack, rejected insertion, capture errors) auto-hide after 3.4 s.
- **Gestures:** idle mouse-down starts dictation immediately (primes capture) and records event
  timestamp; a press shorter than 170 ms is a tap → hands-free (stays listening until ✓/hotkey);
  ≥170 ms is hold-to-talk → release finishes. Dragging beyond 6 px cancels an in-progress press
  and moves the window; dragging the expanded pill/window moves it without cancelling. ✕ cancels
  (also available while processing); ✓ finishes. Mouse-up hit testing uses explicit button rects.
  Disabling TinyFlow hides the bubble and cancels active dictation via the AppModel observer.
- **Hotkey (`HotKeyManager`):** Carbon `RegisterEventHotKey` + `InstallEventHandler` on
  `GetApplicationEventTarget()`, default **⌃⌥Space** (`controlKey | optionKey`, Space), logging
  registration success/failure. `⌥⌘Space` was dropped because macOS Finder owns that shortcut
  (synthetic and real presses opened Finder search instead of toggling). The hotkey toggles
  hands-free; no Input Monitoring is requested.
- **Last dictation / errors:** on finish, empty text shows “No speech detected”; insertion
  rejection (secure field fail-closed, non-editable target, no AX trust) stores the text via
  `AppModel.setLastDictation` (memory-only 2 min) and shows a caption notice. Insertion uses the
  M0/M1 `Inserter` path; target-identity guards are M3.

## Shell, models UI and preferences (M1 implemented)

- **App bundle:** `LSUIElement=true`, `NSMicrophoneUsageDescription`, generated `TinyFlow.icns`,
  bundled verified runtime models and third-party notices; ad-hoc signed by default with
  `TINYFLOW_SIGN_IDENTITY` support. No network framework or URL literals in app targets.
- **Menu-bar status item:** waveform icon (slashed when disabled), menu with Open TinyFlow…,
  TinyFlow Enabled toggle (persists `app.enabled`), Copy/Dismiss Last Dictation, permissions
  summary + onboarding link, Insertion Test submenu (AX → clipboard fallback / clipboard-only),
  last action line and Quit. Opening the window activates the accessory app.
- **Settings window:** programmatic AppKit sidebar with General, Languages & Packs, Voice and
  Permissions sections; first launch opens General (`app.hasOpenedBefore`), later launches stay
  menu-bar-only. `--section <general|languages|voice|permissions>` opens a section for
  QA/screenshots and `--probe-auto`/`--probe-clipboard` retain the M0 insertion proof.
- **General:** Enable TinyFlow checkbox, selected language/auto-detect + pack readiness summary,
  Quick buttons to Languages/Permissions, and Last dictation box with Copy/Dismiss.
- **Languages & Packs:** searchable 94-language picker sheet (native names, codes, installed
  checkmark); `NSOpenPanel` import for the selected language's `.tzf.gz` with background
  verification/decompression, progress indicator, status text, wrong-pack filename guard and
  error alert; auto-detect checkbox + checklist of ready languages (requires ≥2 distinct
  `lidKey`s); installed pack table (pack, size, checksum state) with Verify (background SHA-256),
  Delete (confirmation, removes file+sidecar, reconciles selected/auto preferences, resets
  EngineGuard) and Reset Speech Engine.
- **Voice:** persisted toggles Spoken commands (default on), Remove fillers (default on),
  Finish after long pause 6 s (default off); Context words field; Replacement rules text view;
  all edits save immediately to UserDefaults.
- **Permissions:** Microphone status (`AVCaptureDevice.authorizationStatus`), Request Access
  (`AVCaptureDevice.requestAccess`) or Open System Settings; Accessibility status
  (`AXIsProcessTrusted`), Request prompt (`AXIsProcessTrustedWithOptions` with prompt) or Open
  System Settings; refresh on window becoming key. Input Monitoring is explicitly not requested.
- **Preferences keys (UserDefaults):** `app.enabled` (true), `app.hasOpenedBefore`,
  `models.language` (en), `models.auto` (false), `models.auto_languages` (string array),
  `voice.commands` (true), `voice.autoFinish` (false), `voice.fillers` (true), `voice.context` (""),
  `voice.replacements` (""). `select(language)` turns auto off and records ready languages as auto
  candidates; `setAuto` stays off unless `canAuto()` (≥2 distinct ready `lidKey`s);
  `reconcilePacks()` repairs selection/auto after pack deletion.
- **Last dictation:** `LastDictation` value type, 120 s lifetime, memory only; `AppModel` schedules
  a 1 s expiry timer only while populated; rejection of an insertion (including the menu test
  phrase) stores text; Copy writes the general pasteboard; Dismiss clears. No persistence.
- **EngineGuard:** `engine_loading` / `engine_blocked` markers under
  `~/Library/Application Support/TinyFlow/`; pack deletion and Reset Speech Engine clear them.

## UX specs (M2 implemented, M3 planned)

- **Floating bubble (M2 implemented):** non-activating `NSPanel` joining all Spaces/full-screen
  (`canJoinAllSpaces`, `fullScreenAuxiliary`), compact idle button and expanded pill with ✕ /
  level meter / ✓, separate non-touchable two-line live caption (committed ink + in-progress
  accent), hold/tap/drag gestures.
- **Dictation loop (M2 implemented):** capture and gesture behavior above; hold-to-talk finishes on
  release; hands-free finishes on ✓ by default; optional 6 s transcript inactivity auto-finish (off
  by default).
- **Global hotkey (M2 implemented):** Carbon `RegisterEventHotKey` default `⌃⌥Space` toggles
  hands-free; keyboard hold-to-talk via event tap is optional and would need Input Monitoring.
- **Session/target guards (M3):** one single-use target (app + field identity), fail closed on
  editor change/focus loss; during finalization retry target lookup briefly and keep rejected text
  in Last dictation.
- **Post-processing (`Utterance`, M3):** terminal-like fields (detected by frontmost app bundle ID
  or explicit setting on macOS, not Android `inputType`) get trim/lowercase/trailing punctuation
  cleanup preserving dot tokens (`.`, `..`, `.env`); replacement rules `phrase => replacement`
  and `re:pattern => replacement` run next; `literal …` bypasses commands/fillers; conservative
  EN/AR filler removal; whole-utterance commands (new line/paragraph, delete that/undo, delete
  word, backspace, clear all, select all, copy, cut, paste, press enter/send/submit, punctuation).
  Only text TinyFlow itself inserted informs spacing/delete commands. Swift unit tests mirror
  Android's behavior for these rules.
- **Lifecycle:** models unload after 5 minutes idle (M2); no audio polling at rest (M2); Last
  dictation expires after 2 minutes (M1). 5-minute recording cap and clearing Last dictation on
  new dictation/app switch remain for M3/M4.

## Extension points (not implemented)

`Decoder`/`TinyASRModel`/`PackStore` form the engine boundary. A future `AsrEngine` protocol
could support alternate engines without changing insertion, post-processing or UI; parked until
real accuracy evidence justifies it.

## Build, test and tooling

- `scripts/build-tinyasr.sh`: sparse-checkout pinned TinyASR into ignored `build/tinyasr/`, verify
  clean tree + header equality, build arm64 static lib, copy to `build/tinyasr/lib/libtinyasr.a`.
- `scripts/build-app.sh`: one-command build of TinyASR, runtime models, SwiftPM release products,
  generated icon, `build/TinyFlow.app` bundle (Info.plist, verified resources, notices) and code
  signing (ad-hoc by default; `TINYFLOW_SIGN_IDENTITY` for a real identity).
- `scripts/ci.sh`: local gate — unit tests, release build, bundle/sign checks, LSUIElement check,
  missing-resource checks, no-network source scan + `otool -L` framework check, sizes/digests.
- Tests (`Tests/TinyFlowCoreTests`, 28 tests): transcript event parsing/join/UTF-16/eou/replace,
  full catalog integrity + pinned hashes, pack sidecar/fallback verification, import rejection on
  bad size, runtime verification + installed pack listing/deletion, PCM16/WAV loading, insertion
  policy secure/editable/fallback rules, preferences defaults/selection/auto-detect/reconcile,
  Last dictation expiry/clear, EngineGuard markers/reset, LiveCaption tail/word-boundary/UTF-16
  committed-length alignment.
