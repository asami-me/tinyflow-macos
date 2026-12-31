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
- **Never read editor contents.** Insertion inspects only the focused element's role/subrole,
  editability, parent-role chain (to detect `AXWebArea`) and identity metadata (`AXIdentifier`,
  pid, on-screen frame), then writes `kAXSelectedTextAttribute` or falls back to clipboard paste.
  It never reads `kAXValueAttribute`, selected text or surrounding text. Spacing/delete-that/
  delete-word/backspace tracking uses only text TinyFlow itself inserted.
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
                         Utterance (replacements, fillers, terminal cleanup, commands),
                         InsertedBuffer (own-text tracking), BubblePlacement (multi-display math),
                         Preferences (UserDefaults-backed), LastDictation (memory-only 2 min),
                         EngineGuard (load markers)
Sources/TinyFlowASR/     Swift bridge: TinyASRModel/Session, Decoder (streaming events),
                         LanguageDetector (TinyLID + Silero VAD)
Sources/TinyFlowMac/     AppKit LSUIElement shell: shared Theme (adaptive Paper/Night + Ink/Lime
                         tokens & custom controls), status item/menu, tabbed companion window
                         (Main, Languages, Voice, Permissions), language picker sheet,
                         permissions helpers, AX insertion + async target capture, non-blocking
                         clipboard+⌘V fallback/restore, DictationTarget (single-use guard),
                         CommandExecutor, AppModel, UIBuilder, AudioCapture, DictationController,
                         BubbleView, BubbleController, HotKeyManager
Sources/tinyflow-cli/    Offline developer CLI: info, import-pack, decode, lid, hold
Tests/TinyFlowCoreTests/ Unit tests for parser, catalog/pack verification, audio, insertion
                         policy, preferences/auto-detect, Last dictation, EngineGuard, LiveCaption,
                         Utterance/InsertedBuffer/BubblePlacement, Hardening edge cases
