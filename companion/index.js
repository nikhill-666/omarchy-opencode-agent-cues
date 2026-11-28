// agent-sounds — spoken attention cues and notifications for OpenCode
//
// Plays a randomly chosen clip from ~/.config/opencode/sounds/<category>/ and
// shows a desktop notification when the agent finishes, asks a question, wants
// permission, or fails.
//
// Both live here rather than in OpenCode's built-in attention system: that one
// decides "blurred" from terminal focus events, which can stay stale when the
// Quake console is hidden and nothing else has taken keyboard focus. Hyprland
// knows the real answer, so this plugin asks it directly.
//
// Clips are picked from a shuffled bag per category, so the same line never
// repeats until the whole category has been heard, and the order is different
// every time. Regenerate the clips with ./generate.sh next to this file.
import { execFile, spawn } from "node:child_process"
import { closeSync, existsSync, mkdirSync, openSync, readdirSync, readFileSync, renameSync, statSync, unlinkSync, writeFileSync } from "node:fs"
import { createHash } from "node:crypto"
import { homedir, tmpdir } from "node:os"
import { join } from "node:path"

const SOUND_ROOT = join(homedir(), ".config/opencode/sounds")
const VOICE_PREF = join(homedir(), ".config/opencode/agent-sounds.json")
const QUIET_FILE = join(homedir(), ".local/state/omarchy/notifications/quiet.json")
const OPEN_CONSOLE = join(homedir(), ".config/opencode/plugins/agent-sounds/open-console.sh")
const AUDIO_FILE = /\.(wav|mp3|ogg|flac|m4a)$/i

// The bar widget's right-click menu flips this; the notification still fires
// when voice is off.
function voicePreference() {
  try {
    const prefs = JSON.parse(readFileSync(VOICE_PREF, "utf8"))
    return {
      enabled: prefs.voice !== false,
      volume: typeof prefs.volume === "number" ? prefs.volume : null,
    }
  } catch {
    return { enabled: true, volume: null }
  }
}

// category -> shuffled files still to play
const bags = new Map()
// category -> the file played last, so a new bag never opens with a repeat
const lastPlayed = new Map()
// forms and permissions already announced (they can be re-emitted)
const seenForms = new Set()
const seenPermissions = new Set()
// sessions already announced for their current run
const announced = new Set()

function clip(text, length) {
  const value = String(text ?? "")
    .replace(/\s+/g, " ")
    .trim()
  return value.length > length ? `${value.slice(0, length - 1)}…` : value
}

function soundsIn(category) {
  try {
    return readdirSync(join(SOUND_ROOT, category))
      .filter((name) => AUDIO_FILE.test(name))
      .sort()
  } catch {
    return []
  }
}

function pick(category) {
  const files = soundsIn(category)
  if (files.length === 0) return null

  let bag = bags.get(category)
  if (!bag || bag.length === 0) {
    bag = files.slice()
    for (let i = bag.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1))
      ;[bag[i], bag[j]] = [bag[j], bag[i]]
    }
    // pop() takes from the end, so keep the previous clip off the end.
    const previous = lastPlayed.get(category)
    if (bag.length > 1 && bag[bag.length - 1] === previous) {
      ;[bag[bag.length - 1], bag[0]] = [bag[0], bag[bag.length - 1]]
    }
    bags.set(category, bag)
  }

  const file = bag.pop()
  lastPlayed.set(category, file)
  return join(SOUND_ROOT, category, file)
}

function announce({ title, body, urgency = "normal", glyph = "", sticky = false }) {
  const args = ["--app-name", "OpenCode", "-u", urgency]
  if (glyph) args.push("-g", glyph)
  if (sticky) args.push("--sticky")
  args.push(title, body, "--exec", OPEN_CONSOLE)
  const child = spawn("omarchy-notification-send", args, { detached: true, stdio: "ignore" })
  child.on("error", () => {})
  child.unref()
}

