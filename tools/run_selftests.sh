#!/bin/bash
# Runs every headless self-test script (godot/scripts/**/*_selftest.gd). Fails if any prints FAIL or errors.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
cd "$ROOT/godot"
timeout 180 "$GODOT" --headless --path . --editor --quit >/dev/null 2>&1
STATUS=0
for t in $(find scripts -name '*_selftest.gd' | sort); do
  echo "=== res://$t"
  OUT=$(timeout 180 "$GODOT" --headless --path . --audio-driver Dummy --script "res://$t" 2>&1)
  echo "$OUT" | grep -E "PASS|FAIL|ERROR" | tail -30
  if echo "$OUT" | grep -q -E "FAIL|SCRIPT ERROR|Parse Error" || ! echo "$OUT" | grep -q "PASS"; then
    STATUS=1
  fi
done
[ $STATUS -eq 0 ] && echo "SELFTESTS: OK" || echo "SELFTESTS: FAILED"
exit $STATUS
