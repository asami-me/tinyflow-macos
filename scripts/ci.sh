#!/bin/bash
# Local gate: build TinyASR + app, run unit tests, verify bundle/signing and no-network invariants.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

./scripts/build-tinyasr.sh
./scripts/prepare-runtime-models.sh
swift test
./scripts/build-app.sh

APP="$ROOT/build/TinyFlow.app"
BIN="$APP/Contents/MacOS/TinyFlowMac"

echo "== bundle checks =="
[ "$(plutil -extract LSUIElement raw "$APP/Contents/Info.plist")" = "true" ] || {
  echo "error: LSUIElement must be true" >&2; exit 1;
}
[ -n "$(plutil -extract NSMicrophoneUsageDescription raw "$APP/Contents/Info.plist")" ] || {
  echo "error: NSMicrophoneUsageDescription is required" >&2; exit 1;
}
[ -f "$APP/Contents/Resources/TinyFlow.icns" ] || {
  echo "error: missing app icon TinyFlow.icns" >&2; exit 1;
}
codesign --verify --deep --strict "$APP"
missing=0
for f in silero_vad.onnx tinypar.tpar tinylid.bin; do
  [ -f "$APP/Contents/Resources/models/$f" ] || { echo "error: missing $f" >&2; missing=1; }
done
[ -f "$APP/Contents/Resources/ThirdParty/TinyASR-LICENSE.txt" ] || {
  echo "error: missing TinyASR license" >&2; exit 1;
}
[ "$missing" = "0" ] || exit 1

echo "== no-network source scan =="
if grep -RInE 'URLSession|NSURLConnection|NWConnection|import Network|CFSocket|CFNetwork|WKWebView|WebKit|https?://' \
    Sources/TinyFlowMac Sources/TinyFlowCore Sources/TinyFlowASR; then
  echo "error: forbidden network API/URL reference in app sources" >&2
  exit 1
fi
if otool -L "$BIN" | grep -E 'CFNetwork|Network\.framework|WebKit'; then
  echo "error: app binary links a network/web framework" >&2
  exit 1
fi
echo "no network APIs or URL literals in app sources; binary links no network/web framework"

echo "== sizes and digests =="
ls -lh "$BIN" "$ROOT/.build/release/tinyflow-cli"
du -sh "$APP"
shasum -a 256 "$BIN"

echo "== release packaging check =="
./scripts/package-release.sh --no-build

echo "CI OK"