function play(file, volume) {
  const level = Math.max(0, Math.min(1, volume))
  const pulseVolume = String(Math.round(level * 65535))

  const player = spawn("paplay", [`--volume=${pulseVolume}`, file], {
    detached: true,
    stdio: "ignore",
  })
  player.on("error", () => {
    const pipewire = spawn("pw-play", [`--volume=${level.toFixed(2)}`, file], {
      detached: true,
      stdio: "ignore",
    })
    pipewire.on("error", () => {
      const ffplay = spawn(
        "ffplay",
        ["-nodisp", "-autoexit", "-loglevel", "quiet", "-volume", String(Math.round(level * 100)), file],
        { detached: true, stdio: "ignore" },
      )
      ffplay.on("error", () => {})
      ffplay.unref()
    })
    pipewire.unref()
  })
  player.unref()
}

function doNotDisturb() {
  try {
    return JSON.parse(readFileSync(QUIET_FILE, "utf8")).dnd === true
  } catch {
    return false
  }
}

// The server runs one plugin instance per open location, and every instance
// subscribes to the same server-wide event stream. Claim each event atomically
// so exactly one instance reacts to it, however many locations are open.
const CLAIM_DIR = join(tmpdir(), "opencode-agent-sounds")
function claim(event) {
  const key = event.id || `${event.type}:${event.created}:${JSON.stringify(event.data ?? {})}`
  try {
    mkdirSync(CLAIM_DIR, { recursive: true })
    const file = join(CLAIM_DIR, createHash("sha1").update(key).digest("hex"))
    closeSync(openSync(file, "wx"))
    return true
  } catch (error) {
    return error?.code !== "EEXIST"
  }
}

function pruneClaims() {
  const cutoff = Date.now() - 12 * 60 * 60 * 1000
  try {
    for (const name of readdirSync(CLAIM_DIR)) {
      const path = join(CLAIM_DIR, name)
      try {
        if (statSync(path).mtimeMs < cutoff) unlinkSync(path)
      } catch {}
    }
  } catch {}
}

function dismiss(summary) {
  if (!summary) return
  const child = spawn("omarchy-notification-dismiss", [summary], { detached: true, stdio: "ignore" })
  child.on("error", () => {})
  child.unref()
}

// Remember what a pending form's toast is called, so replying to it can take
// the sticky toast down again. It lives on disk because the event that answers
// the form may land on a different plugin instance.
function formNote(id) {
  return join(CLAIM_DIR, `form-${createHash("sha1").update(id).digest("hex")}`)
}

function rememberForm(id, summary) {
  try {
    mkdirSync(CLAIM_DIR, { recursive: true })
    writeFileSync(formNote(id), summary)
  } catch {}
}

function forgetForm(id) {
  try {
    const summary = readFileSync(formNote(id), "utf8")
    unlinkSync(formNote(id))
    dismiss(summary)
  } catch {}
}

// The OpenCode server does not always inherit HYPRLAND_INSTANCE_SIGNATURE
// (systemd user services on some machines lose it). hyprctl only needs the
// signature, and the live socket is enough to recover it.
function hyprlandAlive(pid) {
  try {
    if (readFileSync(`/proc/${pid}/comm`, "utf8").trim() === "Hyprland") return true
  } catch {}
  return false
}

// A session directory is live when the Hyprland PID in its lock file still
// exists. Stale directories with dead sockets linger after a compositor
// restart, and hyprctl silently fails against them.
function liveSignature(root) {
  let newest = null
  let entries
  try {
    entries = readdirSync(root)
  } catch {
    return null
  }
  for (const name of entries) {
    const dir = join(root, name)
    if (!existsSync(join(dir, ".socket.sock"))) continue
    let pid = 0
    try {
      pid = Number.parseInt(readFileSync(join(dir, "hyprland.lock"), "utf8"), 10)
    } catch {}
    if (pid > 0 && hyprlandAlive(pid)) return name
    try {
      const mtime = statSync(dir).mtimeMs
      if (!newest || mtime > newest.mtime) newest = { name, mtime }
    } catch {}
  }
  return newest?.name || null
}

function hyprlandEnv() {
  if (process.env.HYPRLAND_INSTANCE_SIGNATURE) return process.env
  const roots = [
    process.env.XDG_RUNTIME_DIR ? join(process.env.XDG_RUNTIME_DIR, "hypr") : null,
    "/tmp/hypr",
  ].filter(Boolean)
  for (const root of roots) {
    const signature = liveSignature(root)
    if (signature) return { ...process.env, HYPRLAND_INSTANCE_SIGNATURE: signature }
  }
  return process.env
}

const HYPR_ENV = hyprlandEnv()

