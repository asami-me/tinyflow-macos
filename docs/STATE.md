# Project State, M0–M4 Results & Build Log

Last updated: **2026-12-31** — **v0.2.0** QA review, performance tuning, live language flip, and TinyFlow mobile UI unification complete & verified (ad-hoc signed, not notarized).

## Current snapshot

| Item | Value |
| :--- | :--- |
| Public repo | https://github.com/asami-me/tinyflow-macos |
| License | GPL-3.0-or-later (fresh Swift/AppKit code; Apache-2.0 TinyASR notices preserved) |
| Status | **v0.2.0 complete & verified (ad-hoc signed, not notarized)** |
| Milestone doc | [PLAN.md](PLAN.md) · [ARCHITECTURE.md](ARCHITECTURE.md) |
| Toolchain | macOS 27.3.1 (Apple M4, 16 GB), Xcode 26.3.0, Swift 6.2.4, Cargo 1.100.0, Rust target `aarch64-apple-darwin` |
| Pinned TinyASR | `c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0, C API version 10) |
| Pinned models | Hugging Face rev `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239` |
| Unit tests | 63 tests in `Tests/TinyFlowCoreTests`, all passing |
| Local CI | `./scripts/ci.sh` green (TinyASR build, 63 tests, release build, icon, app bundle/sign, `LSUIElement`, microphone usage string, resources, no-network scan + `otool -L`, DMG packaging check) |
| App signing | Ad-hoc (`codesign --sign -`); `TINYFLOW_SIGN_IDENTITY` supported for a real identity |
| Release | `v0.2.0` · `TinyFlow-0.2.0.dmg` 7,900,379 B · SHA-256 `268ae388cb4e52c2ce93f487ff1aa6d27d4833113282911f701f31fed9012011` · ad-hoc, **not notarized** (no Developer ID cert) |

## v0.2.0 deliverables (QA audit, engine optimization & mobile UI parity)

- **Shared GCD worker pool & `low_cpu` streaming (`TinyASREngine.swift`, `Decoder.swift`):**
  switched TinyASR models and TinyLID from per-model thread pools to Apple GCD
  `DispatchQueue.concurrentPerform` via `tinyasr_set_parallel_for` / `tinylid_set_parallel_for`
  (zero extra idle threads), defaulted streaming sessions to `lowCpu = true` (greedy live previews,
  full `beam = 4` on sentence-end and finish), and short-circuited empty `"[]"` JSON chunks.
  M4 CLI benchmarks (`chunk=640`, `beam=4`): English `en.wav` RTF `0.078 → 0.049` (**20.6×**
  realtime, 37% faster); Arabic `ar.wav` RTF `0.092 → 0.044` (**22.5×** realtime, 52% faster);
  21.6 s paragraph `en_para.wav` RTF `0.089 → 0.052` (**19.3×** realtime).
- **2-pack LRU cache & live language flip (`DictationController.swift`, `Language.swift`, `BubbleController.swift`):**
  caches up to 2 loaded `Decoder` packs in Auto-detect on ≥6 GB Macs (trimmed via
  `DispatchSourceMemoryPressure` and 5-min `.common`-mode idle unload), retains up to 60 s of
  in-memory utterance PCM, and renders a bold **`EN ⇄` / `AR ⇄`** clickable badge on the live
  caption so clicking flips languages mid-utterance and re-decodes instantly from cache. Also
  protects hold-to-talk presses from 6 s optional auto-finish.
- **Audio, gesture & main-thread fixes (`AudioCapture.swift`, `BubbleView.swift`, `AccessibilityInserter.swift`, `ClipboardInserter.swift`, `AppModel.swift`, `AppDelegate.swift`):**
  reused one `AVAudioPCMBuffer` and replaced `Array.removeFirst(640)` with an $O(1)$ head index
  (releasing `NSLock` before `onChunk`); deferred idle-press dictation until tap release or 170 ms
  hold timer so idle bubble drags never trigger mic/AX or false focus errors; replaced main-thread
  `usleep` retries with `captureTargetAsync(retries: 3)`; made live clipboard restore non-blocking
  and `changeCount`-guarded (`restoreSynchronously: true` kept for CLI probes); marked Last
  dictation copies `ConcealedType` and cleared active dictation / Last dictation on screen sleep
  or session lock.
- **TinyFlow mobile visual identity (`Theme.swift`, `UIBuilder.swift`, `MainWindowController.swift`,
  all tab view controllers, `BubbleView.swift`, `StatusBarController.swift`, `make-icon.swift`):**
  adaptive Light Paper (`#F6F6F1`) / Dark Night (`#101110`) theme with `Ink` (`#1A1B19`) and
  signature `Lime` (`#DAFA87`) accents, top brand header with `Offline`/`Setup` badge, pill
  segmented tabs (`Main · Languages · Voice · Permissions`), dark `Ink` hero card with dual-peak
  Lime `TFWaveArtView` and Lime `TFSwitch`, inline **Try dictation** scratchpad, 2-column Voice
  commands cheat sheet, circular Lime `✓` permission badges, scrollable cards on every tab, dark
  squircle floating bubble, three-capsule hands-free recording bar, dedicated hold-to-talk capsule,
  and matching dark/Lime app & menu-bar icons.
