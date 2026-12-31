#!/bin/bash
# Stage and SHA-256-verify the three small Apache-2.0 runtime models (VAD, TinyPar, TinyLID).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/runtime-models"
DOWNLOADS="$ROOT/build/downloads"
REV="0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

mkdir -p "$OUT" "$DOWNLOADS"

verify() { # name expected_bytes expected_sha256
  local name="$1" bytes="$2" sha="$3" file="$OUT/$1"
  [ -f "$file" ] || return 1
  local actual_bytes actual_sha
  actual_bytes=$(stat -f %z "$file" 2>/dev/null || stat -c %s "$file")
  [ "$actual_bytes" = "$bytes" ] || return 1
  actual_sha=$(shasum -a 256 "$file" | awk '{print $1}')
  [ "$actual_sha" = "$sha" ] || return 1
}

if verify silero_vad.onnx 2204103 f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31 \
   && verify tinypar.tpar 809036 0a1d94dd4580a67ba3a38946ff66681e2640bf02e411604410a12b6103896ac9 \
   && verify tinylid.bin 4443098 fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc; then
  echo "runtime models already staged and verified in $OUT"
  exit 0
fi

# Prefer an explicit source directory, then a sibling Android checkout, then pinned Hugging Face .gz files.
SOURCES=()
[ -n "${TINYFLOW_RUNTIME_SRC:-}" ] && SOURCES+=("$TINYFLOW_RUNTIME_SRC")
[ -d "$ROOT/../tinyflow/app/src/main/assets/models" ] && SOURCES+=("$ROOT/../tinyflow/app/src/main/assets/models")

stage_one() { # name bytes sha hf_name
  local name="$1" bytes="$2" sha="$3" hf="$4"
  if verify "$name" "$bytes" "$sha"; then return 0; fi
  for dir in "${SOURCES[@]}"; do
    if [ -f "$dir/$name" ]; then
      cp "$dir/$name" "$OUT/$name"
      if verify "$name" "$bytes" "$sha"; then
        echo "staged $name from $dir"
        return 0
      fi
    fi
  done
  echo "downloading $name from pinned Hugging Face revision..."
  curl -fL --retry 3 -o "$DOWNLOADS/$hf" \
    "https://huggingface.co/TelegramMessenger/TinyASR/resolve/$REV/models/$hf"
  gzip -dc "$DOWNLOADS/$hf" > "$OUT/$name.part"
  mv "$OUT/$name.part" "$OUT/$name"
  if ! verify "$name" "$bytes" "$sha"; then
    echo "error: $name failed size/SHA-256 verification" >&2
    exit 1
  fi
  echo "staged $name from pinned Hugging Face revision"
}

stage_one silero_vad.onnx 2204103 f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31 silero_vad.onnx.gz
stage_one tinypar.tpar 809036 0a1d94dd4580a67ba3a38946ff66681e2640bf02e411604410a12b6103896ac9 tinypar.tpar.gz
stage_one tinylid.bin 4443098 fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc tinylid.bin.gz
echo "runtime models verified in $OUT"