```

`TinyFlowCore` stays independent of AppKit and of the native engine where possible; `TinyFlowASR`
links `libtinyasr.a`; `TinyFlowMac` links AppKit/ApplicationServices/Carbon and contains no network
framework. Build outputs and downloaded models/packs are git-ignored.

## ASR integration (TinyASR C API)

- **Pinned engine:** TinyASR revision `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`, built with
  `cargo build --release --lib --features c-api --target aarch64-apple-darwin`. The script verifies
  the upstream tree is clean at the pinned revision and that the vendored public headers match it
  byte-for-byte.
- **Threads:** models and TinyLID share Apple's GCD workqueue via `tinyasr_set_parallel_for` /
  `tinylid_set_parallel_for` (`DispatchQueue.concurrentPerform`), capped at `min(4, P)` where `P`
  is `hw.perflevel0.physicalcpu` (4 on M4), spawning zero extra idle worker threads even with two
  cached packs plus TinyLID. Inference runs on one dedicated `.userInitiated` serial queue.
- **Load:** `tinyasr_load_file(asr, vad, err)` then `tinyasr_set_para_file(model, para, err)`.
  Runtime files are `silero_vad.onnx`, `tinypar.tpar`, `tinylid.bin` beside the language pack.
- **Session:** `tinyasr_session_new(model, language, NULL, beam=4, low_cpu=1)` (greedy live
  streaming previews with full `beam=4` on sentence-end and finish); optional
  `tinyasr_session_set_context(session, text, ...)` for context biasing (shallow fusion).
- **Push/finish:** `tinyasr_session_push` takes 16 kHz mono float samples in `[-1,1]` and returns
  a JSON event array (empty `"[]"` responses bypass JSON parsing); `tinyasr_session_finish` flushes
  remaining/full-context events. Live capture pushes 640-sample (40 ms) chunks matching TinyASR's
  native frame stride.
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

## Insertion and target guard (M3 implemented)

`AccessibilityBridge` uses the system-wide AX element only to inspect the focused element's
role, subrole, editability and metadata (`AXIdentifier`, `AXPosition`, `AXSize`, pid). It never
reads `AXValue`, selected text or surrounding content.

`InsertionPolicy` classifies targets:
- `AXSecureTextField` role or subrole → **secure → reject** (even if claimably editable).
- `AXIsEditable == true`, or role in `AXTextField`/`AXTextArea`/`AXComboBox`/`AXSearchField` →
  **editable**.
- Anything else / no focused element → **not editable → reject**.

**Single-use target guard:** when dictation starts, `captureTarget()` snapshots the focused editable
target into `CapturedTarget` (element, pid, bundle ID, role/subrole/editability, identifier,
frame, `isWebContent`). `TargetSession` stores it; a 0.12 s main-run-loop monitor re-reads the focused target
while listening and aborts (cancels dictation, clears tracking, caption “Editor changed. Nothing
inserted.”) on any mismatch or loss. `matches` requires same pid/role/subrole/editability/
identifier/frame/web flag and either `CFEqual` or non-degenerate frame identity — AppKit returns
distinct AX wrappers for the same `NSTextView` across lookups, so metadata-identical frames are
accepted while a second field at a different frame is rejected. On finish, finalization
re-validates the target; if capture reports “no focused element” it retries every 80 ms for up to
1.2 s, while any other mismatch/secure/non-editable result rejects immediately. Rejected
transcripts are stored in memory-only Last dictation; rejected commands are skipped with a caption
notice.

**Lazy browser/Electron AX (M4 / v0.2.0):** `focusedElement()` tries system-wide `AXFocusedUIElement`;
if nil it falls back to the focused application element and then `NSWorkspace.frontmostApplication`
+ application-level `AXFocusedUIElement`. At dictation start `captureTargetAsync(retries: 3)` retries
no-focused-element results asynchronously every 120 ms (without blocking the main thread) and sets
`AXManualAccessibility` on the frontmost app.
`AppDelegate` observes `NSWorkspace.didActivateApplicationNotification` and, for apps whose bundle
contains `Electron Framework.framework` / `Chromium Embedded Framework.framework`, sets
`AXManualAccessibility` on activation with short delayed retries so the user's next click into an
editor publishes a focused AX element. This is local AX metadata only; no editor contents are
read.

**AX write + fallback:** auto mode first checks
`AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute)` and only then calls
`AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute, text)`. Requiring settability
avoids custom AX elements that claim a text role, silently ignore writes and still return
success. In addition, targets whose parent chain includes `AXWebArea` (Safari web content,
Electron/Chromium editors such as Obsidian) are flagged `isWebContent` and go straight to
clipboard paste, because those AX trees also report write success while ignoring the text (M4
matrix finding). Any other unavailable/not-settable/failed AX write on a verified editable target
falls back to `ClipboardInserter`: snapshot all pasteboard items/types, place text as a transient
pasteboard item, post ⌘V via `CGEvent`, then restore the original pasteboard asynchronously after
~180 ms only if `pasteboard.changeCount` still matches (never clobbering a concurrent user copy;
CLI `--probe` runs pass `restoreSynchronously: true`). Secure fields never reach either path;
rejections return an explicit reason and save real dictation text to Last dictation.

## Post-processing and commands (M3 implemented)

`Utterance.process(raw:commands:replacements:terminal:fillers:)` runs a pure, deterministic
pipeline (no LLM/cloud):
1. **Terminal cleanup:** when the target bundle ID is a known terminal emulator (Terminal, iTerm2,
   Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper) or `voice.terminal` is on, trim, drop trailing
   punctuation while preserving dot tokens (`.`, `..`, dotfiles), lowercase.
2. **Replacement rules:** one per line, `phrase => replacement` (case-insensitive whole-word
   literal, literal `$` escaped) or `re:pattern => replacement` (case-insensitive regex, `$1`
   groups); `\n`, `\t`, `\\` unescaped; invalid rules skipped; applied before commands/fillers.
3. **`literal …` prefix:** returns the remainder verbatim, bypassing commands/fillers.
4. **Filler removal:** conservative English/Arabic hesitation sounds (`um/uh/erm/hmm/ah/eh`,
   `أمم` variants) with surrounding commas/spaces removed; ambiguous Arabic discourse words
   (`يعني`, `طب`, `بص`, `آه`) untouched; other languages skip filler removal; capitalization
   fixes at sentence starts; if nothing matched, returns the transcript byte-for-byte.
5. **Commands** (when `voice.commands` on): new line / next line, new paragraph / next paragraph,
   delete that / scratch that / undo that / undo, delete word / delete last word, backspace
   (plus macOS ASR “back space” alias), clear all / delete everything, select all, copy / copy
   that, cut / cut that, paste / paste that, press enter / send that / submit, period / full
   stop, comma, question mark, exclamation mark / point; matching trims trailing punctuation,
   lowercases and collapses whitespace via `normalizeForCommand`.

`InsertedBuffer` tracks only text TinyFlow inserted: it supplies the leading space before
consecutive dictations into the same target (`spacingBefore`), resets when the target changes,
and guards `undoLast` (last inserted chunk), `deleteWord` (word + trailing whitespace) and
`backspace` so they never delete text TinyFlow did not insert (“nothing to delete” caption).
Clear-all, select-all, copy, cut, paste and enter act on the field as spoken through
`CommandExecutor` synthetic key events (`CGEvent` `.cgAnnotatedSessionEventTap`: backspaces for
own-text deletes, ⌘A/⌘C/⌘X/⌘V, Return; enter tracks `\n`). `clear all`/cut/paste update/clear the
tracker accordingly. All command execution still requires the validated single-use target.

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
  `FileAudioSource` feeds the same chunk handler in real time with 0.3 s leading silence and 7 s
  trailing silence (needed so short commands decode reliably) for deterministic
  bubble/auto-finish/LID/command tests. `TINYFLOW_AUDIO_SEQUENCE=<list>` supplies one WAV per line,
  one per dictation; `TINYFLOW_AUDIO_TAIL_SECONDS` overrides the tail.
  `TINYFLOW_IDLE_UNLOAD_SECONDS` and `TINYFLOW_MAX_RECORDING_SECONDS` override the idle unload
  delay and recording cap for QA. Normal app behaviour is unchanged unless these hooks are set.

## Dictation loop, bubble and hotkey (M2 implemented)

- **Controller (`DictationController`, MainActor):** state machine `idle → listening → processing →
  idle`. `start()` validates enabled/preferences/pack, microphone permission, increments a
  generation id, enters `.listening`, queues `engine.begin` and starts the audio source; capture
  failure invalidates the generation, cancels the engine, returns to idle and reports an error.
  `finish()` enters `.processing`, stops/flushed capture and queues `engine.finish`. `cancel()`
  invalidates the generation, stops capture, queues `engine.cancel` and returns to idle. Stale
  events from old generations are ignored, including after engine failures.
- **Inference worker (`StreamingEngine`):** owns the serial `.userInitiated` queue, an LRU cache
  of loaded `Decoder` packs (up to 2 packs in Auto-detect on ≥6 GB Macs, 1 otherwise; trimmed on
  `DispatchSourceMemoryPressure` and closed after 5-min idle), `LanguageDetector` (TinyLID) and
  the active `ActiveSession`; `EngineGuard.markLoading/clearLoading` wraps model loads and a
  blocked guard fails the session. Audio pushes count pending chunks under a lock and fail with
  “Speech recognition fell behind” if more than 250 chunks (10 s) queue up. In Auto-detect mode
  with ≥2 candidates, up to 60 s of the utterance's PCM stays in memory so `switchLanguage()` can
  cancel the active stream and re-decode the same audio on the next cached pack. The decoder emits
  streaming previews; partial UI updates are throttled to 80 ms, while committed-length changes
  flush immediately. Only `stream.finish()` final text is returned for insertion.
- **Language selection:** fixed mode loads the selected pack immediately. Auto mode builds ordered
  candidates from ready auto-detect languages (distinct `lidKey`s, selected language first) and
  buffers audio until TinyLID accepts a language: first check at 24,000 samples (1.5 s), poll every
  8,000 (0.5 s), rolling 80,000-sample (5 s) pre-speech window, RMS gate
  200/32768, accept p ≥ 0.5, wait up to 64,000 samples (4 s) after the first candidate, newest
  480,000 samples (30 s) tail for LID, replay cap 960,000 (60 s). On selection it creates a stream
  with `preferences.contextWords` as context and replays buffered audio. TinyLID failure or missing
  candidate falls back to the latest/fixed ready language; a missing pack surfaces a caption error.
- **Auto-finish / idle unload / recording cap:** when `voice.autoFinish` is on, the worker tracks
  transcript activity (preview/committed changes) and finishes after 6 s of inactivity once speech
  was seen (off by default). After finish/cancel/fail a main-actor timer unloads the decoder +
  TinyLID after 5 minutes (default; QA override above). No audio is captured while idle. A
  5-minute recording timer (QA override above) finishes the utterance with `lastFinishWasLimit`;
  the transcript is saved to Last dictation rather than inserted (commands are skipped with a
  caption notice).
- **Bubble & caption (`BubbleController`, `BubbleView`, `BubblePanel`/`CaptionPanel`):** two
  borderless `.nonactivatingPanel` `NSPanel`s (`canBecomeKey=false`, `.floating`, collection
  behavior `canJoinAllSpaces + fullScreenAuxiliary + ignoresCycle`, `hidesOnDeactivate=false`).
  Idle bubble is a 52×52 dark charcoal (`#1A1B19`) squircle with crisp 5-bar waveform matching
  TinyFlow mobile; hands-free recording expands to a 194×52 three-capsule dark charcoal bar
  (`×` · 9-bar Lime-reactive level meter · Lime `✓`); hold-to-talk uses a 154×52 single capsule
  with a Lime hold dot; processing shows `×` + spinner. Bubble anchor is an `anchorCenter` clamped
  to visible frames via pure `BubblePlacement` math (multi-display aware) so expanding near an edge
  does not drift the idle position; dragging updates anchor and saves the idle origin in
  `UserDefaults` (`bubble.x`, `bubble.y`). Caption is a dark charcoal pill (dynamic 36–56 pt height,
  up to 360 pt wide) placed above the bubble (flips below if no room, clamped on the bubble's
  screen), showing the newest 120 characters via `LiveCaption.tail` at a word boundary; committed
  text is bright warm white (`#F6F6F1`) and in-progress text muted white (58% alpha), aligned by
  UTF-16 `committedLength`. In Auto-detect hands-free mode, the caption shows a bold **`EN ⇄`** /
  **`AR ⇄`** prefix and accepts clicks to flip languages and re-decode the utterance; during
  hold-to-talk or processing it drops `⇄` and ignores mouse events.
