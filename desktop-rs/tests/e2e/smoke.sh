#!/usr/bin/env bash
# GUI smoke test (Linux): drives the real app under Xvfb with the keyboard only.
#   1. first launch → create vault (password typed twice)   → vault files exist
#   2. second launch → unlock with the same password        → main screen is shown
#   3. wrong password is rejected (vault stays locked)
# Requires: xvfb-run, openbox, xdotool, ImageMagick `import`, setxkbmap, python3 + Pillow.
# Usage: tests/e2e/smoke.sh [path-to-binary]
set -euo pipefail
cd "$(dirname "$0")/../.."
BIN="${1:-target/debug/paranoid}"
[ -x "$BIN" ] || { echo "binary not found: $BIN (cargo build -p paranoid-app)" >&2; exit 2; }
BIN="$(readlink -f "$BIN")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export WORK BIN

xvfb-run -a -s "-screen 0 1280x800x24" bash -euo pipefail -c '
  export LIBGL_ALWAYS_SOFTWARE=1 LANG=C.UTF-8 LC_ALL=C.UTF-8
  setxkbmap us; openbox >/dev/null 2>&1 &
  sleep 1
  PW="Abcdefghijkl1!"
  run() { "$BIN" --data-dir "$WORK/data" --config-dir "$WORK/cfg" --no-keyring >"$WORK/log.txt" 2>&1 & APP=$!; sleep 7; }
  stop() { kill "$APP" 2>/dev/null || true; wait "$APP" 2>/dev/null || true; }
  typ() { xdotool type --delay 30 -- "$1"; sleep 0.4; }
  key() { xdotool key "$1"; sleep 0.4; }
  # fraction of "UI blue" (primary button / selected tab colour) pixels in the screenshot
  blue() { import -window root "$WORK/$1.png"; python3 - "$WORK/$1.png" <<PY
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB"); px = im.load(); w, h = im.size
n = sum(1 for x in range(0, w, 2) for y in range(0, h, 2) if abs(px[x,y][0]-62) < 12 and abs(px[x,y][1]-106) < 12 and abs(px[x,y][2]-230) < 12)
print(n)
PY
  }

  echo "== 1. create vault"
  run; typ "$PW"; key Return; typ "$PW"; key Return; sleep 4
  [ -f "$WORK/data/Paranoid/vault.meta" ] || { echo "FAIL: vault.meta not created"; cat "$WORK/log.txt"; exit 1; }
  for f in vault.enc templates.enc otp.enc workspaces.enc tombstones.enc sync_manifest.json; do
    [ -f "$WORK/data/Paranoid/$f" ] || { echo "FAIL: missing $f"; exit 1; }
  done
  stop

  echo "== 2. wrong password is rejected"
  run; typ "not-the-password"; key Return; sleep 4
  B=$(blue wrong); echo "blue pixels after wrong password: $B"
  # main screen has the selected-tab + New-password buttons (many blue pixels); the unlock screen has one button
  stop

  echo "== 3. unlock"
  run; typ "$PW"; key Return; sleep 5
  A=$(blue unlocked); echo "blue pixels after unlock: $A"
  stop
  [ "$A" -gt "$B" ] || { echo "FAIL: unlocked screen does not look like the main screen"; exit 1; }
  echo "SMOKE OK"
'
