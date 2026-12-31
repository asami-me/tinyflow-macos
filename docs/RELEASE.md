# TinyFlow for macOS — Release & Install (v0.1.0)

**Status:** M4 hardening & distribution complete. `v0.1.0` is the first packaged
Apple Silicon (arm64) build for macOS 14+. Build artifacts live under the git-ignored
`build/dist/` directory and are distributed through the GitHub release; none are committed.

## Release artifacts

| Item | Value |
| :--- | :--- |
| DMG | `TinyFlow-0.1.0.dmg` |
| DMG size | 7,833,799 bytes (~7.47 MiB) |
| SHA-256 | `34ba2af463b4771245e3dae281da760ef21ea6caf7ec8ab9412adbc545678ac0` |
| Checksum file | `TinyFlow-0.1.0.dmg.sha256` (`shasum -a 256 -c` compatible) |
| Signing | Ad-hoc (`codesign --sign -`); **not notarized** (build machine has only Apple Development and self-sign identities) |
| Bundle | `TinyFlow.app` (`org.tinyflow.macos`, version `0.1.0`, build `1`) |

## Install (ad-hoc build)

1. Download `TinyFlow-0.1.0.dmg` and `TinyFlow-0.1.0.dmg.sha256`.
2. Verify the download:
   ```bash
   shasum -a 256 -c TinyFlow-0.1.0.dmg.sha256
   ```
3. Open the DMG and drag **TinyFlow.app** into **Applications**.
4. Because this build is ad-hoc signed (not Developer ID / notarized), macOS will block
   the first launch with Gatekeeper. Right-click **TinyFlow.app → Open** once (or allow it
   in **System Settings → Privacy & Security**), then confirm **Open**.
5. TinyFlow runs in the menu bar with no Dock icon (`LSUIElement`). Grant **Microphone** and
   **Accessibility** permissions from **TinyFlow → Permissions** (required for dictation and
   insertion).
6. Download a language pack (`.tzf.gz`) in your browser and import it from
   **TinyFlow → Languages & Packs**; TinyFlow verifies exact size and SHA-256 before use.

The DMG also contains an `INSTALL.txt` with these steps and a `/Applications` symlink.

## Build and package from source

```bash
./scripts/ci.sh                    # TinyASR + 63 tests + release build + bundle checks + DMG check
./scripts/package-release.sh       # build app, create DMG, verify mount/signature, write SHA-256
```

- `scripts/package-release.sh --no-build` packages the existing `build/TinyFlow.app` (used by CI).
- Reads the version from `Resources/Info.plist`.
- Creates a compressed HFS+ DMG with `TinyFlow.app`, `/Applications` symlink and `INSTALL.txt`;
  verifies the DMG (`hdiutil verify`), mounts it read-only, checks codesign, version, symlink and
  bundled runtime models, detaches, then writes `TinyFlow-<version>.dmg.sha256` and verifies it.
- Builds are arm64-only, macOS 14+, no network frameworks/URLs in app targets (CI scan + `otool -L`).

### Signing / notarization when a Developer ID is available

The current machine has no **Developer ID Application** certificate, so `v0.1.0` is ad-hoc and
not notarized. When a Developer ID is available:

```bash
TINYFLOW_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
TINYFLOW_NOTARY_PROFILE="<notarytool keychain profile>" \
./scripts/package-release.sh
```

`build-app.sh` signs with hardened runtime + secure timestamp. `package-release.sh` then submits
the DMG with `xcrun notarytool submit --wait`, staples it (`xcrun stapler staple`), and checks
`spctl --assess`. This notarization path is implemented but was **not exercised** in M4 because
no Developer ID certificate/profile is installed here.

## What is in v0.1.0 (M0–M4)

- Menu-bar (`LSUIElement`) AppKit app with floating non-activating bubble, live two-line
  two-tone caption, hold/tap/cancel/drag gestures, Carbon global hotkey **⌃⌥Space**.
