#!/usr/bin/env bash
# Capture the standard screenshot set for a critic round.
# Usage: tools/capture_all.sh [outdir]   (needs a display)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-evidence/latest}"
mkdir -p "$OUT" "$OUT/blind"
G="godot --path . tools/capture.tscn --"

shot() {
  local name="$1"; shift
  $G --out="$OUT/$name.png" "$@" >/dev/null 2>&1 && echo "  shot $name" || echo "  FAILED $name"
  $G --out="$OUT/blind/$name.png" --blind "$@" >/dev/null 2>&1 && echo "  blind $name" || echo "  FAILED blind $name"
}

shot 01_code_tv        --tool=code   --mode=tv
shot 02_code_handheld  --tool=code   --mode=handheld
shot 03_keyboard       --tool=code   --mode=handheld --extra=keyboard
shot 04_graph          --tool=graph  --mode=tv
shot 05_sprite         --tool=sprite --mode=tv
shot 06_sound          --tool=sound  --mode=tv
shot 07_files          --tool=files  --mode=tv
shot 08_preview        --tool=code   --mode=tv --extra=preview
echo "done -> $OUT"
