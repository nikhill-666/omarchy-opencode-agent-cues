#!/usr/bin/env bash
# Install OpenCode Agent Cues: the Omarchy bar widget, the OpenCode companion
# plugin, the bundled voice clips, and the config needed by both.
#
#   ./install.sh              # install or update
#   ./install.sh --dry-run    # print what would change
#
# Run it after `omarchy plugin add <repo>` (the widget lives in the Omarchy
# plugin directory), or from a clone anywhere. It is idempotent and backs up
# the two OpenCode config files it edits.
set -euo pipefail

PKG=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OC="$HOME/.config/opencode"
WIDGET="$HOME/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues"
STAMP=$(date +%Y%m%d-%H%M%S)
DRY=0
ASSUME_YES=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    --yes | -y) ASSUME_YES=1 ;;
    *)
      echo "usage: $0 [--dry-run] [--yes]" >&2
      exit 2
      ;;
  esac
done

say() { printf '%s\n' "$*"; }
run() {
  if ((DRY)); then
    say "  + $*"
  else
    "$@"
  fi
}

if ! command -v opencode >/dev/null 2>&1; then
  echo "OpenCode is required. Install it first: omarchy default agent opencode" >&2
  exit 1
fi

default_agent=$(omarchy default agent 2>/dev/null || true)
if [[ -n ${default_agent:-} && ${default_agent:-} != "opencode" ]]; then
  say "note: your default agent is '$default_agent'; these cues only follow OpenCode."
fi

say "This will:"
say "  - put OpenCode Agent Cues on the Omarchy bar"
say "  - install the OpenCode companion and 51 voice clips under ~/.config/opencode"
say "  - register the companion in ~/.config/opencode/opencode.json"
say "  - turn off OpenCode's built-in attention notifications/sound in cli.json"
say "  - write ~/.config/opencode/agent-sounds.json (voice on)"
say "  OpenCode config backups are kept as *.bak-agent-cues-$STAMP."
if ((!DRY && !ASSUME_YES)); then
  read -r -p "Continue? [y/N] " answer
  [[ $answer =~ ^[Yy]$ ]] || {
    echo "cancelled"
    exit 1
  }
fi

# 1. Make the widget available in the Omarchy plugin directory.
if [[ $PKG != "$WIDGET" ]]; then
  run mkdir -p "$WIDGET"
  run cp "$PKG/manifest.json" "$PKG/BarWidget.qml" "$PKG/README.md" \
    "$PKG/MARKETPLACE.md" "$PKG/LICENSE" "$WIDGET/"
  run cp -a "$PKG/i18n" "$WIDGET/"
fi

# 2. Companion plugin and bundled clips (pre-rendered, no TTS needed to play).
run mkdir -p "$OC/plugins/agent-sounds" "$OC/sounds"
run cp "$PKG/companion/index.js" "$PKG/companion/generate.sh" \
  "$PKG/companion/open-console.sh" "$PKG/companion/test-sound.sh" \
  "$OC/plugins/agent-sounds/"
run cp -a "$PKG/companion/sounds/." "$OC/sounds/"
run chmod +x "$OC/plugins/agent-sounds/generate.sh" \
  "$OC/plugins/agent-sounds/open-console.sh" "$OC/plugins/agent-sounds/test-sound.sh"

# 3. Register the companion and turn off OpenCode's own attention cues (this
#    solution sends the notification and voice itself).
if ((DRY)); then
  say "  + update $OC/opencode.json (register agent-sounds)"
  say "  + update $OC/cli.json (attention notifications/sound off)"
else
  python3 - "$OC" "$STAMP" <<'PY'
import json, os, sys

oc, stamp = sys.argv[1], sys.argv[2]
plugin_dir = os.path.join(oc, "plugins", "agent-sounds")

def load(name):
    path = os.path.join(oc, name)
    if not os.path.exists(path):
        return path, None
    with open(path) as handle:
        return path, json.load(handle)

def save(path, data):
    text = json.dumps(data, indent=2) + "\n"
    with open(path, "w") as handle:
        handle.write(text)

# opencode.json
path, config = load("opencode.json")
if config is None:
    config = {"$schema": "https://opencode.ai/config.json"}
legacy = config.pop("plugin", None)
entries = config.get("plugins")
if entries is None:
    entries = legacy or []
elif legacy:
    entries = list(legacy) + list(entries)
entries = [
    entry for entry in entries
    if (entry if isinstance(entry, str) else entry.get("package")) != plugin_dir
]
entries.append({"package": plugin_dir, "options": {"volume": 0.9}})
config["plugins"] = entries
if os.path.exists(path):
    with open(path) as handle:
        before = handle.read()
    with open(f"{path}.bak-agent-cues-{stamp}", "w") as handle:
        handle.write(before)
save(path, config)

# cli.json
path, cli = load("cli.json")
if cli is None:
    cli = {"$schema": "https://opencode.ai/v2/cli.json"}
attention = cli.setdefault("attention", {})
attention["notifications"] = False
attention["sound"] = False
if os.path.exists(path):
    with open(path) as handle:
        before = handle.read()
    with open(f"{path}.bak-agent-cues-{stamp}", "w") as handle:
        handle.write(before)
save(path, cli)
PY
  say "  configs updated (backups: *.bak-agent-cues-$STAMP)"
fi

# 4. Voice preference. Bundled clips play by default; the widget's right-click
#    menu flips this file. A missing file means on.
if [[ ! -f "$OC/agent-sounds.json" ]]; then
  if ((DRY)); then
    say "  + write $OC/agent-sounds.json"
  else
    printf '{\n  "voice": true,\n  "volume": 0.9\n}\n' >"$OC/agent-sounds.json"
  fi
fi

# 5. Put the widget on the bar. A newly added widget loads without a restart.
export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
if ((DRY)); then
  say "  + omarchy-shell shell reloadPlugins"
  say "  + omarchy bar put io.github.nikhill-666.opencode-agent-cues --section right --after omarchy.tray"
else
  omarchy-shell shell reloadPlugins >/dev/null 2>&1 || true
  sleep 1
  omarchy bar put io.github.nikhill-666.opencode-agent-cues --section right --after omarchy.tray ||
    say "warning: could not place the widget; add it from the bar settings."
fi

# 6. Verify.
if ((!DRY)); then
  omarchy plugin validate "$WIDGET" >/dev/null 2>&1 && say "  widget validates"
  if opencode plugin list 2>/dev/null | grep -q agent-sounds; then
    say "  OpenCode companion loaded"
  else
    say "  note: the companion will load when OpenCode reloads its config."
  fi
fi

say ""
say "Installed. Right-click the chip for voice/test; click opens the agent console."
say "If the chip was already on the bar and still shows older code, restart the"
say "shell while the session is unlocked: omarchy restart shell"