// True when the agent console (or any OpenCode TUI) is focused and showing the
// given session, in which case the user is already looking at the question or
// result. A focused console showing a different session still gets the cue.
//
// Hyprland keeps a hidden Quake console as the "active window" after the
// special workspace is put away, so focus alone is not enough: the window's
// workspace must also be visible on a monitor.
function tuiFocused(session) {
  return new Promise((resolve) => {
    execFile("hyprctl", ["-j", "activewindow"], { env: HYPR_ENV, timeout: 800 }, (error, stdout) => {
      if (error) return resolve(false) // no Hyprland: keep the cue
      let window
      try {
        window = JSON.parse(stdout)
      } catch {
        return resolve(false)
      }
      const klass = String(window.class || "")
      const title = String(window.title || "")
      const isTui = klass === "org.omarchy.agent" || title.startsWith("OC | ")
      if (!isTui) return resolve(false)

      execFile("hyprctl", ["-j", "monitors"], { env: HYPR_ENV, timeout: 800 }, (monitorError, monitorOut) => {
        if (monitorError) return resolve(false)
        let visible
        try {
          visible = new Set()
          for (const monitor of JSON.parse(monitorOut)) {
            if (monitor.activeWorkspace?.name) visible.add(monitor.activeWorkspace.name)
            if (monitor.specialWorkspace?.name) visible.add(monitor.specialWorkspace.name)
          }
        } catch {
          return resolve(false)
        }
        const workspace = window.workspace?.name
        if (!workspace || !visible.has(workspace)) return resolve(false)

        if (!session?.title) return resolve(true)
        const needle = session.title.trim().slice(0, 18)
        resolve(needle.length > 0 ? title.includes(needle) : true)
      })
    })
  })
}

// The bar widget reads this file. Every plugin instance in the server process
// shares one map (globalThis), because the server loads the plugin once per
// open location and each event is only handled by one of them.
const STATE_DIR = join(process.env.XDG_STATE_HOME || join(homedir(), ".local/state"), "opencode")
const STATE_FILE = join(STATE_DIR, "agent-state.json")
const AGENT_STATE = (globalThis.__nikAgentState ??= { sessions: new Map(), timer: null })

function writeAgentState() {
  const sessions = [...AGENT_STATE.sessions.values()]
  const waiting = sessions.filter((entry) => entry.state === "waiting")
  const working = sessions.filter((entry) => entry.state === "working")
  let state = "idle"
  let kind = null
  if (waiting.length > 0) {
    state = "waiting"
    kind = waiting.some((entry) => entry.kind === "permission") ? "permission" : "question"
  } else if (working.length > 0) {
    state = "working"
  }

  const payload = {
    version: 1,
    updated: Date.now(),
    state,
    kind,
    counts: { working: working.length, waiting: waiting.length },
    sessions: sessions.map((entry) => ({
      id: entry.id,
      state: entry.state,
      kind: entry.kind || null,
      since: entry.since,
    })),
  }

  try {
    mkdirSync(STATE_DIR, { recursive: true })
    const temporary = `${STATE_FILE}.tmp`
    writeFileSync(temporary, JSON.stringify(payload))
    renameSync(temporary, STATE_FILE)
  } catch {}

  // A heartbeat while a run is live lets the widget tell a crashed server from
  // a long think.
  if (sessions.length > 0 && !AGENT_STATE.timer) {
    AGENT_STATE.timer = setInterval(writeAgentState, 10000)
    AGENT_STATE.timer.unref?.()
  } else if (sessions.length === 0 && AGENT_STATE.timer) {
    clearInterval(AGENT_STATE.timer)
    AGENT_STATE.timer = null
  }
}

function setSessionState(id, patch) {
  if (!id) return
  const previous = AGENT_STATE.sessions.get(id)
  const entry = previous || { id, since: Date.now() }
  const changed = !previous || previous.state !== patch.state || previous.kind !== patch.kind
  Object.assign(entry, patch)
  if (changed) entry.since = Date.now()
  AGENT_STATE.sessions.set(id, entry)
  writeAgentState()
}

function clearSessionState(id) {
  if (id && AGENT_STATE.sessions.delete(id)) writeAgentState()
}

function releaseWaiting(id) {
  const entry = AGENT_STATE.sessions.get(id)
  if (!entry) return
  if (entry.wasRunning) setSessionState(id, { state: "working", kind: null, wasRunning: false })
  else clearSessionState(id)
}