- **Verification:** `./scripts/ci.sh` green (63/63 tests, no-network scan + `otool -L`, codesign,
  `TinyFlow-0.2.0.dmg` checksum & read-only mount); Light Mode + Dark Mode screenshots verified
  across all 4 tabs; live `EN ⇄ → AR ⇄ → EN ⇄` caption flip + Accessibility insertion into inline
  **Try dictation** verified; idle bubble drag silence and `KEEP-ME-V020` clipboard restore verified.

## M4 deliverables

- **Web-content / Electron insertion (`AccessibilityInserter.swift`, `AppDelegate.swift`):**
  `CapturedTarget` adds `isWebContent` detected by walking parent roles to `AXWebArea` (metadata
  only, never contents); Safari web content and Electron/Chromium targets use clipboard + ⌘V with
  pasteboard snapshot/restore instead of AX writes (their AX trees report success while ignoring
  `kAXSelectedTextAttribute`). `focusedElement()` falls back from system-wide focus to the focused
  application element and `NSWorkspace.frontmostApplication` app-level `AXFocusedUIElement`.
  `captureTarget(retries: 3)` retries no-focused-element results (120 ms) and sets
  `AXManualAccessibility`; `AppDelegate` observes `NSWorkspace.didActivateApplicationNotification`
  (and launch frontmost app) to enable `AXManualAccessibility` for apps bundling Electron/CEF
  frameworks with delayed retries, so the user's next editor click publishes focused AX.
- **Crash/edge hardening:** type-checked AX element casts in `focusedElement`/parent walk instead
  of forced casts; CRLF replacement-rule parsing fixed (`split(whereSeparator: \.isNewline)`);
  crash loading marker recovery and Reset Speech Engine verified end-to-end; disable during
  listening cancel; multi-item/custom-type pasteboard restore verified; `NSHumanReadableCopyright`
  in Info.plist.
- **Release packaging (`scripts/package-release.sh`, `scripts/ci.sh`, `docs/RELEASE.md`):**
  compressed HFS+ DMG with `TinyFlow.app`, `/Applications` symlink and `INSTALL.txt`; verifies
  DMG checksum, mounts read-only and checks codesign/version/symlink/runtime models; writes and
  verifies `TinyFlow-<version>.dmg.sha256`; optional notarization path using
  `TINYFLOW_NOTARY_PROFILE` + real `TINYFLOW_SIGN_IDENTITY` (not exercised: no Developer ID here).
  CI now runs packaging verification. Release artifacts remain git-ignored in `build/dist/`.
- **Tests:** `HardeningTests` (9 edge tests: CRLF/malformed replacement rules, sequential rules,
  terminal dot tokens, filler-only/whitespace inputs, very long transcript, Unicode insert buffer,
  Last dictation expiry boundary, EngineGuard crash-recovery sequence, empty/degenerate placement
  screens); total **63/63 passing**.
- **Docs:** `docs/RELEASE.md` install/release guide; README, PLAN, ARCHITECTURE, STATE updated
  for M4 and v0.1.0; app matrix/profiling/edge evidence recorded below.

## M3 deliverables

- **Post-processing (`Sources/TinyFlowCore/Utterance.swift`):** `VoiceAction`, `ReplacementRule`
  (`phrase => replacement` case-insensitive whole-word literal with literal `$` escaping;
  `re:pattern => replacement` case-insensitive regex with `$1` templates; `\n`, `\t`, `\\`
  unescaping; invalid rules skipped), `Utterance.process` ordering (terminal cleanup → replacements
  → `literal …` bypass → conservative EN/AR filler removal → whole-utterance commands), terminal
  bundle detection (Terminal, iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper) plus
  explicit setting, `terminalText` preserving dot tokens (`.`, `..`, dotfiles), conservative
  filler regexes leaving ambiguous Arabic discourse words (`يعني`, `طب`, `بص`, `آه`) untouched,
  commands (new line/paragraph, delete that/scratch that/undo that/undo, delete word/delete last
  word, backspace + `back space` macOS ASR alias, clear all/delete everything, select all,
  copy/copy that, cut/cut that, paste/paste that, press enter/send that/submit, period/full stop,
  comma, question mark, exclamation mark/point), `normalizeForCommand`, `spacingBefore`.
- **Own-text tracking (`Sources/TinyFlowCore/InsertedBuffer.swift`):** tracks only TinyFlow-inserted
  text; `spacingBefore`, `track`, `consumeUndoLast`, `consumeDeleteWord`, `consumeBackspace`,
  `clear`; resets on target change.
- **Placement math (`Sources/TinyFlowCore/BubblePlacement.swift`):** pure screen-selection,
  bubble clamping per visible frame, caption placement above/flipped below and clamped on the
  bubble's screen across multiple displays.
- **Preferences:** `voice.terminal` (default false), plus the existing `voice.commands`,
  `voice.fillers`, `voice.autoFinish`, `voice.context`, `voice.replacements`.
