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
                         (16 kHz PCM16/WAV), InsertionPolicy, Preferences (UserDefaults-backed),
                         LastDictation (memory-only 2 min), EngineGuard (load markers)
Sources/TinyFlowASR/     Swift bridge: TinyASRModel/Session, Decoder (streaming events),
                         LanguageDetector (TinyLID + Silero VAD)
Sources/TinyFlowMac/     AppKit LSUIElement shell: status item/menu, settings window
                         (General, Languages & Packs, Voice, Permissions), language picker sheet,
                         permissions helpers, AX insertion, clipboard+⌘V fallback/restore,
                         AppModel, UIBuilder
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
  will run on a dedicated high-QoS serial queue (M2).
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
  spec: buffering/detecting after 1.5 s, poll every 0.5 s up to 5 s before speech, accept
  probability ≥ 0.5, wait up to 4 s after a first candidate, keep only the newest 30 s tail.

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
  `false` or `nil` when no checksum is known. Delete/manager UI arrives in M1.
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
proof/testing. Rejections return an explicit reason; M1–M3 add Last dictation (2 min, memory only)
and the bubble/toast UX. M0 menu-bar actions run inside the bare status-item app.

## Audio pipeline

- **M0:** `AudioLoader` reads 16 kHz mono PCM16 `.wav` (RIFF chunks) or raw `.pcm` into float
  samples in `[-1,1]`. `scripts/make-test-audio.sh` generates fixtures with `say` + `afconvert`
  (`LEI16@16000`, mono).
- **M2 planned:** `AVAudioEngine` input tap → `AVAudioConverter` → 16 kHz mono float; bounded
  queue; prime capture on press; no microphone open at idle; discard audio on cancel.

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

## Planned UX (M2–M3 specs)

- **Floating bubble (M2):** non-activating `NSPanel` joining all Spaces/full-screen
  (`canJoinAllSpaces`, `fullScreenAuxiliary`), compact idle button and expanded pill with ✕ /
  level meter / ✓, separate non-touchable two-line live caption (committed ink + in-progress
  accent), hold/tap/drag gestures.
- **Dictation loop (M2):** capture and gesture behavior above; hold-to-talk finishes on release;
  hands-free finishes on ✓ by default; optional 6 s transcript inactivity auto-finish (off by
  default).
- **Global hotkey:** Carbon `RegisterEventHotKey` default `⌥⌘Space` toggles hands-free; keyboard
  hold-to-talk via event tap is optional and would need Input Monitoring.
- **Session/target guards (M3):** one single-use target (app + field identity), fail closed on
  editor change/focus loss; during finalization retry target lookup briefly and keep rejected text
  in Last dictation.
- **Post-processing (`Utterance`):** terminal-like fields (detected by frontmost app bundle ID or
  explicit setting on macOS, not Android `inputType`) get trim/lowercase/trailing punctuation
  cleanup preserving dot tokens (`.`, `..`, `.env`); replacement rules `phrase => replacement`
  and `re:pattern => replacement` run next; `literal …` bypasses commands/fillers; conservative
  EN/AR filler removal; whole-utterance commands (new line/paragraph, delete that/undo, delete
  word, backspace, clear all, select all, copy, cut, paste, press enter/send/submit, punctuation).
  Only text TinyFlow itself inserted informs spacing/delete commands. Swift unit tests mirror
  Android's behavior for these rules.
- **Lifecycle:** unload models after 5 minutes idle; 5-minute recording cap; no audio polling at
  rest; clear Last dictation after 2 minutes / new dictation / app switch.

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
- Tests (`Tests/TinyFlowCoreTests`, 24 tests): transcript event parsing/join/UTF-16/eou/replace,
  full catalog integrity + pinned hashes, pack sidecar/fallback verification, import rejection on
  bad size, runtime verification + installed pack listing/deletion, PCM16/WAV loading, insertion
  policy secure/editable/fallback rules, preferences defaults/selection/auto-detect/reconcile,
  Last dictation expiry/clear, EngineGuard markers/reset.