- **Gestures:** idle mouse-down starts a 170 ms hold timer without opening the mic or querying AX.
  Dragging >6 pt before 170 ms cancels the timer and moves the bubble cleanly with zero side
  effects; releasing before 170 ms starts hands-free dictation; holding ≥170 ms enters hold-to-talk
  (finishes on release; protected from 6 s auto-finish). ✕ cancels (also while processing); ✓
  finishes. Disabling TinyFlow hides the bubble and cancels active dictation; screen sleep /
  session lock cancels active dictation and clears Last dictation.
- **Hotkey (`HotKeyManager`):** Carbon `RegisterEventHotKey` + `InstallEventHandler` on
  `GetApplicationEventTarget()`, default **⌃⌥Space** (`controlKey | optionKey`, Space), logging
  registration success/failure. `⌥⌘Space` was dropped because macOS Finder owns that shortcut
  (synthetic and real presses opened Finder search instead of toggling). The hotkey toggles
  hands-free; no Input Monitoring is requested.
- **Last dictation / errors:** on finish, empty text shows “No speech detected”; insertion
  rejection (secure field fail-closed, non-editable target, no AX trust, editor change,
  recording-limit timeout) stores the processed text via `AppModel.setLastDictation`
  (memory-only 2 min) and shows a caption notice. Starting a new dictation clears any previous
  Last dictation. Final insertion uses the M3 guarded `Inserter.insert(_:into:)` path; see the
  insertion section above.

