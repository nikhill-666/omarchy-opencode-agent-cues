import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The OpenCode agent's live state, as a moving mark on the bar.
//
//   idle     calm ring with a centre dot, no motion
//   working  a comet orbiting the ring while a run thinks
//   waiting  an urgent ring with a ping and ? (question) or ! (permission)
//
// The state comes from ~/.local/state/opencode/agent-state.json, written by the
// agent-sounds OpenCode plugin. A stale file (server gone) reads as idle.
BarWidget {
  id: root
  moduleName: "io.github.nikhill-666.opencode-agent-cues"

  readonly property string voicePath: Quickshell.env("HOME") + "/.config/opencode/agent-sounds.json"
  property bool voiceOn: true
  property bool popupOpen: false

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/opencode/agent-state.json"
  readonly property bool motion: Style.duration(1000) > 0

  property string mode: "idle"
  property string kind: ""
  property int workingCount: 0
  property int waitingCount: 0
  property real updated: 0
  property bool stale: false

  readonly property string displayMode: root.stale ? "idle" : root.mode
  readonly property color idleColor: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color workingColor: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color waitingColor: root.bar ? root.bar.urgent : Commons.Color.urgent

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onModeChanged: art.revision++
  onStaleChanged: art.revision++
  onKindChanged: art.revision++
  onIdleColorChanged: art.revision++
  onWorkingColorChanged: art.revision++
  onWaitingColorChanged: art.revision++

  function apply(text) {
    try {
      var data = JSON.parse(String(text || ""))
      var next = String((data && data.state) || "idle")
      if (["idle", "working", "waiting"].indexOf(next) < 0) next = "idle"
      root.mode = next
      root.kind = String((data && data.kind) || "")
      var counts = (data && data.counts) || {}
      root.workingCount = Math.max(0, Number(counts.working) || 0)
      root.waitingCount = Math.max(0, Number(counts.waiting) || 0)
      root.updated = Number((data && data.updated) || 0)
      root.stale = false
    } catch (e) {
      root.reset()
    }
  }

  function reset() {
    root.mode = "idle"
    root.kind = ""
    root.workingCount = 0
    root.waitingCount = 0
    root.stale = false
  }

  function checkStale() {
    if (root.mode === "idle" || root.updated <= 0) {
      root.stale = false
      return
    }
    root.stale = Date.now() - root.updated > 45000
  }

  function close() {
    root.popupOpen = false
  }

  function applyVoice(raw) {
    var prefs = null
    try { prefs = JSON.parse(String(raw || "")) } catch (e) { prefs = null }
    root.voiceOn = !prefs || prefs.voice !== false
  }

  function setVoice(enabled) {
    root.voiceOn = enabled
    var prefs = null
    try { prefs = JSON.parse(String(voiceFile.text() || "")) } catch (e) { prefs = null }
    if (!prefs || typeof prefs !== "object" || Array.isArray(prefs)) prefs = ({})
    prefs.voice = enabled
    try { voiceFile.setText(JSON.stringify(prefs)) }
    catch (e) { console.log("opencode-agent-cues: voice prefs save failed: " + e) }
  }

  function testVoice() {
    if (root.bar) root.bar.run(Quickshell.env("HOME") + "/.config/opencode/plugins/agent-sounds/test-sound.sh")
  }

  function tooltip() {
    if (root.displayMode === "waiting") {
      var waiting = Math.max(1, root.waitingCount)
      return strings.tn(root.kind === "permission" ? "permission" : "question", waiting).arg(waiting)
    }
    if (root.displayMode === "working") {
      var working = Math.max(1, root.workingCount)
      return strings.tn("working", working).arg(working)
    }
    return strings.t("idle")
  }

  function infinityCurve(w, h) {
    var cx = w / 2
    var cy = h / 2
    var ax = (w - 4) / 2
    var ay = (h - 5.5) / 2
    var steps = 160
    var points = []
    var cumulative = [0]
    var total = 0
    for (var i = 0; i <= steps; i++) {
      var t = i / steps * Math.PI * 2
      var point = { x: cx + Math.cos(t) * ax, y: cy + Math.sin(2 * t) * ay }
      points.push(point)
      if (i > 0) {
        var dx = point.x - points[i - 1].x
        var dy = point.y - points[i - 1].y
        total += Math.sqrt(dx * dx + dy * dy)
        cumulative.push(total)
      }
    }
    return { points: points, cumulative: cumulative, total: total }
  }

  function pointOnCurve(curve, distance) {
    var total = curve.total
    var d = ((distance % total) + total) % total
    var lo = 0
    var hi = curve.cumulative.length - 1
    while (lo < hi - 1) {
      var mid = (lo + hi) >> 1
      if (curve.cumulative[mid] <= d) lo = mid
      else hi = mid
    }
    var span = curve.cumulative[hi] - curve.cumulative[lo]
    var f = span > 0 ? (d - curve.cumulative[lo]) / span : 0
    return {
      x: curve.points[lo].x + (curve.points[hi].x - curve.points[lo].x) * f,
      y: curve.points[lo].y + (curve.points[hi].y - curve.points[lo].y) * f
    }
  }

  function strokeRange(ctx, curve, from, to) {
    var span = to - from
    if (span <= 0) span += curve.total
    if (span > curve.total) span = curve.total
    ctx.beginPath()
    var start = root.pointOnCurve(curve, from)
    ctx.moveTo(start.x, start.y)
    var steps = Math.max(6, Math.ceil(span / curve.total * 80))
    for (var i = 1; i <= steps; i++) {
      var point = root.pointOnCurve(curve, from + span * i / steps)
      ctx.lineTo(point.x, point.y)
    }
    ctx.stroke()
  }

  function paint(target) {
    var ctx = target.getContext("2d")
    ctx.reset()

    var w = target.width
    var h = target.height
    var cx = w / 2
    var cy = h / 2
    var weight = Math.max(1, Math.round(w / 11))
    ctx.lineCap = "round"
    ctx.lineWidth = weight

    if (root.displayMode === "waiting") {
      var radius = Math.min(w, h) / 2 - 2.5
      var ping = radius + art.pulse * 2.5

      ctx.strokeStyle = Commons.Util.alpha(root.waitingColor, 0.55 * (1 - art.pulse))
      ctx.beginPath()
      ctx.arc(cx, cy, ping, 0, Math.PI * 2)
      ctx.stroke()

      ctx.strokeStyle = root.waitingColor
      ctx.beginPath()
      ctx.arc(cx, cy, radius, 0, Math.PI * 2)
      ctx.stroke()
      return
    }

    if (root.displayMode === "working") {
      var curve = root.infinityCurve(w, h)
      var distance = art.phase / (Math.PI * 2) * curve.total
      var head = curve.total * 0.2
      var tail = curve.total * 0.16

      ctx.strokeStyle = Commons.Util.alpha(root.workingColor, 0.22)
      ctx.beginPath()
      ctx.moveTo(curve.points[0].x, curve.points[0].y)
      for (var i = 1; i < curve.points.length; i++) {
        ctx.lineTo(curve.points[i].x, curve.points[i].y)
      }
      ctx.stroke()

      ctx.strokeStyle = Commons.Util.alpha(root.workingColor, 0.34)
      root.strokeRange(ctx, curve, distance - tail, distance)

      ctx.strokeStyle = Commons.Util.alpha(root.workingColor, 0.95)
      root.strokeRange(ctx, curve, distance, distance + head)

      var nose = root.pointOnCurve(curve, distance)
      ctx.fillStyle = root.workingColor
      ctx.beginPath()
      ctx.arc(nose.x, nose.y, Math.max(1, w / 14), 0, Math.PI * 2)
      ctx.fill()
      return
    }

    var idle = Math.min(w, h) / 2 - 3
    ctx.strokeStyle = Commons.Util.alpha(root.idleColor, 0.42)
    ctx.beginPath()
    ctx.arc(cx, cy, idle, 0, Math.PI * 2)
    ctx.stroke()

    ctx.fillStyle = Commons.Util.alpha(root.idleColor, 0.6)
    ctx.beginPath()
    ctx.arc(cx, cy, Math.max(1.2, w / 12), 0, Math.PI * 2)
    ctx.fill()
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onLoaded: root.apply(text())
    onFileChanged: reload()
    onLoadFailed: root.reset()
  }

  FileView {
    id: voiceFile
    path: root.voicePath
    atomicWrites: true
    blockLoading: true
    printErrors: false
    onLoaded: root.applyVoice(String(text() || ""))
    onFileChanged: reload()
    onLoadFailed: root.voiceOn = true
  }

  IpcHandler {
    target: "nik.agent"

    function toggleMenu(): void { root.popupOpen = !root.popupOpen }
    function voice(enable: string): void { root.setVoice(String(enable) !== "false") }
    function toggleVoice(): void { root.setVoice(!root.voiceOn) }
    function test(): void { root.testVoice() }
  }

  Timer {
    id: staleTimer
    interval: 5000
    repeat: true
    running: root.mode !== "idle"
    onTriggered: root.checkStale()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : Style.space(24)
    fixedHeight: root.vertical ? Style.space(14) : -1
    tooltipText: root.tooltip()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
        return
      }
      if (mouseButton !== Qt.LeftButton) return
      if (root.bar) root.bar.run(Quickshell.env("HOME") + "/.config/opencode/plugins/agent-sounds/open-console.sh")
    }

    Item {
      id: art
      anchors.centerIn: parent
      width: Style.bar.iconCanvas + 4
      height: Style.bar.iconCanvas

      property real phase: 0
      property real pulse: 0
      property int revision: 0

      onPhaseChanged: canvas.requestPaint()
      onPulseChanged: canvas.requestPaint()
      onRevisionChanged: canvas.requestPaint()

      NumberAnimation on phase {
        running: root.displayMode === "working" && root.motion
        from: 0
        to: Math.PI * 2
        duration: Style.duration(2400)
        loops: Animation.Infinite
        easing.type: Easing.Linear
      }

      SequentialAnimation on pulse {
        running: root.displayMode === "waiting" && root.motion
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: Style.duration(900); easing.type: Easing.OutCubic }
        NumberAnimation { from: 1; to: 0; duration: Style.duration(900); easing.type: Easing.OutCubic }
      }

      Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: root.paint(canvas)
      }

      Text {
        anchors.centerIn: parent
        visible: root.displayMode === "waiting"
        text: root.kind === "permission" ? "!" : "?"
        textFormat: Text.PlainText
        color: root.waitingColor
        font.family: Style.font.family
        font.pixelSize: Math.round(Style.bar.iconCanvas * 0.56)
        font.bold: true
        // The glyph itself breathes with the ring, so the cue reads as
        // "waiting for you" rather than a static badge.
        scale: root.motion ? 0.88 + art.pulse * 0.24 : 1
        opacity: root.motion ? 0.75 + art.pulse * 0.25 : 1
        transform: Translate {
          y: root.motion ? -art.pulse * 1.6 : 0
        }
      }
    }
  }

  PopupCard {
    id: menuCard
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    triggerMode: "click"
    contentWidth: menuCard.fittedContentWidth(Style.space(250))
    contentHeight: menuCard.fittedContentHeight(cues.implicitHeight + Style.space(4))

    Column {
      id: cues
      width: parent.width
      spacing: Style.space(2)

      Text {
        width: parent.width
        text: "AGENT CUES"
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.5
      }

      Rectangle {
        width: parent.width
        height: Style.space(32)
        radius: Style.space(4)
        color: voiceRow.containsMouse ? Commons.Util.alpha(Commons.Color.popups.text, 0.08) : "transparent"

        Text {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: "Voice cues"
          textFormat: Text.PlainText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Text {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: root.voiceOn ? "ON" : "OFF"
          textFormat: Text.PlainText
          color: root.voiceOn ? Commons.Color.accent : Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        MouseArea {
          id: voiceRow
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.setVoice(!root.voiceOn)
        }
      }

      Text {
        width: parent.width
        text: "Notifications stay on when voice is off."
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Rectangle {
        width: parent.width
        height: Style.space(32)
        radius: Style.space(4)
        color: testRow.containsMouse ? Commons.Util.alpha(Commons.Color.popups.text, 0.08) : "transparent"

        Text {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: "Test voice"
          textFormat: Text.PlainText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Text {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: "\u25B6"
          textFormat: Text.PlainText
          color: root.voiceOn ? Commons.Color.popups.text : Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        MouseArea {
          id: testRow
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.testVoice()
        }
      }
    }
  }

}