- **Target guard (`Sources/TinyFlowMac/AccessibilityInserter.swift`, `DictationTarget.swift`):**
  `CapturedTarget` snapshot (element, pid, bundle ID, role/subrole/editability, `AXIdentifier`,
  on-screen frame), `matches` with `CFEqual` + metadata-identical frame fallback for NSTextView
  wrapper differences, fail-closed `captureTarget()` (no trust / no focus / secure / non-editable),
  `TargetSession` single-use guard; 0.12 s listening monitor aborts on editor/focus change;
  finalization validates the target and retries only `.noFocusedElement` for up to 1.2 s at 80 ms
  steps; rejected text → Last dictation, rejected commands → caption notice.
- **Safer AX insertion:** `AccessibilityBridge.setSelectedText` requires
  `AXUIElementIsAttributeSettable(kAXSelectedTextAttribute)` before writing; otherwise falls back
  to clipboard + ⌘V with pasteboard snapshot/restore only for a verified editable target; secure
  fields rejected before any write/paste.
- **Command execution (`CommandExecutor.swift`):** synthetic `CGEvent` key events via
  `.cgAnnotatedSessionEventTap` (backspaces for own-text delete-that/delete-word/backspace, ⌘A/⌘C/
  ⌘X/⌘V, Return; enter tracks `\n`); `clearField`/`selectAll`/`cut`/`paste` update tracker.
- **Bubble/dictation integration (`BubbleController.swift`):** single-use target guard monitor,
  finalization retry/rejection, spacing via `InsertedBuffer`, terminal/filler/replacement/command
  pipeline, own-text command guards, 5-minute limit handling (save transcript to Last dictation,
  skip commands), multi-display placement/clamping and screen-change handling, target-change
  buffer reset, Last dictation clear on new dictation.
- **Dictation lifecycle (`DictationController.swift`):** `preflight()` / precondition errors,
  `lastFinishWasLimit`, 5-minute recording timer (QA `TINYFLOW_MAX_RECORDING_SECONDS` override)
  cancelled on every path, QA `TINYFLOW_AUDIO_SEQUENCE` multi-WAV support.
- **Audio QA source (`AudioCapture.swift`):** `FileAudioSource(paths:)` queue with 0.3 s leading
  silence and configurable trailing silence (`TINYFLOW_AUDIO_TAIL_SECONDS`, default 7 s) so short
  spoken commands decode reliably.
- **Voice settings UI (`VoiceViewController.swift`):** **Terminal mode everywhere** checkbox and
  note; existing context/replacement fields wired; accurate own-text note.
- **Tests:** 54 total (26 new: `UtteranceTests` 18, `InsertedBufferTests` 5,
  `BubblePlacementTests` 3); `PreferencesTests` extended with terminal default assertion.
- **Docs:** README, PLAN, ARCHITECTURE updated for M3.

## M2 deliverables

- **Audio capture (`AudioCapture.swift`):** `AVAudioEngine` input tap → `AVAudioConverter` → 16 kHz
  mono float32, 640-sample (40 ms) chunks with RMS level; nonisolated realtime tap callback;
  microphone opened only while dictating; config-change interruption surfaces an error; stop/cancel
  discards audio. QA-only `FileAudioSource` via `TINYFLOW_AUDIO_FILE` / `--audio-file` feeds a
  16 kHz WAV in real time + 7 s silence through the same loop (M3 added sequence + 0.3 s lead).
- **Streaming decode (`Decoder.swift`):** `StreamUpdate` + `DecoderStream` (`push`, `finish`,
  context) built on `TinyASRSession` + `Transcript`; M0 CLI unchanged.
- **Dictation loop (`DictationController.swift`):** main-actor state machine
  (`idle/listening/processing`), generation invalidation on cancel/finish/fail, capture error
  handling, 80 ms partial throttle with immediate commit flush, 250-chunk (10 s) backpressure,
  per-pack decoder cache, EngineGuard loading/blocked handling, Last dictation storage on rejected
  insertion, transient caption messages, optional 6 s transcript-inactivity auto-finish, 5-minute
  idle model unload, QA `TINYFLOW_IDLE_UNLOAD_SECONDS` override.
- **TinyLID auto language:** first check at 1.5 s, 0.5 s polling, 5 s pre-speech rolling window,
  RMS gate, accept p ≥ 0.5 or 4 s wait after first candidate, newest 30 s tail for detection, 60 s
  replay cap into the chosen decoder; safe fallback if TinyLID is unavailable.
- **Context biasing:** `voice.context` passed through `tinyasr_session_set_context`; char count
  logged (content never logged).
- **Bubble & caption (`BubbleView.swift`, `BubbleController.swift`):** non-activating borderless
  `NSPanel`s joining all Spaces/full-screen; idle 54×54 circle with waveform; 168×54 pill with ✕ /
  level-reactive waveform / ✓ (spinner while processing); draggable with saved position and
  stable anchor across expansion; hides/cancels when TinyFlow disabled. Non-interactive 360×54
  caption shows newest ~120 chars via `LiveCaption.tail` at word boundary; committed ink white,
  in-progress guess cyan aligned by UTF-16 length; two lines; Arabic RTL; transient messages.
