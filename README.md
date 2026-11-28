# OpenCode Agent Cues

An Omarchy bar chip that shows what the OpenCode agent is doing, plus optional
spoken cues and desktop notifications when it finishes, asks a question, wants
permission, or fails.

![idle, thinking and waiting](screenshots/states.png)

| State | The chip |
|---|---|
| **Idle** | a calm ring with a centre dot, still |
| **Thinking** | a cream comet tracing an infinity symbol, one loop every 2.4 s |
| **Waiting** | an urgent ring with a pulsing ping and a breathing `?` (question) or `!` (permission) |

The chip is one aggregate view: if any OpenCode session is waiting, it shows
waiting; otherwise any working session shows thinking; otherwise idle. The
tooltip names the state and the number of sessions.

- **Click** opens the agent console (the Quake console).
- **Right-click** opens **Agent Cues** — voice on/off and a test sound.

![The Agent Cues card](screenshots/menu.png)

## Requirements

- Omarchy with the Quickshell bar (this is a bar plugin).
- OpenCode 2.x. These cues follow **OpenCode only**; if your Omarchy default
  agent is Claude Code, Codex, etc., the chip stays idle.
- For voice: PipeWire with `pw-play` or `paplay` (both come with Omarchy).
- **No TTS is needed to use the voice.** The 51 clips are bundled WAVs; TTS is
  only used to regenerate them during development.

## Install

From the plugin store:

```sh
omarchy plugin add https://github.com/nikhill-666/omarchy-opencode-agent-cues.git --enable
~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues/install.sh
```

From a clone anywhere:

```sh
git clone https://github.com/nikhill-666/omarchy-opencode-agent-cues.git ~/opencode-agent-cues
~/opencode-agent-cues/install.sh
```

`install.sh` asks for confirmation before changing OpenCode's config; pass
`--yes` for an unattended install. It is idempotent and:

1. copies the widget into `~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues` when run from
   a clone,
2. installs the OpenCode companion into `~/.config/opencode/plugins/agent-sounds`
   and the 51 clips into `~/.config/opencode/sounds`,
3. registers the companion in `opencode.json` and turns OpenCode's own
   attention notifications/sound off (this solution sends its own),
4. writes `~/.config/opencode/agent-sounds.json` with voice on,
5. puts the widget on the right of the bar after the tray.

It backs up `opencode.json` and `cli.json` as `*.bak-agent-cues-<stamp>` and
prints a warning if your default agent is not OpenCode. `--dry-run` shows the
changes without writing.

If the chip was already on the bar and still shows older code after an update,
restart the shell while the session is unlocked:

```sh
omarchy restart shell
```

## Using it

The chip animates from the state file the companion writes. Hover for the
tooltip; click to open the console.

**Notifications** (from the companion, so they do not depend on the TUI's focus
tracking):

- question — the question title, critical, sticky until answered
- permission — “Permission needed” and the action, critical, sticky
- done — the session title and “Session done”
- error — the session title and the error

They are suppressed while you are looking at that same session’s console, during
Do Not Disturb, and for subagent sessions. Answering a question or permission
dismisses its toast; clicking a toast opens the console.

**Voice**

The right-click card has:

- **Voice cues — ON/OFF.** Notifications stay on when voice is off.
- **Test voice** — plays one random clip at the configured volume.

Clips are picked from a shuffled bag per category, so you hear all of a set
before a repeat, in a different order each time:

| Event | Clips |
|---|---|
| done | 16 |
| question | 13 |
| permission | 10 |
| error | 12 |

The same actions are scriptable:

```sh
omarchy-shell nik.agent toggleMenu
omarchy-shell nik.agent voice false
omarchy-shell nik.agent toggleVoice
omarchy-shell nik.agent test
```

## Configuration

| Path | What it is |
|---|---|
| `~/.config/opencode/agent-sounds.json` | `{"voice": true, "volume": 0.9}`; the right-click toggle writes this, and a missing file means voice on. `volume` is 0–1. |
| `~/.config/opencode/opencode.json` | registers the `agent-sounds` companion; its `options.volume` is the fallback volume when the pref file has none |
| `~/.config/opencode/cli.json` | OpenCode's own attention cues are turned off so there is no double toast/sound |
| `~/.local/state/opencode/agent-state.json` | widget state written by the companion (`state`, `kind`, `counts`, `updated`, `sessions`) |
| `~/.config/opencode/sounds/` | the bundled clips (one folder per category) |

The companion refreshes `updated` every 10 s while something is live; the widget
treats a busy state older than 45 s as idle, so a dead server cannot leave it
spinning.

### Regenerating the clips (optional, development)

The clips were rendered with the local `ttsd` service using Kokoro and the
`bf_emma` voice. If you have ttsd running:

```sh
~/.config/opencode/plugins/agent-sounds/generate.sh
AGENT_SOUNDS_VOICE=af_nicole ~/.config/opencode/plugins/agent-sounds/generate.sh
```

Phrases live in that script. This is not needed to use or install the plugin.

## Updating

```sh
omarchy plugin update io.github.nikhill-666.opencode-agent-cues
~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues/install.sh
```

Then restart the shell if the chip was already loaded.

## Uninstall

```sh
~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues/uninstall.sh --yes
# or, for a manual clone:
~/opencode-agent-cues/uninstall.sh --yes
```

It removes the companion, its clips, the voice preference and the bar widget.
OpenCode's own attention settings stay off in `cli.json`; re-enable
`attention.notifications` / `attention.sound` there if you want them back.

## Troubleshooting

- **The chip is missing.** `omarchy plugin validate ~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues`,
  then `omarchy bar put io.github.nikhill-666.opencode-agent-cues --section right --after omarchy.tray`.
- **It stays idle with OpenCode running.** `opencode plugin list | grep agent-sounds`;
  check `~/.local/state/opencode/agent-state.json`. A config reload or
  `opencode service restart` picks up a newly installed companion.
- **No voice.** Right-click → Voice cues ON, then Test voice. Check
  `command -v pw-play paplay`, that `~/.config/opencode/sounds` has the WAVs, and
  the `volume` in `agent-sounds.json`.
- **No notifications.** They are suppressed when the console is showing that
  session, and by Do Not Disturb (the Omarchy notification toggle). See the Omarchy
  notification service if other apps notify normally.
- **Another agent.** The chip only follows OpenCode; with a different default
  agent it stays idle by design.
- **Old animation after an update.** An installed widget does not always pick up
  new QML from a plugin reload; `omarchy restart shell` while unlocked.

## Privacy

Everything is local. The companion reads OpenCode's event stream for the
sessions on this machine, writes the state file and plays local WAVs. There is no
network access, no telemetry, no account and no API key.

## License

MIT for the plugin and scripts. The bundled voice clips were generated locally
with Kokoro/`bf_emma`; see `companion/sounds/NOTICE.md` for the note on
confirming the model and voice terms before redistribution.

Marketplace and packaging requirements are tracked in
[MARKETPLACE.md](MARKETPLACE.md).
