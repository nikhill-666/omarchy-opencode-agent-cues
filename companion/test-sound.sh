#!/usr/bin/env bash
# Play one random attention clip, for the bar widget's "Test voice" row.
set -u

ROOT="$HOME/.config/opencode"
PREFS="$ROOT/agent-sounds.json"
SOUNDS="$ROOT/sounds"

VOLUME=$(jq -r '.volume // 0.9' "$PREFS" 2>/dev/null) || VOLUME=0.9
[[ $VOLUME =~ ^[0-9]*\.?[0-9]+$ ]] || VOLUME=0.9

FILE=$(find "$SOUNDS" -mindepth 2 -maxdepth 2 -type f -name '*.wav' 2>/dev/null | shuf -n 1)
[[ -n ${FILE:-} ]] || exit 0

if command -v pw-play >/dev/null 2>&1; then
  exec pw-play --volume="$VOLUME" "$FILE"
fi

if command -v paplay >/dev/null 2>&1; then
  LEVEL=$(awk -v v="$VOLUME" 'BEGIN { printf "%d", v * 65535 }')
  exec paplay --volume="$LEVEL" "$FILE"
fi
