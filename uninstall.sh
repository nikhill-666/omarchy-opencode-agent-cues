#!/usr/bin/env bash
# Remove OpenCode Agent Cues: the bar widget, the companion plugin and the
# bundled voice clips. OpenCode's own attention settings are left as they are
# (this installer turned them off; turn them back on in cli.json if wanted).
#
#   ./uninstall.sh --yes
set -euo pipefail

PKG=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OC="$HOME/.config/opencode"
WIDGET="$HOME/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues"
STAMP=$(date +%Y%m%d-%H%M%S)

if [[ ${1:-} != "--yes" ]]; then
  cat <<'MSG'
This removes:
  - the agent-sounds entry from ~/.config/opencode/opencode.json
  - ~/.config/opencode/plugins/agent-sounds
  - the wav files this package put in ~/.config/opencode/sounds
  - ~/.config/opencode/agent-sounds.json
  - the OpenCode Agent Cues bar widget (io.github.nikhill-666.opencode-agent-cues)

It does not touch your sessions or other plugins. Re-run with --yes to proceed.
MSG
  exit 1
fi

if command -v opencode >/dev/null 2>&1 && [[ -f $OC/opencode.json ]]; then
  python3 - "$OC" "$STAMP" <<'PY'
import json, os, sys

oc, stamp = sys.argv[1], sys.argv[2]
path = os.path.join(oc, "opencode.json")
plugin_dir = os.path.join(oc, "plugins", "agent-sounds")
with open(path) as handle:
    raw = handle.read()
with open(f"{path}.bak-agent-cues-{stamp}", "w") as handle:
    handle.write(raw)
config = json.loads(raw)
entries = config.get("plugins")
if entries is None:
    entries = config.pop("plugin", []) or []
else:
    config.pop("plugin", None)
config["plugins"] = [
    entry for entry in entries
    if (entry if isinstance(entry, str) else entry.get("package")) != plugin_dir
]
with open(path, "w") as handle:
    handle.write(json.dumps(config, indent=2) + "\n")
PY
fi

# Remove the companion and its clips (only the files this package ships).
if [[ -d $PKG/companion/sounds ]]; then
  while IFS= read -r -d '' wav; do
    rel=${wav#"$PKG/companion/sounds/"}
    rm -f "$OC/sounds/$rel"
  done < <(find "$PKG/companion/sounds" -type f -name '*.wav' -print0)
  for dir in "$OC"/sounds/*; do
    [[ -d $dir ]] && rmdir "$dir" 2>/dev/null || true
  done
  rmdir "$OC/sounds" 2>/dev/null || true
fi
rm -rf "$OC/plugins/agent-sounds"
rm -f "$OC/agent-sounds.json"

# Remove the bar widget.
export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
omarchy plugin disable io.github.nikhill-666.opencode-agent-cues >/dev/null 2>&1 || true
omarchy plugin remove io.github.nikhill-666.opencode-agent-cues --yes >/dev/null 2>&1 || true

echo "Removed OpenCode Agent Cues."
echo "OpenCode's attention notifications/sound remain off in cli.json if you want them back."