## Shell, models UI and preferences (M1 implemented)

- **App bundle:** `LSUIElement=true`, `NSMicrophoneUsageDescription`, generated dark/Lime
  `TinyFlow.icns`, bundled verified runtime models and third-party notices,
  `CFBundleShortVersionString` `0.2.0` (`CFBundleVersion` `2`), `NSHumanReadableCopyright`; ad-hoc
  signed by default with `TINYFLOW_SIGN_IDENTITY` support. No network framework or URL literals in
  app targets.
- **Menu-bar status item:** custom 5-bar TinyFlow template waveform icon (slashed when disabled),
  menu with Open TinyFlow…, TinyFlow Enabled toggle, Toggle/Cancel Dictation, Copy/Dismiss Last
  Dictation, permissions summary + onboarding link, Insertion Test submenu, last action line and
  Quit.
- **Companion window (`MainWindowController`):** borderless-titlebar AppKit window (580×700,
  adaptive Light Paper `#F6F6F1` / Dark Night `#101110` via `Theme.swift`) with TinyFlow's 5-bar
  header, `Offline`/`Setup` pill badge, pill segmented tabs (`Main · Languages · Voice ·
  Permissions`), and scrollable rounded cards. Supports `--section <general|languages|voice|permissions>`,
  `--appearance <light|dark>`, and `--probe-auto`/`--probe-clipboard`.