- **Gestures:** hold-to-talk (≥170 ms via event timestamps, finish on release); tap (<170 ms)
  starts hands-free; ✕ cancels; ✓ finishes; drag moves bubble; capture primed on idle press and
  discarded on drag cancel.
- **Global hotkey (`HotKeyManager.swift`):** Carbon `RegisterEventHotKey` default **⌃⌥Space**
  toggles hands-free without Input Monitoring or stealing focus; registration logged. Default
  changed from `⌥⌘Space` because Finder reserves that shortcut for search.
- **Core addition:** `LiveCaption` tail/two-tone alignment math with 4 unit tests; menu-bar menu
  now has Toggle Dictation (⌃⌥Space) and Cancel Dictation items.
- **Docs:** README, PLAN, ARCHITECTURE updated for M2.

## Measurements (Apple M4, arm64, release)

### M4 app/build/release measurements

| Metric | Result |
| :--- | :--- |
| App bundle size (`build/TinyFlow.app`, M4) | 10,042,399 B (~9.58 MiB; M3 was 10,034,945 B) |
| App executable (`TinyFlowMac`, M4) | 2,250,800 B (~2.15 MiB; M3 was 2,243,456 B) |
| DMG (`build/dist/TinyFlow-0.1.0.dmg`) | 7,833,799 B (~7.47 MiB), compressed HFS+, verified mount/codesign |
| DMG SHA-256 | `34ba2af463b4771245e3dae281da760ef21ea6caf7ec8ab9412adbc545678ac0` |
| Idle app with bubble visible, no window, no model loaded | 44,288 KiB RSS, 0.0% CPU sample |
| 8 consecutive file-feed dictations (same session) | 8/8 inserted; peak RSS 181,280 KiB; end RSS 170,416 KiB (no growth trend); after 3 s idle unload override 165,088 KiB |
| CPU time over 8 dictations (4.3 s audio + 7 s tail each) | 21.40 s cumulative process CPU (~2.66 s CPU per dictation, including multi-thread TinyASR inference) |
| Unit tests | 63/63 passing (`swift test`) |

### M3 app measurements

| Metric | Result |
| :--- | :--- |
| App bundle size (`build/TinyFlow.app`, M3) | 10,034,945 B (~9.57 MiB; M2 was 9,890,769 B; includes runtime models 7,456,237 B, icon 281,656 B, executable) |
| App executable (`TinyFlowMac`, M3) | 2,243,456 B (~2.14 MiB; M2 was 2,099,280 B) |
| Idle app with bubble visible, no window, no model loaded | 44,432 KiB RSS, 0.0% CPU sample (M2: 44,528 KiB / 0.0%) |
| Unit tests | 54/54 passing (`swift test`) |

### M2 app measurements

| Metric | Result |
| :--- | :--- |
| App bundle size (`build/TinyFlow.app`) | 9,890,769 B (~9.43 MiB; includes runtime models 7,456,237 B, icon 281,656 B, executable) |
| App executable (`TinyFlowMac`, M2) | 2,099,280 B (~2.00 MiB; M1 was 1,855,216 B) |
| Idle app with bubble visible, no window, no model loaded | 44,528 KiB RSS, 0.0% CPU sample |
| App RSS after dictation with model loaded | ~172–181 MiB (172,320 KiB after file-feed finish; 180,656 KiB in real-mic run) |
| App RSS after QA idle-unload override (3 s) | 170,080 KiB (log confirmed model unload; Rust/native allocator retained most pages) |
| App CPU during/just after real-mic dictation | ~2.2% (`ps` sample) |
| Real-mic input format | Razer Seiren V3 Mini, 48,000 Hz mono → converted to 16,000 Hz mono float |
| TinyLID live choice | Arabic auto-selected within 2.4 s of start on 7.7 s clip (`language=ar auto=true`) |
| Auto-finish timing | 6.0 s transcript inactivity after last preview/commit change; EN 73 chars, EN paragraph 348 chars |
| Unit tests | 28/28 passing (`swift test`) |

### M1 app/build sizes (for reference)

| Metric | Result |
| :--- | :--- |
| App bundle size (M1) | 9,646,705 B (~9.2 MiB) |
| CLI executable (`tinyflow-cli`) | 1,540,944 B (~1.47 MiB) |
| App icon (`TinyFlow.icns`) | 281,656 B |
| TinyASR static lib (build-only) | 22 MB `libtinyasr.a` (linked statically, not shipped separately) |
| Runtime models | `silero_vad.onnx` 2,204,103 B · `tinypar.tpar` 809,036 B · `tinylid.bin` 4,443,098 B |

### M0 engine/spike measurements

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

Measurement notes: RTF = decode wall seconds ÷ audio seconds from `tinyflow-cli decode` after
model load (chunk=800, beam=4, 4 performance-core threads). RSS is `/usr/bin/time -l` for CLI and
`ps`/`top` for the app. Packs and test audio are local cache/build only and never committed.

## M4 verification evidence