export default {
  id: "nik.agent-sounds",
  async setup(ctx) {
    const volume = typeof ctx.options?.volume === "number" ? ctx.options.volume : 0.9
    const controller = new AbortController()
    pruneClaims()
    writeAgentState()

    async function cue(category, session, describe) {
      if (doNotDisturb()) return
      if (controller.signal.aborted) return
      // Subagent chatter is not worth a spoken line; wait for the parent.
      if (session?.parentID) return
      if (await tuiFocused(session)) return
      if (controller.signal.aborted) return
      const detail = describe(session)
      if (detail) announce(detail)
      const prefs = voicePreference()
      if (prefs.enabled) {
        const file = pick(category)
        if (file) play(file, prefs.volume ?? volume)
      }
    }

    const types = [
      "form.created",
      "form.replied",
      "form.cancelled",
      "permission.asked",
      "permission.replied",
      "session.deleted",
      "session.archived",
      "session.execution.started",
      "session.execution.succeeded",
      "session.execution.failed",
      "session.execution.interrupted",
    ]

    void (async () => {
      for await (const event of ctx.event.subscribe({ types, signal: controller.signal })) {
        if (!claim(event)) continue

        const form = event.data?.form
        const sessionID = form?.sessionID || event.data?.sessionID
        let session = null
        if (sessionID) {
          try {
            session = await ctx.session.get({ sessionID })
          } catch {}
        }

        switch (event.type) {
          case "form.created": {
            if (!form || seenForms.has(form.id)) break
            seenForms.add(form.id)
            const title = clip(form.title, 90) || "Input needed"
            rememberForm(form.id, title)
            setSessionState(form.sessionID, {
              state: "waiting",
              kind: "question",
              wasRunning: AGENT_STATE.sessions.get(form.sessionID)?.state === "working",
            })
            await cue("question", session, () => ({
              title,
              body: session?.title ? `Waiting for your answer · ${clip(session.title, 70)}` : "Waiting for your answer",
              urgency: "critical",
              sticky: true,
            }))
            break
          }
          case "form.replied":
          case "form.cancelled":
            if (event.data?.id) {
              seenForms.delete(event.data.id)
              forgetForm(event.data.id)
            }
            releaseWaiting(sessionID)
            break
          case "permission.asked": {
            if (!event.data?.id || seenPermissions.has(event.data.id)) break
            seenPermissions.add(event.data.id)
            const detail = [event.data.action, event.data.resources?.[0]].filter(Boolean).join(": ")
            setSessionState(sessionID, {
              state: "waiting",
              kind: "permission",
              wasRunning: AGENT_STATE.sessions.get(sessionID)?.state === "working",
            })
            await cue("permission", session, () => ({
              title: "Permission needed",
              body: clip(detail, 120) || "Waiting for approval",
              urgency: "critical",
              sticky: true,
            }))
            break
          }
          case "permission.replied":
            if (event.data?.requestID) {
              seenPermissions.delete(event.data.requestID)
              dismiss("Permission needed")
            }
            releaseWaiting(sessionID)
            break
          case "session.execution.started":
            if (sessionID) announced.delete(sessionID)
            if (sessionID && !session?.parentID) {
              setSessionState(sessionID, { state: "working", kind: null, wasRunning: false })
            }
            break
          case "session.execution.succeeded":
          case "session.execution.failed": {
            if (!sessionID || announced.has(sessionID)) break
            announced.add(sessionID)
            if (!session?.parentID) clearSessionState(sessionID)
            if (event.type === "session.execution.failed") {
              const message = event.data?.error?.message
              await cue("error", session, () => ({
                title: clip(session?.title, 90) || "OpenCode",
                body: clip(message, 180) || "Session failed",
                urgency: "critical",
              }))
            } else {
              await cue("done", session, () => ({
                title: clip(session?.title, 90) || "OpenCode",
                body: "Session done",
              }))
            }
            break
          }
          case "session.execution.interrupted":
            if (sessionID && !session?.parentID) clearSessionState(sessionID)
            break
          case "session.deleted":
          case "session.archived":
            clearSessionState(sessionID)
            break
        }
      }
    })().catch(() => {})

    return () => controller.abort()
  },
}