- **Main (`GeneralViewController`):** dark `Ink` (`#1A1B19`) **Floating bubble** hero card with
  Lime `TFSwitch` and dual-peak `TFWaveArtView`, **Dictation language** card, conditional setup
  checklist with circular Lime `✓` badges, inline **Try dictation** scratchpad with Clear, and
  conditional **Last dictation** recovery card.
- **Languages & Packs:** searchable 94-language picker sheet (native names, codes, installed
  checkmark); `NSOpenPanel` import for the selected language's `.tzf.gz` with background
  verification/decompression, progress indicator, status text, wrong-pack filename guard and
  error alert; auto-detect checkbox + checklist of ready languages (requires ≥2 distinct
  `lidKey`s); installed pack table (pack, size, checksum state) with Verify (background SHA-256),
  Delete (confirmation, removes file+sidecar, reconciles selected/auto preferences, resets
  EngineGuard) and Reset Speech Engine.
- **Voice:** persisted toggles Spoken commands (default on), Remove fillers (default on),
  Finish after long pause 6 s (default off), Terminal mode everywhere (default off; known
  terminal bundles are auto-detected without it); Context words field; Replacement rules text
  view with examples; all edits save immediately to UserDefaults.
- **Permissions:** Microphone status (`AVCaptureDevice.authorizationStatus`), Request Access
  (`AVCaptureDevice.requestAccess`) or Open System Settings; Accessibility status
  (`AXIsProcessTrusted`), Request prompt (`AXIsProcessTrustedWithOptions` with prompt) or Open
  System Settings; refresh on window becoming key. Input Monitoring is explicitly not requested.
- **Preferences keys (UserDefaults):** `app.enabled` (true), `app.hasOpenedBefore`,
  `models.language` (en), `models.auto` (false), `models.auto_languages` (string array),
  `voice.commands` (true), `voice.autoFinish` (false), `voice.fillers` (true), `voice.terminal`
  (false), `voice.context` (""), `voice.replacements` (""). `select(language)` turns auto off and records ready languages as auto
  candidates; `setAuto` stays off unless `canAuto()` (≥2 distinct ready `lidKey`s);
  `reconcilePacks()` repairs selection/auto after pack deletion.
- **Last dictation:** `LastDictation` value type, 120 s lifetime, memory only; `AppModel` schedules
  a 1 s expiry timer only while populated; rejection of an insertion (including the menu test
  phrase) stores text; starting a new dictation clears it; Copy writes the general pasteboard;
  Dismiss clears. No persistence. It is intentionally not cleared on app switch so a transcript
  rejected by a secure field remains copyable from the menu after switching apps.
- **EngineGuard:** `engine_loading` / `engine_blocked` markers under
  `~/Library/Application Support/TinyFlow/`; pack deletion and Reset Speech Engine clear them.

## UX specs (M2–M4 implemented)

