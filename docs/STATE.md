# Project State, M0–M2 Results & Build Log

Last updated: **2026-12-31** — M2 dictation loop & bubble complete; M3 next.

## Current snapshot

| Item | Value |
| :--- | :--- |
| Public repo | https://github.com/asami-me/tinyflow-macos |
| License | GPL-3.0-or-later (fresh Swift/AppKit code; Apache-2.0 TinyASR notices preserved) |
| Status | **M0 complete · M1 complete · M2 complete · M3 (insertion guards & post-processing) next** |
| Milestone doc | [PLAN.md](PLAN.md) · [ARCHITECTURE.md](ARCHITECTURE.md) |
| Toolchain | macOS 27.3.1 (Apple M4, 16 GB), Xcode 26.3.0, Swift 6.2.4, Cargo 1.100.0, Rust target `aarch64-apple-darwin` |
| Pinned TinyASR | `c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0, C API version 10) |
| Pinned models | Hugging Face rev `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239` |
| Unit tests | 28 tests in `Tests/TinyFlowCoreTests`, all passing |
| Local CI | `./scripts/ci.sh` green (TinyASR build, tests, release build, icon, app bundle/sign, `LSUIElement`, microphone usage string, resources, no-network scan) |
| App signing | Ad-hoc (`codesign --sign -`); `TINYFLOW_SIGN_IDENTITY` supported for a real identity |

## M2 deliverables

- **Audio capture (`AudioCapture.swift`):** `AVAudioEngine` input tap → `AVAudioConverter` → 16 kHz
  mono float32, 640-sample (40 ms) chunks with RMS level; nonisolated realtime tap callback;
  microphone opened only while dictating; config-change interruption surfaces an error; stop/cancel
  discards audio. QA-only `FileAudioSource` via `TINYFLOW_AUDIO_FILE` / `--audio-file` feeds a
  16 kHz WAV in real time + 7 s silence through the same loop.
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

## Known limitations / notes (M2)

- M2 ends at insertion via the existing M0/M1 `Inserter`; M3 adds single-use target guards and
  post-processing (`Utterance`: fillers, replacements, terminal cleanup, commands).
- The realtime audio tap converter does small allocations and `Array.removeFirst` on residual
  chunks; measured CPU was low (~2.2% sample) but this can be moved to a lock-free ring buffer in
  M4 hardening.
- Idle unload frees TinyASR/TinyLID (log confirmed, next dictation reloads), but native allocator
  RSS retention was observed (172,320 → 170,080 KiB after unload).
- Context biasing is wired and verified through `contextChars`; no accuracy evaluation with custom
  vocabulary was run in M2.
- Hotkey is fixed at `⌃⌥Space`; configurable rebinding UI and keyboard event-tap hold-to-talk
  (Input Monitoring) are deferred.
- Auto language is chosen once at utterance start; live language switching mid-utterance (Android
  `switchSeq`) is not implemented.
- 5-minute recording cap and clearing Last dictation on new dictation/app switch remain for
  M3/M4 lifecycle polish; 2-minute Last dictation expiry, idle model unload and no-mic-at-idle are
  in place.
- Multi-display/full-screen bubble placement is configured (`canJoinAllSpaces`,
  `fullScreenAuxiliary`, clamped to visible frame) but was only exercised on the single-display
  test setup.
- TCC permissions are not granted to the ad-hoc app bundle in automated runs; direct-launched QA
  inherited Terminal permissions, while `open`-launched app correctly showed the permission caption.

## Next: M3 — Insertion & post-processing

From PLAN.md: Accessibility insertion and clipboard fallback/restore; secure-field fail-closed;
single-use target guards (app + field identity, fail closed on editor/focus change, brief
finalization retry, rejected text to Last dictation); track only own inserted text for
spacing/delete commands; port `Utterance` (fillers, replacements, terminal cleanup, commands where
reliable) with Swift unit tests mirroring Android behaviour; multi-display/Spaces positioning;
polish.
