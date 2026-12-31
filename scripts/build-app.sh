#!/bin/bash
# One-command build: TinyASR static lib, SwiftPM release build, TinyFlow.app bundle and signing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/TinyFlow.app"
IDENTITY="${TINYFLOW_SIGN_IDENTITY:--}"

"$ROOT/scripts/build-tinyasr.sh"
"$ROOT/scripts/prepare-runtime-models.sh"

cd "$ROOT"
swift build -c release --product TinyFlowMac
swift build -c release --product tinyflow-cli

rm -rf "$APP" "$ROOT/build/AppIcon.iconset" "$ROOT/build/AppIcon.icns"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/models" "$APP/Contents/Resources/ThirdParty"
cp "$ROOT/.build/release/TinyFlowMac" "$APP/Contents/MacOS/TinyFlowMac"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
swift "$ROOT/scripts/make-icon.swift" "$ROOT/build/AppIcon.iconset"
iconutil -c icns "$ROOT/build/AppIcon.iconset" -o "$ROOT/build/AppIcon.icns"
cp "$ROOT/build/AppIcon.icns" "$APP/Contents/Resources/TinyFlow.icns"
cp "$ROOT/build/runtime-models/"* "$APP/Contents/Resources/models/"
cp "$ROOT/third_party/TinyASR-LICENSE.txt" "$APP/Contents/Resources/ThirdParty/TinyASR-LICENSE.txt"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
cp "$ROOT/NOTICE" "$APP/Contents/Resources/NOTICE"

# Verify staged resources once more in the bundle.
for pair in \
  "silero_vad.onnx f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31" \
  "tinypar.tpar 0a1d94dd4580a67ba3a38946ff66681e2640bf02e411604410a12b6103896ac9" \
  "tinylid.bin fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc"; do
  set -- $pair
  actual=$(shasum -a 256 "$APP/Contents/Resources/models/$1" | awk '{print $1}')
  [ "$actual" = "$2" ] || { echo "error: bundled $1 checksum mismatch" >&2; exit 1; }
done

if [ "$IDENTITY" = "-" ]; then
  codesign --force --sign - --timestamp=none "$APP"
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | sed 's/^/  /'
echo "Built $APP"
du -sh "$APP"
