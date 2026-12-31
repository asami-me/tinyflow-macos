#!/bin/bash
# Generate 16 kHz mono PCM16 WAV fixtures with macOS `say` + `afconvert`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/test-audio"
mkdir -p "$OUT"

EN_VOICE="${TINYFLOW_EN_VOICE:-Samantha (English (US))}"
AR_VOICE="${TINYFLOW_AR_VOICE:-Majed (Arabic (World))}"

say -v "$EN_VOICE" -o "$OUT/en.aiff" \
  "The quick brown fox jumps over the lazy dog. Today is a beautiful day."
say -v "$AR_VOICE" -o "$OUT/ar.aiff" \
  "مرحباً، هذا اختبار للتعرف على الكلام باللغة العربية. كيف حالك اليوم؟"
# >300 characters so TinyPar's full-context `replace` event is exercised.
say -v "$EN_VOICE" -o "$OUT/en_para.aiff" \
  "The quick brown fox jumps over the lazy dog and runs across the wide green field. [[slnc 900]] Today is a beautiful day for a long walk in the park with friends and family. [[slnc 900]] Tomorrow we will meet at the library to review the notes and plan the next steps for our project. [[slnc 900]] Please remember to bring the blue notebook, a pen, and some water so we can stay focused."

afconvert -f WAVE -d LEI16@16000 -c 1 "$OUT/en.aiff" "$OUT/en.wav"
afconvert -f WAVE -d LEI16@16000 -c 1 "$OUT/ar.aiff" "$OUT/ar.wav"
afconvert -f WAVE -d LEI16@16000 -c 1 "$OUT/en_para.aiff" "$OUT/en_para.wav"
rm -f "$OUT/en.aiff" "$OUT/ar.aiff" "$OUT/en_para.aiff"
echo "wrote $OUT/en.wav, $OUT/ar.wav and $OUT/en_para.wav"
