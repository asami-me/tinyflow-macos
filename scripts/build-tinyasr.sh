#!/bin/bash
# Fetch the pinned Apache-2.0 TinyASR revision and build its static C-API library for arm64 macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REVISION="c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
UPSTREAM="https://github.com/dkaraush/tinyasr.git"
SRC="$ROOT/build/tinyasr"
TARGET_DIR="$ROOT/build/tinyasr-target"
OUT_DIR="$ROOT/build/tinyasr/lib"

if ! rustup target list --installed 2>/dev/null | grep -qx 'aarch64-apple-darwin'; then
  echo "error: Rust target aarch64-apple-darwin is not installed." >&2
  echo "       run: rustup target add aarch64-apple-darwin" >&2
  exit 1
fi

if [ ! -d "$SRC/.git" ]; then
  mkdir -p "$SRC"
  git -C "$SRC" init -q
  git -C "$SRC" sparse-checkout set src include
  git -C "$SRC" remote add origin "$UPSTREAM"
fi

if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$REVISION" ]; then
  git -C "$SRC" fetch --depth=1 --filter=blob:none origin "$REVISION"
  git -C "$SRC" checkout --detach -q "$REVISION"
fi

# The upstream tree must be unmodified at the pinned revision.
git -C "$SRC" diff --exit-code HEAD -- src include Cargo.toml
# Vendored API headers must match the pinned upstream headers exactly.
diff -q "$SRC/include/tinyasr.h" "$ROOT/Sources/CTinyASR/include/tinyasr.h"
diff -q "$SRC/include/tinylid.h" "$ROOT/Sources/CTinyASR/include/tinylid.h"

CARGO_TARGET_DIR="$TARGET_DIR" cargo build \
  --manifest-path "$SRC/Cargo.toml" \
  --release --lib --features c-api \
  --target aarch64-apple-darwin

mkdir -p "$OUT_DIR"
cp "$TARGET_DIR/aarch64-apple-darwin/release/libtinyasr.a" "$OUT_DIR/libtinyasr.a"
echo "TinyASR $REVISION built for aarch64-apple-darwin:"
ls -lh "$OUT_DIR/libtinyasr.a"
lipo -info "$OUT_DIR/libtinyasr.a"
