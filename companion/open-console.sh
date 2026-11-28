#!/bin/bash
# Reveal and focus the OpenCode agent console (the Super+` Quake console).
# Used as the click action on agent-sounds notifications.
set -u

addr=$(hyprctl clients -j 2>/dev/null |
  jq -r 'first(.[] | select(.class == "org.omarchy.agent" or .class == "org.omarchy.opencode" or ((.title // "") | startswith("OC | "))) | .address) // empty')

[[ -n $addr ]] || exit 0

hyprctl dispatch "hl.dsp.focus({window=\"address:$addr\"})" >/dev/null 2>&1