Automated: **63/63 unit tests** (`swift test`): M0–M3 suites plus `HardeningTests` (9).
`scripts/ci.sh` green: TinyASR build, tests, release build, bundle/sign/`LSUIElement`/microphone
checks, resources, no-network source scan + `otool -L`, release packaging check (DMG create,
verify, read-only mount, codesign, version, models, checksum).

Edge/hardening checks on the built app:

| Scenario | Verified behaviour |
| :--- | :--- |
| Crash marker recovery | Created `engine_loading` before launch → launch logs `engine_blocked`; dictation fails with “Speech engine is paused after a crash. Open TinyFlow → Languages & Packs → Reset Speech Engine.”, host untouched; pressing **Reset Speech Engine** cleared both markers, logged `dictation models unloaded` and caption “Speech engine reset: load markers cleared.” |
| Disable during listening | Tap start with `en.wav`, press status-menu “TinyFlow Enabled” at 1 s → `dictation cancelled`, bubble hidden, `app.enabled=0`; enabling again restored bubble 54×54; host untouched |
| Multi-item clipboard restore | Pasteboard seeded with 2 items incl. custom types (`org.tinyflow.test` = A1, `org.tinyflow.bin` = 00 01 02 FF); automatic insertion into custom AX fallback host logged `clipboard OK (AX insertion failed; pasted clipboard fallback)`, host received proof phrase; pasteboard dump after showed both items/types/bytes exactly restored |
| Replacement-rule CRLF parsing | HardeningTests caught that `split(separator: "\n")` did not split Swift CRLF graphemes; fixed with `split(whereSeparator: \.isNewline)`; CRLF/malformed rule tests pass |
| Release package | `scripts/package-release.sh` produced/verified `TinyFlow-0.1.0.dmg`, mounted read-only and verified codesign/version/symlink/models; `shasum -a 256 -c` OK |

Real-app insertion matrix (built `TinyFlow.app` launched directly, QA `en.wav`, synthetic bubble clicks; clipboard seeded with `KEEP-ME` where noted):

| App / target | Result |
| :--- | :--- |
| TextEdit (native AppKit `NSTextView`) | `target captured role=AXTextArea frame=309,135,656x384`; `inserted via accessibility text(chars=70)`; AX value read back full 70-char English transcript |
| Safari (local HTML textarea, new instance) | First click after retry: `captured ... web=true`; `inserted via clipboard text(chars=70)`; page title updated to `VAL:[The quick brown fox … beautiful day.]`; clipboard restored `KEEP-ME` |
| Obsidian 1.16.2 (Electron; temp vault/profile) | Activation observer enabled Electron AX before field click; first click captured `role=AXTextArea frame=1144,410,616x614 web=true`; `inserted via clipboard text(chars=70)`; note editor showed 14 words/70 chars and `note.md` saved the full sentence; clipboard restored `KEEP-ME` |
| Terminal.app (new instance running `cat > /tmp/tf_terminal_out.txt`) | Auto-detected `terminal=true`; processed 69 chars (lowercase, trailing period dropped); `inserted via clipboard`; terminal showed text and file confirmed `the quick brown fox jumps over the lazy dog, today is a beautiful day` (69 chars) |
| VS Code / Termius | Not installed on this machine — not tested; documented as open matrix items |
| Custom AX fallback host (previous M0–M3 proof) | Still uses clipboard fallback with pasteboard restore; secure/non-editable targets still fail closed |

## M3 verification evidence

Automated: **54/54 unit tests** (`swift test`): existing M0–M2 suites plus `UtteranceTests` (18:
commands/aliases, replacement literal/regex/escapes/`$`/invalid rules, terminal cleanup/dotfiles,
terminal bundle IDs, filler EN/AR ambiguity/real words/dotfiles/disabled/literal, terminal filler
stripping, `back space` alias), `InsertedBufferTests` (5: spacing/undo/delete-word/backspace/
clear), `BubblePlacementTests` (3: screen selection, bubble clamp, caption flip/clamp across
displays), and `PreferencesTests` terminal-mode default false. `scripts/ci.sh` green (tests,
release build, bundle/sign, LSUIElement, microphone usage description, resources, no-network
source scan + `otool -L` check).

Behaviour verified on the built `TinyFlow.app` using the proof hosts (`/tmp/tfproof/host` and
`/tmp/tfproof/host3`, with NSTextField/NSTextView/NSSecureTextField/custom AX view), driven by
synthetic mouse/keyboard events and checked through host JSON/AX/pasteboard/logs/screenshots:

| Scenario | Verified behaviour |
| :--- | :--- |
| Target guard — editor change while listening | host3 text view focused, `en.wav` started; control switched focus to second text view at 1.0 s → log `target guard: editor changed (frame=301,761,578x188 -> frame=301,1011,578x128)`, `dictation cancelled`, host untouched, caption “Editor changed. Nothing inserted.” |
| Target guard — secure field at start | Secure host field focused, tap bubble → `dictation blocked: secure text field rejected (fail closed)`, no dictation started, secure field empty |
| Target guard — secure switch during finalization | host3 text focused; ✓ clicked then focus switched to secure field before decode finished → `processed text(chars=70)`, `insert rejected: secure text field rejected (fail closed); saved 70 chars to Last dictation`; host unchanged; status-menu Copy Last Dictation copied the 70-char transcript |
| AX settable precheck + clipboard fallback/restore | Custom AX element claims `AXTextField` role but ignores `AXSelectedText` writes; menu automatic insert logged `clipboard OK (AX insertion failed; pasted clipboard fallback)`, fallback host received the proof phrase, clipboard restored to `KEEP-ME`; clipboard-only on NSTextView inserted phrase and restored clipboard |
| NSTextView target stability | Target guard no longer false-cancels on NSTextView after metadata/frame matching fix; dictation inserted into host3 text view |
| Terminal mode + replacements | `voice.terminal=true`, `voice.replacements="quick brown => fast red"`, `en.wav` → `processed text(chars=66) terminal=true fillers=true`; host received `the fast red fox jumps over the lazy dog, today is a beautiful day` (lowercase, trailing period dropped, replacement applied) |
| Filler removal | `um.wav` ASR raw `I think, ah, we should go...`; fillers on → `I think, we should go...` (24 chars); fillers off → raw 28-char text |
| Commands disabled | `voice.commands=false`, `new_line.wav` → `processed text(chars=9)`, host received literal `New line.` (not a newline) |
| Delete word / own-text safety | After TinyFlow insertion, `delete_word.wav` → `processed deleteWord` → `command deleteWord executed`, word removed; with host initial `PREEXISTING` and no TinyFlow insertion → `command deleteWord: nothing to delete`, `PREEXISTING` unchanged |
| Backspace alias | `en.wav` inserted 70 chars; `backspace.wav` ASR “Back space.” → `processed backspace` → `command backspace executed`; host trailing `.` removed |
| Undo / delete that | `en.wav` then `delete_that.wav` → `processed undoLast` → `command undoLast executed`; host text cleared |
| Select all / copy / cut / paste | `en.wav`, `select_all.wav`, `cut_that.wav`, `paste_that.wav` → `command selectAll`, `command cut`, `command paste` executed; host cleared by cut then restored 70-char text by paste; clipboard held document text |
| Press enter / punctuation | Earlier M3 sequence verified comma, period, enter/newline commands; `enter` tracks newline in buffer |
| Consecutive spacing | Two dictations into same field → second insert log `prefix=1`, host `day. The ...` with automatic space; buffer resets on target change |
| Recording cap | `TINYFLOW_MAX_RECORDING_SECONDS=2` with `en.wav` → `recording limit reached`, `processed text(chars=37)`, `recording limit: saved 37 chars to Last dictation`; host untouched; Copy Last Dictation clipboard `[The quick brown fox jumps over the...]` |
| Bubble drag & persistence | Dragged idle bubble (2482,1295) → (2281,1196); saved `bubble.x=2281 bubble.y=190`; relaunch restored exact bounds (2281,1196) |
| Offline / CI | `scripts/ci.sh` green: 54 tests, no-network source scan + `otool -L` framework check, bundle/sign checks |

## Bugs found and fixed during M4

- **Silent AX write success in Safari/Electron:** `AXUIElementSetAttributeValue(kAXSelectedTextAttribute)`
  returned `.success` in Safari and Obsidian while no text appeared (textarea/title/note unchanged).
  Fixed by detecting web content via `AXWebArea` parent role chain (`isWebContent`) and preferring
  clipboard + ⌘V paste (pasteboard snapshot/restore) for those targets; verified Safari page title
  and Obsidian note content/save.
- **Lazy browser AX focus:** first dictation click after focusing Safari returned `no focused
  accessibility element`; next click succeeded after the first AX query warmed the browser.
  Added `focusedElement()` app-level/`NSWorkspace` fallback and `captureTarget(retries: 3)` with
  120 ms delay + `AXManualAccessibility`; Safari now starts on the first bubble click.
- **Electron accessibility not exposed on first focus:** fresh Obsidian returned no focused AX
  element even after retries until `AXManualAccessibility` was set before a field click; setting it
  at activation initially failed `-25204` while the app was still starting. Fixed with `NSWorkspace`
  `didActivateApplicationNotification` observer + launch preparation for Electron/CEF bundles and
  delayed retries (350/800/1600 ms); fresh Obsidian captured on first field click.
- **CRLF replacement rules:** Swift treats `\r\n` as one grapheme, so `split(separator: "\n")`
  left CRLF lines joined and parsed fewer rules; fixed with `split(whereSeparator: \.isNewline)`.
- **Forced AX cast:** `value as! AXUIElement` in `focusedElement()` replaced with CF type-ID check
  + `unsafeDowncast`; parent/application lookups also type-checked.
- **No-network CI guard caught source comment:** `WebKit` in comments triggered the source scan;
  comments reworded (no code/API change), scan clean.

## Bugs found and fixed during M3

- **NSTextView AX wrapper mismatch:** `CFEqual` on the system-wide focused element returned false
  for the same `NSTextView` across lookups, causing false `target guard: editor changed` aborts.
  Fixed by capturing `AXIdentifier` + on-screen frame metadata and accepting metadata-identical
  targets when `CFEqual` differs; frames still distinguish two text areas in the same window.
