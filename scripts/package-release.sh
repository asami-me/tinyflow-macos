#!/bin/bash
# Build (optional) and package TinyFlow.app into a compressed DMG with SHA-256 checksum.
# Usage: ./scripts/package-release.sh [--no-build]
# Optional: TINYFLOW_NOTARY_PROFILE=<notarytool keychain profile> (requires a non-ad-hoc TINYFLOW_SIGN_IDENTITY).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
NO_BUILD=0
if [ "${1:-}" = "--no-build" ]; then NO_BUILD=1; fi

VERSION=$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")
IDENTITY="${TINYFLOW_SIGN_IDENTITY:--}"
APP="$ROOT/build/TinyFlow.app"
DIST="$ROOT/build/dist"
STAGE="$ROOT/build/dmg-stage"
DMG="$DIST/TinyFlow-$VERSION.dmg"
SHA="$DMG.sha256"

if [ "$NO_BUILD" = "0" ]; then
  "$ROOT/scripts/build-app.sh"
fi
[ -d "$APP" ] || { echo "error: $APP missing (run build-app.sh first)" >&2; exit 1; }
codesign --verify --deep --strict "$APP"

mkdir -p "$DIST"
rm -rf "$STAGE"
mkdir -p "$STAGE"
# ditto preserves bundle symlinks, permissions, extended attributes and signatures.
ditto "$APP" "$STAGE/TinyFlow.app"
ln -s /Applications "$STAGE/Applications"
if [ "$IDENTITY" = "-" ]; then
  SIG_NOTE="This build is ad-hoc signed and not notarized. On first launch, right-click TinyFlow.app -> Open (or allow it in System Settings -> Privacy & Security)."
else
  SIG_NOTE="This build is code-signed ($IDENTITY). If notarized, it opens normally; otherwise right-click Open on first launch."
fi
if [ -n "${TINYFLOW_NOTARY_PROFILE:-}" ]; then SIG_NOTE="This build is code-signed and notarized."; fi
cat > "$STAGE/INSTALL.txt" <<TXT
TinyFlow $VERSION for macOS (Apple Silicon arm64, macOS 14+)
===========================================================

Install
-------
1. Drag TinyFlow.app into Applications.
2. Open TinyFlow from Applications. It runs in the menu bar with no Dock icon.
3. Download a language pack in your browser, then import it from
   TinyFlow -> Languages & Packs (size and SHA-256 are verified).

$SIG_NOTE

Privacy
-------
100% offline: no network code, no account, no telemetry. Audio stays in memory
and is never uploaded. The app never reads surrounding editor contents and
rejects secure fields. Last dictation is memory-only for 2 minutes.

License
-------
TinyFlow for macOS is GPL-3.0-or-later. TinyASR is Apache-2.0; license and NOTICE
files are inside the app bundle (Contents/Resources).
TXT

rm -f "$DMG" "$SHA"
hdiutil create -volname "TinyFlow $VERSION" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null

# Mount read-only and verify the packaged app/checksum before publishing.
MNT=$(mktemp -d /tmp/tinyflow-dmg.XXXXXX)
cleanup() { hdiutil detach "$MNT" >/dev/null 2>&1 || true; rmdir "$MNT" 2>/dev/null || true; }
trap cleanup EXIT
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DMG" >/dev/null
codesign --verify --deep --strict "$MNT/TinyFlow.app"
[ "$(plutil -extract CFBundleShortVersionString raw "$MNT/TinyFlow.app/Contents/Info.plist")" = "$VERSION" ]
[ -L "$MNT/Applications" ]
for f in silero_vad.onnx tinypar.tpar tinylid.bin; do
  [ -f "$MNT/TinyFlow.app/Contents/Resources/models/$f" ] || { echo "error: DMG missing $f" >&2; exit 1; }
done
hdiutil detach "$MNT" >/dev/null
trap - EXIT
rmdir "$MNT"

if [ -n "${TINYFLOW_NOTARY_PROFILE:-}" ]; then
  if [ "$IDENTITY" = "-" ]; then
    echo "error: TINYFLOW_NOTARY_PROFILE requires a real TINYFLOW_SIGN_IDENTITY" >&2
    exit 1
  fi
  xcrun notarytool submit "$DMG" --keychain-profile "$TINYFLOW_NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
fi

(cd "$DIST" && shasum -a 256 "TinyFlow-$VERSION.dmg" > "TinyFlow-$VERSION.dmg.sha256")
(cd "$DIST" && shasum -a 256 -c "TinyFlow-$VERSION.dmg.sha256")
echo "Packaged $DMG"
stat -f 'DMG bytes: %z' "$DMG"
cat "$SHA"
