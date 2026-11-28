# Marketplace requirements and status

This is the packaging and submission checklist for **OpenCode Agent Cues**
(`io.github.nikhill-666.opencode-agent-cues`). It is deliberately scoped to **OpenCode**: the plugin follows one
agent harness, not every harness Omarchy can launch.

## Package layout

```
manifest.json             Omarchy bar-widget manifest
BarWidget.qml             the chip, popup and animations
i18n/en.json              strings
README.md                 user guide
MARKETPLACE.md            this file
CHANGELOG.md              release history
LICENSE                   MIT, plus the clip-generation note
install.sh                one-shot setup for the widget + companion
uninstall.sh              removal, with confirmation
screenshots/              states and the right-click card
companion/
  index.js                the OpenCode server plugin
  generate.sh             optional clip regeneration (needs ttsd)
  open-console.sh         click target: focus the agent console
  test-sound.sh           Test voice
  sounds/                 51 bundled WAVs, four categories
```

## Manifest

- `id: io.github.nikhill-666.opencode-agent-cues`, `name: OpenCode Agent Cues`, `version: 0.2.0`
- `kinds: ["bar-widget"]`, `entryPoints.barWidget: BarWidget.qml`
- `barWidget`: display name `agent`, category `Tools`, `allowMultiple: false`,
  default section `right`, aliases `opencode|agent|ai|thinking|busy|waiting`
- Validated with `omarchy plugin validate ~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues`
- No network, npm, or external runtime beyond Omarchy's Quickshell and OpenCode.

## Install and zero-config

- `omarchy plugin add https://github.com/nikhill-666/omarchy-opencode-agent-cues.git --enable` clones and enables the widget; the repo root is
  the plugin root.
- `install.sh` detects OpenCode, installs the companion and clips, merges the
  two OpenCode config files with backups, writes the voice preference and puts
  the widget on the bar. It lists every config change and asks for confirmation
  (or takes `--yes`), and warns when `omarchy default agent` is not `opencode`,
  because the chip will otherwise stay idle.
- There is no agent picker by design; the earlier agent-agnostic adapter plan is
  not part of this package.
- The widget idles cleanly if the companion is missing, so a partial install
  does not break the shell.
- `install.sh --dry-run` is supported.
- `omarchy`'s plugin manager has no install hook, so the script is a documented
  one-liner after `plugin add`, not an automatic post-install action.
- An installed widget does not always pick up new QML from `reloadPlugins`;
  `omarchy restart shell` while unlocked is the reliable update step.

## Bundled voice (no TTS dependency)

- 51 pre-rendered WAVs, 3.4 MB, in `companion/sounds/{done,question,permission,error}`.
- Playback uses `pw-play` or `paplay` (Omarchy ships PipeWire). No `ttsd`, model,
  network or API key is needed to use the voice.
- `ttsd` is only required for `generate.sh` during development.
- Voice is optional: the right-click card toggles it; a missing preference file
  means on; notifications are independent.
- `test-sound.sh` gives a one-click preview.
- The clips were generated with Kokoro 82M and `bf_emma`. Kokoro is Apache 2.0;
  **confirm the model/voice terms for redistributing generated audio before
  submission.** See `companion/sounds/NOTICE.md`.

## Runtime contract

- Companion: OpenCode server plugin `nik.agent-sounds` (registered under
  `plugins` in `opencode.json`, with `options.volume`).
- State: `~/.local/state/opencode/agent-state.json`
  - `state`: `idle | working | waiting`
  - `kind`: `question | permission | null`
  - `counts`: `{ working, waiting }`
  - `updated`: epoch ms; refreshed every 10 s while live
  - `sessions`: non-idle session summaries
- The widget treats a busy state older than 45 s as idle.
- The companion also sends the notifications and voices; OpenCode's own
  `attention.notifications` and `attention.sound` are turned off by
  `install.sh` to avoid duplicates.
- Question/permission toasts are sticky and auto-dismiss when the form is
  answered; clicking a toast focuses the console.

## Files written

| Path | Written by | Notes |
|---|---|---|
| `~/.config/opencode/opencode.json` | install.sh | registers the companion; backup kept |
| `~/.config/opencode/cli.json` | install.sh | attention cues off; backup kept |
| `~/.config/opencode/agent-sounds.json` | install.sh, widget | voice/volume |
| `~/.config/opencode/plugins/agent-sounds/` | install.sh | companion code |
| `~/.config/opencode/sounds/` | install.sh | bundled clips |
| `~/.local/state/opencode/agent-state.json` | companion | widget state |
| `~/.config/omarchy/plugins/io.github.nikhill-666.opencode-agent-cues/` | `omarchy plugin add` | the widget |
| `$TMPDIR/opencode-agent-sounds/` | companion | event dedupe/claim files, pruned after 12 h |

No secrets, credentials, prompts or transcripts are stored in any of these.

## Safety and privacy

- No network access anywhere in the widget or companion.
- No package installation, sudo, or downloaded code at runtime.
- The companion subscribes only to OpenCode's public event stream and spawns
  local `paplay`/`pw-play`/`ffplay` and `omarchy-notification-send`.
- Config edits are backed up; uninstall removes the companion and its clips.

## Motion, theme and accessibility

- Idle is still; animations stop when `omarchy toggle animations` is off.
- Uses `qs.Commons` colors (`barForeground`, `urgent`, accent) so themes apply.
- No bounce or ease-in curves; the spinner is linear, the wait ping uses
  `EaseOut`.
- Tooltip text is `PlainText`; no untrusted markup reaches `AutoText`.
- **Pending:** verify the idle/waiting contrast on a light theme and with the
  animations-off setting.

## Internationalisation

- Ships `i18n/en.json` with whole strings and plural entries.
- The widget falls back to English for other languages.
- **Pending for store quality:** add translations, at least the Omarchy
  languages with active users.

## Testing matrix

| Check | State |
|---|---|
| X1 (current theme, bar) | verified |
| DELL-MODERN (bar, toggle, IPC, notifications) | verified |
| x1-carbon | widget installed earlier; voice-toggle build not yet pushed (host offline) |
| OpenCode 2.4.2 on all three | verified |
| Light theme / animations off | pending |
| Clean machine, fresh `opencode.json`/`cli.json` | pending |
| Companion missing (widget idle) | verified by design |
| Notification service restart | verified on DELL |

## Submission checklist

- [x] Manifest validates
- [x] Widget, popup, voice toggle, test
- [x] Bundled clips; no TTS at runtime
- [x] One-shot install, dry-run, backups
- [x] Uninstall path
- [x] State contract and stale handling
- [x] Local-only privacy statement
- [ ] Confirm clip licensing for redistribution
- [ ] Add translations
- [ ] Light-theme and animations-off visual pass
- [ ] Push the final build to x1-carbon
- [ ] Test on a clean Omarchy machine
- [ ] Final screenshots (states + menu) and a short demo
- [ ] Changelog and a tagged release
- [ ] Marketplace listing metadata (name, category, description, links)

## Release notes template

```
0.2.0
- Infinity thinking trace; breathing question/permission glyph
- Optional bundled voice with right-click toggle and test
- One-shot install script, uninstall, dry-run
- Works with OpenCode 2.x on Omarchy; no TTS needed to use voice
```