- **False AX success on custom AX elements:** a custom view exposing `AXTextField` role but no
  setter ignored `kAXSelectedTextAttribute` while `AXUIElementSetAttributeValue` returned
  `.success`, so automatic insertion silently did nothing. Fixed by requiring
  `AXUIElementIsAttributeSettable(kAXSelectedTextAttribute)` first; non-settable targets now use
  clipboard + ⌘V fallback (verified custom view received proof text and clipboard restored).
- **Short command ASR truncation:** TinyASR decoded short `say` command clips as empty without
  silence padding; CLI sweep showed 0.3 s leading silence works across 0.3–7 s tails. Fixed
  `FileAudioSource` to prepend 0.3 s silence and allow tail override (default 7 s stays).
- **“Back space” ASR spacing:** `say` fixture for “backspace” decoded as “Back space.”; added a
  `back space` alias for the backspace command (verified end-to-end) and normalized punctuation.
- **Own-text note accuracy:** Voice settings text clarified that delete-that/delete-word/backspace
  only touch TinyFlow-inserted text while clear-all/select-all/cut/paste act on the field as
  spoken.

## M2 verification evidence

Automated: **28/28 unit tests** (`swift test`): existing M0/M1 suites plus `LiveCaptionTests`
(short preview unchanged, long preview keeps newest words/adjusts committed length, clamping,
Unicode/UTF-16 committed length). `scripts/ci.sh` green (tests, release build, bundle/sign,
LSUIElement, microphone usage description, resources, no-network source scan + `otool -L` check).

Behaviour verified on the built `TinyFlow.app` using the proof host field (`/tmp/tfproof/host`),
driven by synthetic mouse/keyboard events and checked through host JSON/AX/pasteboard/logs:

| Scenario | Verified behaviour |
| :--- | :--- |
| Real microphone + resampling | Launched app directly (inherited Terminal mic/AX permissions); tapped bubble, played `say` through speakers; 48 kHz mono mic → 16 kHz converter captured speech; partial caption appeared; ✓ inserted full 72-char English text into focused host field (`inserted via accessibility chars=72`) |
| Tap hands-free + ✓ | File-source `en.wav`; tap stayed recording hands-free; ✓ finished → `chars=73`, host received “As The quick brown fox jumps over the lazy dog, today is a beautiful day.” (`say` renders leading “The” as “As”, expected) |
| Hold-to-talk | Idle mouse-down held 4.9 s then released → `dictation finishing` → finished 73 chars and inserted into host; bubble returned to saved origin |
| Cancel ✕ | Tap start, tap ✕ at 1.2 s → `dictation cancelled`, bubble collapsed, host field unchanged |
| Drag & position | Dragged idle bubble from (2509,1322) to (2200,1000) top-left coords → panel moved to X=2157/Y=970, saved `bubble.x=2157 bubble.y=416`; tapping new center expanded to X=2100/Y=970 and caption positioned above at X=2004/Y=906 |
| Two-line / two-tone caption | `en_para.wav` (21.6 s, 348 chars): screenshot at 9 s shows two-line tail caption with committed words white and in-progress words cyan; Arabic RTL caption rendered during auto-LID run; caption panel stayed fixed 360×54 |
| Auto language TinyLID | Auto enabled with ready `en` + `ar`; `ar.wav` (7.7 s) → `language=ar auto=true` logged by 2.4 s; Arabic partial rendered; ✓ inserted 67-char Arabic transcript into host. With `tinylid.bin` temporarily removed, auto config fell back to fixed `en` (`language=en auto=false`) and still inserted 73 chars |
| Auto-finish 6 s | `voice.autoFinish=true`; `en.wav` tap → auto-finished and inserted 73 chars with no manual ✓; `en_para.wav` → auto-finished and inserted 348 chars at ~28.5 s; bubble collapsed |
| Global hotkey | Synthetic HID `⌃⌥Space`: started dictation with host remaining frontmost, second press finished and inserted 73 chars into host (`inserted via accessibility`). `⌥⌘Space` test opened Finder search (frontmost became Finder, host missed text) → default changed to `⌃⌥Space` |
| Context biasing | `voice.context = "TinyFlow PragmaTech PragmaDoc"` → start log `contextChars=29` (content not logged); dictation completed and inserted correctly |
| Idle unload | `TINYFLOW_IDLE_UNLOAD_SECONDS=3`: after finish waited 3.5 s → log `dictation models unloaded`; default interval is 300 s |
| Error handling | Mic denied (open app bundle) → caption “Microphone permission required. Open TinyFlow → Permissions.”; missing input device → “No microphone input device available.”; missing pack (`fr`) → caption “Import a language pack in TinyFlow → Languages & Packs first.”; silence WAV → `finished chars=0`, caption “No speech detected”, host unchanged |
| Secure-field fail-closed + Last dictation | Focused secure host field; `en.wav` ✓ → log `insert rejected: secure text field rejected (fail closed); saved to Last dictation`; host secure field empty; status-menu “Copy Last Dictation” copied the 73-char text to pasteboard |
| Bubble visibility | Status-menu “TinyFlow Enabled” off hides bubble (and cancels active dictation); on shows bubble again; `app.enabled` persisted 1 |
| Offline/no-network | `scripts/ci.sh` source scan + `otool -L` check pass; no network framework or URL literals in app targets |