- **Floating bubble (M2 implemented):** non-activating `NSPanel` joining all Spaces/full-screen
  (`canJoinAllSpaces`, `fullScreenAuxiliary`), compact idle button and expanded pill with ✕ /
  level meter / ✓, separate non-touchable two-line live caption (committed ink + in-progress
  accent), hold/tap/drag gestures.
- **Dictation loop (M2 implemented):** capture and gesture behavior above; hold-to-talk finishes on
  release; hands-free finishes on ✓ by default; optional 6 s transcript inactivity auto-finish (off
  by default).
- **Global hotkey (M2 implemented):** Carbon `RegisterEventHotKey` default `⌃⌥Space` toggles
  hands-free; keyboard hold-to-talk via event tap is optional and would need Input Monitoring.
- **Session/target guards (M3 implemented):** one single-use target (app + field identity),
  fail closed on editor change/focus loss; during finalization retry target lookup briefly when
  no focused element is reported and keep rejected text in Last dictation.
- **Post-processing (`Utterance`, M3 implemented):** terminal-like fields (detected by frontmost
  app bundle ID or explicit setting on macOS, not Android `inputType`) get trim/lowercase/trailing
  punctuation cleanup preserving dot tokens (`.`, `..`, `.env`); replacement rules
  `phrase => replacement` and `re:pattern => replacement` run next; `literal …` bypasses
  commands/fillers; conservative EN/AR filler removal; whole-utterance commands (new
  line/paragraph, delete that/undo, delete word, backspace, clear all, select all, copy, cut,
  paste, press enter/send/submit, punctuation). Only text TinyFlow itself inserted informs
  spacing and delete-that/delete-word/backspace; clear-all/select-all/cut/paste act on the field
  as spoken. Swift unit tests mirror Android's behavior for these rules.
- **Lifecycle:** models unload after 5 minutes idle (M2); no audio polling at rest (M2); Last
  dictation expires after 2 minutes and clears on new dictation (M1/M3); 5-minute recording cap
  saves timed-out transcripts to Last dictation (M3); crash loading marker at launch becomes
  blocked until Reset Speech Engine (M1/M4). App-switch clearing is deliberately omitted so
  rejected text remains recoverable after focus moves.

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
  missing-resource checks, no-network source scan + `otool -L` framework check, sizes/digests,
  DMG packaging check via `package-release.sh --no-build`.
- `scripts/package-release.sh`: builds (or reuses) `TinyFlow.app`, creates compressed DMG with
  `TinyFlow.app` + `/Applications` symlink + `INSTALL.txt`, verifies DMG checksum, mounts read-only
  to verify codesign/version/symlink/models, optionally notarizes (when `TINYFLOW_NOTARY_PROFILE`
  and a real `TINYFLOW_SIGN_IDENTITY` are provided), writes and verifies `.dmg.sha256`. Release
  artifacts stay git-ignored in `build/dist/`.
- Tests (`Tests/TinyFlowCoreTests`, 63 tests): transcript event parsing/join/UTF-16/eou/replace,
  full catalog integrity + pinned hashes, pack sidecar/fallback verification, import rejection on
  bad size, runtime verification + installed pack listing/deletion, PCM16/WAV loading, insertion
  policy secure/editable/fallback rules, preferences defaults/selection/auto-detect/reconcile
  (including `voice.terminal` default false), Last dictation expiry/clear, EngineGuard
  markers/reset, LiveCaption tail/word-boundary/UTF-16 committed-length alignment,
  UtteranceTests (commands/aliases, replacements literal+regex+escapes+invalid, terminal cleanup,
  terminal bundle IDs, filler EN/AR ambiguity/dotfiles/literal/disabled), InsertedBufferTests
  (track/undo/delete-word/backspace/clear/spacing), BubblePlacementTests (screen selection,
  bubble clamp, caption flip/clamp across displays), HardeningTests (CRLF/malformed replacement
  rules, sequential rules, terminal dot tokens, filler-only/whitespace, very long transcript,
  Unicode insert buffer, Last dictation boundary, EngineGuard crash markers, degenerate/empty
  placement screens).
