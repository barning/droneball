#!/bin/bash
# Headless smoke test: imports, runs the game for N seconds, fails on script errors.
# usage: tools/smoke_test.sh [seconds=20] [extra user args e.g. --mode=vs_ai]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
SECS="${1:-20}"; shift || true
cd "$ROOT/godot"
timeout 180 "$GODOT" --headless --path . --editor --quit >/dev/null 2>&1
LOG=$(timeout $((SECS + 60)) "$GODOT" --headless --path . --audio-driver Dummy -- --quit-after-sec="$SECS" "$@" 2>&1)
echo "$LOG" | grep -v -E "^$" | tail -40
if echo "$LOG" | grep -q -E "SCRIPT ERROR|Parse Error|Failed to load script|ERROR: .*\.gd"; then
  echo "SMOKE TEST: FAILED"; exit 1
fi
echo "SMOKE TEST: OK"