## Bugs found and fixed during M2

- **Realtime tap crash (critical):** the `AVAudioEngine` tap closure was inferred MainActor-isolated
  from `AudioCapture.start`, so the first real microphone buffer hit
  `_swift_task_checkIsolatedSwift`/`dispatch_assert_queue` and crashed with `SIGTRAP`
  (`TinyFlowMac-2026-12-31-115935.ips`). Fixed by building the tap block in a `nonisolated static
  func`; only appeared once real audio hardware was tested (the file QA source bypassed the tap).
- **Hold/tap misclassification:** synchronous `AVAudioEngine` startup on mouse-down delayed mouse-up
  beyond 170 ms, turning a quick tap into a hold-to-talk finish. Fixed by measuring hold duration
  with `NSEvent.timestamp` instead of wall-clock uptime.
- **Bubble drift:** clamping an expanded pill near the screen edge then collapsing recentered from
  the clamped frame. Fixed with a persistent `anchorCenter`; clamp only the displayed frame and save
  the idle origin on drag end.
- **Caption height collapse:** the caption panel shrank to 32 px when empty due to Auto Layout
  intrinsic height; added a minimum inner height so the two-line pill stays 360×54.
- **Hotkey conflict:** Carbon registered `⌥⌘Space` successfully but macOS Finder still opened
  search and stole focus. Changed default to `⌃⌥Space`, added registration logging.
- **Stale events after engine failure:** `.failed` handling now increments the generation and
  cancels the streaming engine so queued chunks cannot emit partials or a late finished event.
- **LID failure fallback:** falls back to latest/fixed ready language consistently with the Android
  spec; caption transient timer added to common run loop mode.

## Known limitations / notes (as of M4 / v0.1.0)

- **Distribution:** `v0.1.0` is ad-hoc signed and **not notarized** (machine has only Apple
  Development and self-sign identities). Gatekeeper requires one-time right-click Open. The
  Developer ID/notarization path in `scripts/package-release.sh` is implemented but unexercised.
- **App matrix:** TextEdit, Safari, Obsidian (Electron) and Terminal.app verified in M4; VS Code,
  Termius and other Electron/terminal forks were not installed and remain untested. Web content
  (Safari/Electron) uses clipboard paste, not AX writes. Electron apps already focused before
  TinyFlow started may need one field click before their first dictation so AX focus is published.
- **Target guard trade-offs:** identity uses pid, role/subrole, editability, `AXIdentifier`,
  on-screen frame and web flag; moving/resizing the window or losing focus while listening cancels
  fail-closed. Finalization retry for transient “no focused element” (1.2 s / 80 ms) is implemented
  and the rejection path is verified; the transient-recovery branch was not separately exercised.
- **Command scope/ASR jitter:** delete-that/delete-word/backspace only touch TinyFlow-inserted text;
  clear-all/select-all/copy/cut/paste act on the field as spoken. Short `say` command fixtures can
  decode empty depending on padding/rate; 0.3 s leading silence + tail and `back space` alias cover
  observed cases; no fuzzy command matching.
- **Recording cap/terminal detection:** cap fixed at 5 minutes (QA override only); terminal
  detection covers known bundle IDs (unknown forks need **Terminal mode everywhere**).
- **Last dictation:** memory-only 2 minutes, cleared on new dictation; intentionally not cleared on
  app switch so secure-rejected text remains copyable after focus moves.
- **Placement:** multi-display/full-screen clamping math covered by unit tests; physical
  verification only on the single-display test Mac.
- **M2 residuals:** realtime audio converter small allocations / `Array.removeFirst` residual
  (~2.2% CPU sample in M2); idle unload frees TinyASR/TinyLID but native allocator retains RSS
  (165–170 MiB observed); context biasing wired/logged but no custom-vocabulary accuracy eval;
  hotkey fixed at `⌃⌥Space` (no rebinding UI; keyboard hold-to-talk event tap deferred);
  auto language chosen once at utterance start; ad-hoc bundle lacks TCC grants in automated
  `open`-launched runs (direct-launched QA inherited Terminal's permissions).

## Release status & next steps

- `v0.1.0` tagged and released with `TinyFlow-0.1.0.dmg` + `TinyFlow-0.1.0.dmg.sha256`; install
  and verification instructions are in [RELEASE.md](RELEASE.md). Build artifacts stay git-ignored
  under `build/dist/` and are never committed.
- When an Apple Developer ID Application certificate/keychain profile is available, run the
  documented `TINYFLOW_SIGN_IDENTITY` + `TINYFLOW_NOTARY_PROFILE` packaging path to produce a
  notarized DMG.
- Post-release: collect feedback on untested editors (VS Code, Termius, other terminals), consider
  hotkey rebinding / event-tap hold-to-talk, optional multi-display verification on a multi-monitor
  host, and a lock-free realtime converter if profiling shows need.
