#!/bin/bash
# Renders the real Forward+ path under Xvfb + lavapipe and saves a PNG.
# usage: tools/screenshot.sh <out.png> [delay_sec=6] [extra user args e.g. --mode=vs_ai]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
OUT="$1"; DELAY="${2:-6}"; shift 2 || shift $#
cd "$ROOT/godot"
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json timeout 240 xvfb-run -a -s "-screen 0 1600x900x24" \
  "$GODOT" --path . --rendering-driver vulkan --audio-driver Dummy -- --shot="$OUT" --shot-delay="$DELAY" "$@" 2>&1 \
  | grep -v -E "^$|ALSA|audio" | tail -20