- Offline TinyASR engine (pinned `c2e03f26…`), bundled verified runtime models (Silero VAD,
  TinyPar, TinyLID), browser-downloaded/size+SHA-verified language packs (94-language catalog,
  37 packs), TinyLID auto-detect, context biasing, optional 6 s auto-finish, 5-minute idle unload.
- Safe insertion: single-use target guard (pid/role/editability/identifier/frame metadata, never
  editor contents), secure fields rejected fail-closed, AX insertion with settable precheck,
  clipboard + ⌘V fallback with pasteboard snapshot/restore, rejected/recovered text in memory-only
  2-minute Last dictation.
- Web content support (M4): Safari and Electron/Chromium apps use clipboard paste because their AX
  trees can report success while ignoring `AXSelectedText` writes; Electron apps get
  `AXManualAccessibility` enabled on activation; brief start retries handle lazy browser AX focus.
- Post-processing: terminal cleanup (Terminal, iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm,
  Hyper, or **Terminal mode everywhere**), replacement rules, conservative EN/AR filler removal,
  whole-utterance commands with own-text tracking, 5-minute recording cap.
- Privacy: 100% offline (no network APIs/frameworks in app targets), audio only in memory, no
  recordings on disk, no telemetry/account. Last dictation is memory-only and cleared on new
  dictation / 2-minute expiry.
- License: GPL-3.0-or-later; TinyASR Apache-2.0 license/NOTICE and vendored headers preserved.

## Verification summary (M4)

- 63/63 unit tests (`swift test`), including M4 edge tests (CRLF/malformed replacement rules,
  sequential replacements, terminal dot tokens, filler-only input, very long transcript, Unicode
  insert buffer, Last dictation boundary, EngineGuard crash markers, placement degenerate screens).
- `scripts/ci.sh` green: TinyASR build, tests, release build, bundle/sign/LSUIElement/microphone,
  no-network source scan + `otool -L`, DMG packaging + mounted verification + SHA-256.
- Edge checks: crash-marker recovery (`engine_loading` → blocked → UI Reset Speech Engine clears
  markers and models unload), disable during listening (cancel + bubble hide + pref persist),
  multi-item pasteboard with custom types restored exactly after clipboard fallback.
- Profiling: 8 consecutive dictations in one session; no RSS growth trend (peak 181,280 KiB,
  end 170,416 KiB; after unload 165,088 KiB), ~2.66 s CPU time per 4.3 s audio dictation
  (multi-thread TinyASR inference), idle bubble 44,288 KiB RSS / 0.0% CPU.
- App matrix: TextEdit (AX), Safari (clipboard, page title confirmed), Obsidian Electron
  (clipboard, note text/save confirmed, clipboard restored), Terminal.app (auto terminal cleanup,
  lowercase/no trailing period, clipboard fallback confirmed in `cat > file`). VS Code and Termius
  were not installed on this machine and remain untested.

## Known limitations (v0.1.0)

- Ad-hoc signed; not notarized. Gatekeeper requires the one-time right-click Open step.
- Apple Silicon arm64 only; macOS 14+; no Intel/universal binary.
- Manual app matrix still lacks VS Code, Termius and other Electron/terminal forks; unknown terminal
  bundle IDs need **Terminal mode everywhere**.
- Electron apps only expose AX focus after `AXManualAccessibility` is set before the field is
  clicked; TinyFlow prepares Electron apps on activation/launch, but for an Electron app already
  focused before TinyFlow started, click the field once (or restart dictation) so focus is
  published. Safari/WebKit and Electron targets always use clipboard paste rather than AX writes.
- Finalization retry for a transient "no focused element" is implemented (1.2 s / 80 ms steps);
  rejection path verified, transient recovery branch not separately exercised.
- Multi-display/full-screen placement is covered by pure unit tests; physical verification on one
  display only.
- Hotkey fixed at `⌃⌥Space`; no rebinding UI or keyboard hold-to-talk event tap.
- Auto language chosen once at utterance start; realtime converter uses small allocations;
  native allocator retains RSS after idle unload (models freed and reloaded on next use).
- Context biasing is wired/logged; no custom-vocabulary accuracy evaluation.
