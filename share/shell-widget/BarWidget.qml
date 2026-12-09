import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Interaction.js" as Ix

BarWidget {
  id: root
  moduleName: "omagami.widget"

  property bool panelOpen: false
  readonly property bool isOpen: panelOpen
  readonly property bool opened: panelOpen
  property string fixedEdge: "center"
  property bool underFullscreen: false
  readonly property bool acceptsUnderFullscreen: true
  onUnderFullscreenChanged: { if (underFullscreen && panelOpen) close() }
  readonly property Item openPanelIndicatorItem: origamiButton
  property bool popoutSwitchClosing: false
  property real rotPhase: 0.32
  property real colorPhase: 0.08
  property real sheenPhase: 0.22
  property real spinBoost: 0.0
  property real flashBoost: 0.0
  property bool omagamiWasActive: false

  FrameAnimation {
    id: prismFrameAnim
    running: root.visible && root.drawsMark && Style.duration(1) > 0
    onTriggered: {
      var dt = Math.min(frameTime, 0.05)
      var baseSpeed = root.panelOpen ? 0.72 : 0.44
      var omega = baseSpeed + root.spinBoost
      root.rotPhase = (root.rotPhase + omega * dt) % (Math.PI * 2.0)
      root.colorPhase = (root.colorPhase + (0.12 + root.spinBoost * 0.06) * dt) % 1.0
      root.sheenPhase = (root.sheenPhase + (0.24 + root.spinBoost * 0.12) * dt) % 1.0
      if (root.spinBoost > 0.001)
        root.spinBoost *= Math.exp(-dt * 3.6)
      else
        root.spinBoost = 0.0
      if (root.flashBoost > 0.001)
        root.flashBoost *= Math.exp(-dt * 4.2)
      else
        root.flashBoost = 0.0
    }
  }

  function triggerFold() {
    if (Style.duration(1) <= 0)
      return
    root.spinBoost = Math.min(4.8, root.spinBoost + 3.0)
    root.flashBoost = Math.min(1.0, root.flashBoost + 0.85)
  }

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property color fg: bar ? bar.barForeground : Commons.Color.bar.text
  readonly property color accent: bar ? bar.urgent : Commons.Color.bar.active
  readonly property string monoFont: bar ? bar.fontFamily : Style.font.family
  // Which part of Omagami this instance draws. On the Omagami bar the mark
  // (omagami.bar) and the workspaces (the omarchy.workspaces slot) are two
  // bar elements, each moved on its own; "both" is the one-piece widget for
  // a bar that has no workspaces element of its own.
  property string part: "both"
  readonly property bool drawsMark: part !== "spaces"
  readonly property bool drawsSpaces: part !== "mark"

  readonly property int chipRadius: Math.min(Style.space(4), Style.cornerRadius)

  readonly property var hyprMonitor: {
    var win = root.QsWindow ? root.QsWindow.window : null
    var scr = win ? win.screen : null
    return scr ? Hyprland.monitorFor(scr) : Hyprland.focusedMonitor
  }
  readonly property string screenName: {
    var win = root.QsWindow ? root.QsWindow.window : null
    if (win && win.screen && win.screen.name) return String(win.screen.name)
    return hyprMonitor ? String(hyprMonitor.name || "") : ""
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // The Width slider's live value, read by the bar as it would follow a
  // drag on its own edge; shell.json is written once, on release.
  FileView {
    id: widthPreviewOut
    path: root.stateHome + "/omagami/bar-preview.json"
    atomicWrites: false
    printErrors: false
  }
  function previewWidth(percent) {
    var names = []
    if (percent >= 0) {
      if (root.allBarsMatch)
        for (var i = 0; i < Quickshell.screens.length; i++) names.push(String(Quickshell.screens[i].name || ""))
      else if (screenName) names.push(screenName)
    }
    widthPreviewOut.setText(JSON.stringify({ percent: percent >= 0 ? Math.round(percent) : -1, monitors: names }))
  }

  // Observe Station's workspace map & config when present so Omagami's bar strip
  // cooperates seamlessly with Station's synchronized stations without conflict.
  WatchedFile {
    id: stationMapFile
    path: root.stateHome + "/omarchy/station/workspace-map.json"
  }
  WatchedFile {
    id: stationConfigFile
    path: root.configHome + "/omarchy/station/config.json"
  }
  WatchedFile {
    id: shellConfigFile
    path: root.configHome + "/omarchy/shell.json"
  }
  WatchedFile {
    id: monitorWorkspacesFile
    path: root.stateHome + "/omarchy/monitors/workspaces"
  }

  function safeJson(raw) {
    try {
      var parsed = JSON.parse(String(raw || ""))
      return parsed && typeof parsed === "object" ? parsed : null
    } catch (e) {
      return null
    }
  }

  readonly property var shellConfigDoc: safeJson(shellConfigFile.text)
  readonly property string activeBarOwner: {
    var b = shellConfigDoc && shellConfigDoc.bar ? shellConfigDoc.bar : null
    return b && typeof b.id === "string" ? b.id : ""
  }
  readonly property bool isOmagamiBarActive: activeBarOwner === "omagami.bar"
  readonly property bool isIslandActive: isOmagamiBarActive
    && !!(shellConfigDoc && shellConfigDoc.bar && shellConfigDoc.bar.variant === "island")
  readonly property string barModeKey: isIslandActive ? "island" : (isOmagamiBarActive ? "omagami" : "default")
  readonly property bool showWorkspacePills: !root.inTraySection && root.isOmagamiBarActive
  readonly property var monitorBlocks: {
    var map = ({})
    var lines = String(monitorWorkspacesFile.text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 2 && fields[1] !== "") {
        var blk = parseInt(fields[0], 10)
        if (!isNaN(blk) && blk >= 0) map[fields[1]] = blk
      }
    }
    return map
  }
  readonly property int workspaceSlots: 10
  readonly property int monitorBlock: {
    if (screenName && monitorBlocks[screenName] !== undefined) return monitorBlocks[screenName]
    return activeWorkspaceId > 0 ? Math.floor((activeWorkspaceId - 1) / workspaceSlots) : 0
  }

  readonly property var stationMap: {
    if (activeBarOwner !== "yakumy.station") return null
    var doc = safeJson(stationMapFile.text)
    if (!doc || doc.pending || doc.preview) return null
    var mapping = doc.mapping
    return mapping && Array.isArray(mapping.outputs) && mapping.outputs.length > 0 ? mapping : null
  }
  readonly property var stationConfig: safeJson(stationConfigFile.text)
  readonly property bool stationInstalled: stationConfig !== null
  readonly property bool stationSyncMode: activeBarOwner === "yakumy.station" && !!stationMap
    && (stationMap.mode === undefined || stationMap.mode === "station")
  readonly property int stationCount: {
    var count = stationConfig && Number(stationConfig.stationCount) > 0 ? Math.round(Number(stationConfig.stationCount)) : 3
    return Math.max(1, Math.min(10, count))
  }

  function normalizedMonitorRow(name) {
    var cfg = shellConfigDoc
    var b = cfg && cfg.bar ? cfg.bar : {}
    var mons = b.monitors && typeof b.monitors === "object" ? b.monitors : {}
    var row = name && mons[name] ? mons[name] : {}
    var hostBg = String(b.background || "opaque")
    var fallbackBg = (hostBg === "clear" || hostBg === "none" || hostBg === "transparent")
      ? "transparent" : ((hostBg === "glassy" || hostBg === "blur") ? "blur" : "solid")
    return {
      enabled: row.enabled !== false,
      position: ["top", "bottom", "left", "right"].indexOf(row.position) !== -1
        ? row.position : (["top", "bottom", "left", "right"].indexOf(b.position) !== -1 ? b.position : "top"),
      background: ["solid", "blur", "transparent"].indexOf(row.background) !== -1 ? row.background : fallbackBg,
      style: ["default", "pill"].indexOf(row.style) !== -1 ? row.style : "default",
      width: Number(row.width) >= 15 ? Math.min(100, Math.round(Number(row.width))) : 100,
      islandWidth: Number(row.islandWidth) > 0 ? Math.min(100, Math.round(Number(row.islandWidth))) : 0,
      height: Number(row.height) > 0 ? Math.round(Number(row.height)) : 0
    }
  }

  readonly property var currentMonitorBar: normalizedMonitorRow(screenName)

  readonly property bool allBarsMatch: {
    if (Quickshell.screens.length <= 1) return true
    var ref = normalizedMonitorRow(Quickshell.screens[0].name)
    for (var i = 1; i < Quickshell.screens.length; i++) {
      var cur = normalizedMonitorRow(Quickshell.screens[i].name)
      if (cur.enabled !== ref.enabled || cur.position !== ref.position
          || cur.background !== ref.background || cur.style !== ref.style
          || cur.width !== ref.width || cur.height !== ref.height)
        return false
    }
    return true
  }

  readonly property int activeWorkspaceId: {
    if (hyprMonitor && hyprMonitor.activeWorkspace)
      return Number(hyprMonitor.activeWorkspace.id) || 0
    return Hyprland.focusedWorkspace ? (Number(Hyprland.focusedWorkspace.id) || 0) : 0
  }

  readonly property int activeStationIndex: {
    if (!stationSyncMode || !stationMap || activeWorkspaceId <= 0) return 0
    var outputs = stationMap.outputs || []
    if (!outputs.length) return 0
    var lane = outputs.indexOf(screenName)
    if (lane < 0) return Math.floor((activeWorkspaceId - 1) / outputs.length) + 1
    if ((activeWorkspaceId - 1) % outputs.length === lane)
      return Math.floor((activeWorkspaceId - 1) / outputs.length) + 1
    return 0
  }

  // Build workspace / station pill list for this monitor.
  readonly property var pillItems: {
    if (!root.showWorkspacePills)
      return []
    var list = []
    if (stationSyncMode && stationMap) {
      var maxStation = stationCount
      var wsList = Hyprland.workspaces ? Hyprland.workspaces.values : []
      var outputs = stationMap.outputs || []
      var lane = outputs.indexOf(screenName)
      var occupied = ({})
      for (var i = 0; i < wsList.length; i++) {
        var ws = wsList[i]
        if (!ws || Number(ws.id) <= 0) continue
        var id = Number(ws.id)
        if (lane >= 0 && (id - 1) % outputs.length === lane) {
          var st = Math.floor((id - 1) / outputs.length) + 1
          occupied[st] = true
          if (st > maxStation && st <= 10) maxStation = st
        }
      }
      for (var s = 1; s <= maxStation; s++) {
        list.push({
          key: "station:" + s,
          kind: "station",
          target: s,
          label: "S" + s,
          active: s === activeStationIndex,
          occupied: !!occupied[s],
          tip: strings.t("omagami.station.tooltip").arg(s)
        })
      }
      return list
    }

    var allWs = Hyprland.workspaces ? Hyprland.workspaces.values : []
    var existingById = ({})
    var base = monitorBlock * workspaceSlots
    var ownIds = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    for (var j = 0; j < allWs.length; j++) {
      var w = allWs[j]
      if (!w || Number(w.id) <= 0) continue
      var wid = Number(w.id)
      existingById[wid] = w
      var blk = Math.floor((wid - 1) / workspaceSlots)
      if (blk === monitorBlock) {
        if (ownIds.indexOf(wid) === -1) ownIds.push(wid)
      } else if (screenName && w.monitor && String(w.monitor.name || "") === screenName) {
        guests.push(wid)
      }
    }
    ownIds.sort(function(a, b) { return a - b })
    guests.sort(function(a, b) { return a - b })

    for (var k = 0; k < ownIds.length; k++) {
      var ownId = ownIds[k]
      var slot = (ownId - 1) % workspaceSlots + 1
      list.push({
        key: "ws:" + ownId,
        kind: "workspace",
        ownBlock: true,
        slot: slot,
        target: ownId,
        label: String(slot),
        active: ownId === activeWorkspaceId,
        occupied: !!existingById[ownId],
        tip: strings.t("omagami.workspace.tooltip").arg(slot)
      })
    }
    for (var g = 0; g < guests.length; g++) {
      var guestId = guests[g]
      list.push({
        key: "ws:" + guestId,
        kind: "workspace",
        ownBlock: false,
        slot: 0,
        target: guestId,
        label: String(guestId),
        active: guestId === activeWorkspaceId,
        occupied: true,
        tip: strings.t("omagami.workspace.tooltip").arg(guestId)
      })
    }
    return list
  }

  readonly property var pillKeys: {
    var keys = []
    for (var i = 0; i < pillItems.length; i++) keys.push(pillItems[i].key)
    return keys
  }

  readonly property var pillByKey: {
    var map = ({})
    for (var i = 0; i < pillItems.length; i++) map[pillItems[i].key] = pillItems[i]
    return map
  }

  // Left-click toggles the app. It stays warm in the background once
  // started, so showing and hiding it is instant.
  // Installs the Omagami app from this plugin's own checkout, or updates it
  // after the plugin is updated (bin/install-app does nothing when it is
  // current). Waits a little so it never competes with the shell starting.
  readonly property string appInstaller: {
    var u = String(Qt.resolvedUrl("../../bin/install-app"))
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.slice(7)) : ""
  }
  Timer {
    interval: 8000
    running: !root.isOmagamiBarActive
    onTriggered: if (root.appInstaller)
      Quickshell.execDetached(["sh", "-c", '[ -x "$1" ] && exec "$1" --auto', "sh", root.appInstaller])
  }

  // Opens the app, or its installer in a terminal if it isn't installed yet.
  readonly property string toggleAppCommand: {
    var inst = appInstaller.replace(/'/g, "'\\''")
    return "PATH=\"$HOME/.local/bin:$PATH\"; if command -v omagami >/dev/null 2>&1; then exec omagami --toggle; "
      + "elif [ -x '" + inst + "' ]; then exec omarchy-launch-floating-terminal-with-presentation '" + inst + "'; fi"
  }

  function runDetached(cmd) {
    if (bar && typeof bar.run === "function") {
      bar.run(cmd)
    } else {
      Quickshell.execDetached(["sh", "-c", cmd])
    }
  }

  function activatePill(item) {
    if (!item) return
    if (item.kind === "station" && stationMap && Array.isArray(stationMap.outputs) && stationMap.outputs.length > 0) {
      var outputs = stationMap.outputs
      var s = Number(item.target)
      var safeMonitorRe = /^[A-Za-z0-9._-]+$/
      var focused = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : screenName
      var cmds = []
      if (Number.isInteger(s) && s >= 1) {
        for (var i = 0; i < outputs.length; i++) {
          var out = String(outputs[i] || "")
          if (!safeMonitorRe.test(out)) continue
          var wsId = (s - 1) * outputs.length + i + 1
          cmds.push("dispatch focusmonitor " + out)
          cmds.push("dispatch workspace " + wsId)
        }
        if (safeMonitorRe.test(focused)) cmds.push("dispatch focusmonitor " + focused)
      }
      if (cmds.length > 0) {
        Quickshell.execDetached(["hyprctl", "--batch", cmds.join(" ; ")])
        return
      }
    }
    if (item.ownBlock && item.slot > 0 && screenName) {
      Hyprland.dispatch("o.workspaces.focus(" + item.slot + ", \"" + screenName + "\")")
    } else {
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + String(item.target) + "\" })")
    }
  }

  function hostBackground(bg) {
    if (bg === "transparent") return "none"
    if (bg === "blur") return "glassy"
    return "opaque"
  }

  function switchBarMode(mode) {
    var target = mode === "default" ? "default" : (mode === "island" ? "island" : "omagami")
    root.close()
    // The Island swaps its own widget layout in and out; the app does that.
    if (target === "island" || root.isIslandActive) {
      Quickshell.execDetached(["omagami", "--bar-mode", target])
      return
    }

    var mutated = false
    if (bar && bar.shell && typeof bar.shell.mutateShellConfig === "function") {
      mutated = bar.shell.mutateShellConfig(function(config) {
        if (!config.bar || typeof config.bar !== "object") config.bar = {}
        var hadLayout = !!(config.bar.layout && typeof config.bar.layout === "object"
          && Object.keys(config.bar.layout).length > 0)

        function entryIdOf(entry) {
          if (typeof entry === "string") return entry
          return entry && typeof entry === "object" && entry.id !== undefined ? String(entry.id) : ""
        }

        if (target === "default") {
          config.bar.id = "omarchy.bar"
          if (!hadLayout) {
            config.bar.layout = { tray: [{ id: "omagami.widget" }] }
            return
          }
          var mainSections = ["left", "centerBegin", "center", "centerEnd", "right"]
          var hasWorkspaces = false
          var hasTrayWidget = false
          for (var m = 0; m < mainSections.length; m++) {
            var sec = mainSections[m]
            if (!Array.isArray(config.bar.layout[sec])) config.bar.layout[sec] = []
            config.bar.layout[sec] = config.bar.layout[sec].filter(function(e) {
              var id = entryIdOf(e)
              if (id === "omarchy.workspaces" || id === "workspaces" || id.endsWith(".workspaces")) hasWorkspaces = true
              if (id === "omarchy.tray" || id === "tray" || id.endsWith(".tray")) hasTrayWidget = true
              return id !== "omagami.bar" && id !== "omagami.widget"
            })
          }
          if (hasTrayWidget) {
            var tray = Array.isArray(config.bar.layout.tray)
              ? config.bar.layout.tray.filter(function(e) { return entryIdOf(e) !== "omagami.bar" })
              : []
            var hasOmagamiInTray = tray.some(function(e) { return entryIdOf(e) === "omagami.widget" })
            if (!hasOmagamiInTray) tray.push({ id: "omagami.widget" })
            config.bar.layout.tray = tray
          } else {
            config.bar.layout.right.unshift({ id: "omagami.widget" })
          }
          if (!hasWorkspaces) {
            var left = config.bar.layout.left
            var firstId = left.length > 0 ? entryIdOf(left[0]) : ""
            var at = (firstId === "omarchy.menu" || firstId.endsWith(".menu")) ? 1 : 0
            left.splice(at, 0, { id: "omarchy.workspaces" })
          }
        } else {
          config.bar.id = "omagami.bar"
          if (!hadLayout) return
          var allSections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
          for (var s = 0; s < allSections.length; s++) {
            var secName = allSections[s]
            if (!Array.isArray(config.bar.layout[secName])) continue
            config.bar.layout[secName] = config.bar.layout[secName].filter(function(e) {
              var id = entryIdOf(e)
              return id !== "omagami.bar" && id !== "omagami.widget"
            })
          }
        }
      }) === true
    }

    if (!mutated) {
      Quickshell.execDetached(["omagami", "--bar-mode", target])
    }
  }

  function updateMonitorBar(key, value) {
    if (!screenName) return
    var applyAll = allBarsMatch
    if (bar && bar.shell && typeof bar.shell.mutateShellConfig === "function") {
      bar.shell.mutateShellConfig(function(config) {
        if (!config.bar || typeof config.bar !== "object") config.bar = {}
        config.bar.id = "omagami.bar"
        if (!config.bar.monitors || typeof config.bar.monitors !== "object") config.bar.monitors = {}
        var targets = []
        if (applyAll) {
          for (var i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i] && Quickshell.screens[i].name)
              targets.push(String(Quickshell.screens[i].name))
          }
        }
        if (targets.length === 0) targets = [screenName]
        for (var j = 0; j < targets.length; j++) {
          var name = targets[j]
          var baseRow = normalizedMonitorRow(name)
          var row = config.bar.monitors[name]
          if (!row || typeof row !== "object") row = {
            enabled: baseRow.enabled,
            position: baseRow.position,
            width: baseRow.width,
            height: baseRow.height,
            background: baseRow.background,
            style: baseRow.style,
            contentSize: 0
          }
          row[key] = value
          config.bar.monitors[name] = row
        }
        if (applyAll) {
          if (key === "position") config.bar.position = value
          else if (key === "background") config.bar.background = hostBackground(value)
        }
      })
    }
  }

  function syncAllMonitorBars() {
    if (!screenName) return
    if (bar && bar.shell && typeof bar.shell.mutateShellConfig === "function") {
      var src = currentMonitorBar
      bar.shell.mutateShellConfig(function(config) {
        if (!config.bar || typeof config.bar !== "object") config.bar = {}
        config.bar.id = "omagami.bar"
        config.bar.position = src.position
        config.bar.background = hostBackground(src.background)
        if (!config.bar.monitors || typeof config.bar.monitors !== "object") config.bar.monitors = {}
        for (var i = 0; i < Quickshell.screens.length; i++) {
          var name = Quickshell.screens[i] && Quickshell.screens[i].name ? String(Quickshell.screens[i].name) : ""
          if (!name) continue
          config.bar.monitors[name] = {
            enabled: true,
            position: src.position,
            width: src.width,
            height: src.height,
            background: src.background,
            style: src.style,
            contentSize: 0
          }
        }
      })
    }
  }

  function open() {
    if (panelOpen) return
    popoutSwitchClosing = false
    panelOpen = true
    triggerFold()
  }

  function close() {
    if (!panelOpen) return
    popoutSwitchClosing = false
    panelOpen = false
  }

  function closeForPopoutSwitch() {
    if (!panelOpen) return
    popoutSwitchClosing = true
    panelOpen = false
  }

  function toggle() {
    if (panelOpen) close()
    else open()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      var data = event && event.data !== undefined ? String(event.data) : ""
      if (name === "openwindow" && data.indexOf(",omagami,") !== -1) {
        root.omagamiWasActive = true
        root.triggerFold()
      } else if (name === "activewindow") {
        var nowOmagami = data.indexOf("omagami,") === 0
        if (nowOmagami && !root.omagamiWasActive)
          root.triggerFold()
        root.omagamiWasActive = nowOmagami
      }
    }
  }

  implicitWidth: root.vertical ? root.barSize : stripLayout.implicitWidth
  implicitHeight: root.vertical ? stripLayout.implicitHeight : root.barSize

  // Continuously rotating iridescent origami prism diamond emblem (side view) with rigid 3D facets & glossy reflection.
  Component {
    id: origamiIconComponent
    Item {
      id: origamiWrap
      readonly property int iconBox: Style.bar.iconCanvas
      implicitWidth: iconBox
      implicitHeight: iconBox
      width: iconBox
      height: iconBox

      readonly property color inkColor: root.fg
      readonly property real rot: root.rotPhase
      readonly property real colorShift: root.colorPhase
      readonly property real sheen: root.sheenPhase
      readonly property real flash: root.flashBoost
      readonly property bool active: root.panelOpen

      onInkColorChanged: origamiCanvas.requestPaint()
      onRotChanged: origamiCanvas.requestPaint()
      onActiveChanged: origamiCanvas.requestPaint()
      onWidthChanged: origamiCanvas.requestPaint()
      onHeightChanged: origamiCanvas.requestPaint()

      Canvas {
        id: origamiCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        Component.onCompleted: requestPaint()
        onAvailableChanged: if (available) requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          var s = Math.min(width, height) / 20.0
          var ink = origamiWrap.inkColor
          var step = Math.PI / 3.0
          var rot = ((origamiWrap.rot % step) + step) % step
          var tShift = origamiWrap.colorShift
          var sheen = origamiWrap.sheen
          var flash = origamiWrap.flash
          var liftScale = 1.0 + flash * 0.055

          var iridStops = [
            [174, 0.86, 0.72],
            [198, 0.90, 0.70],
            [228, 0.86, 0.68],
            [268, 0.84, 0.70],
            [318, 0.86, 0.72],
            [350, 0.84, 0.76],
            [38,  0.86, 0.74],
            [174, 0.86, 0.72]
          ]
          function iridColor(tVal, lightShift, alpha) {
            var t = ((tVal % 1.0) + 1.0) % 1.0
            var pos = t * (iridStops.length - 1)
            var idx = Math.floor(pos)
            var frac = pos - idx
            var a = iridStops[idx]
            var b = iridStops[idx + 1]
            var dh = b[0] - a[0]
            if (dh > 180) dh -= 360
            if (dh < -180) dh += 360
            var h = (((a[0] + dh * frac) % 360.0) + 360.0) % 360.0
            var sat = a[1] + (b[1] - a[1]) * frac
            var light = Math.max(0.28, Math.min(0.92, a[2] + (b[2] - a[2]) * frac + lightShift))
            return Qt.hsla(h / 360.0, sat, light, alpha)
          }

          function fillTri(x0, y0, x1, y1, x2, y2, tA, tB, lit, depth) {
            var grad = ctx.createLinearGradient(x0, y0, x2, y2)
            var shiftTop = (lit - 0.45) * 0.24 - depth * 0.16 + 0.05 + flash * 0.05
            var shiftBot = (lit - 0.45) * 0.20 - depth * 0.22 - 0.04
            var alpha = origamiWrap.active ? 0.98 : (0.90 + flash * 0.08)
            grad.addColorStop(0.0, iridColor(tA, shiftTop, alpha))
            grad.addColorStop(1.0, iridColor(tB, shiftBot, alpha))
            ctx.beginPath()
            ctx.moveTo(x0, y0)
            ctx.lineTo(x1, y1)
            ctx.lineTo(x2, y2)
            ctx.closePath()
            ctx.fillStyle = grad
            ctx.fill()
          }

          ctx.save()
          ctx.translate(width * 0.5, height * 0.5)
          ctx.scale(s * liftScale, s * liftScale)
          ctx.translate(-10.0, -10.0)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"

          var cx = 10.0
          var crownY = 2.0
          var midCrownY = 4.7
          var girdleY = 7.4
          var midPavY = 12.4
          var culetY = 18.2
          var crownHalfW = 5.8
          var midCrownHalfW = 7.5
          var girdleHalfW = 9.0
          var midPavHalfW = 5.0

          ctx.save()
          ctx.beginPath()
          ctx.moveTo(cx - crownHalfW, crownY)
          ctx.lineTo(cx + crownHalfW, crownY)
          ctx.lineTo(cx + girdleHalfW, girdleY)
          ctx.lineTo(cx, culetY)
          ctx.lineTo(cx - girdleHalfW, girdleY)
          ctx.closePath()
          ctx.clip()

          var creaseSegs = []
          var ridgeAngles = []

          for (var k = -2; k <= 2; ++k) {
            var rawA0 = -Math.PI * 0.5 + rot + k * step
            var rawA1 = rawA0 + step
            if (rawA1 <= -Math.PI * 0.5 + 0.001 || rawA0 >= Math.PI * 0.5 - 0.001)
              continue

            var a0 = Math.max(-Math.PI * 0.5, rawA0)
            var a1 = Math.min(Math.PI * 0.5, rawA1)
            var midA = (rawA0 + rawA1) * 0.5
            var clampedMidA = Math.max(-Math.PI * 0.5, Math.min(Math.PI * 0.5, midA))

            var u0 = Math.sin(a0)
            var u1 = Math.sin(a1)
            var uMid = Math.sin(clampedMidA)

            if (rawA0 > -Math.PI * 0.5 && rawA0 < Math.PI * 0.5)
              ridgeAngles.push(rawA0)

            var tx0 = cx + u0 * crownHalfW
            var tx1 = cx + u1 * crownHalfW
            var gx0 = cx + u0 * girdleHalfW
            var gx1 = cx + u1 * girdleHalfW
            var cmx = cx + uMid * midCrownHalfW
            var pmx = cx + uMid * midPavHalfW

            var lit = Math.max(0.0, Math.cos(clampedMidA + 0.36))
            var litL = Math.max(0.0, Math.cos(clampedMidA + 0.62))
            var litR = Math.max(0.0, Math.cos(clampedMidA + 0.08))
            var baseT = (uMid + 1.0) * 0.32 + tShift

            fillTri(tx0, crownY, tx1, crownY, cmx, midCrownY, baseT - 0.06, baseT + 0.08, Math.min(1.0, lit + 0.30), 0.0)
            fillTri(tx0, crownY, cmx, midCrownY, gx0, girdleY, baseT + 0.08, baseT + 0.24, Math.min(1.0, litL + 0.14), 0.10)
            fillTri(tx1, crownY, gx1, girdleY, cmx, midCrownY, baseT + 0.20, baseT + 0.36, Math.max(0.14, litR), 0.16)
            fillTri(gx0, girdleY, cmx, midCrownY, gx1, girdleY, baseT + 0.30, baseT + 0.46, Math.min(1.0, lit + 0.08), 0.12)

            fillTri(gx0, girdleY, gx1, girdleY, pmx, midPavY, baseT + 0.12, baseT + 0.30, Math.min(1.0, lit + 0.12), 0.16)
            fillTri(gx0, girdleY, pmx, midPavY, cx, culetY, baseT + 0.34, baseT + 0.52, Math.max(0.08, litL * 0.72), 0.44)
            fillTri(pmx, midPavY, gx1, girdleY, cx, culetY, baseT - 0.10, baseT + 0.14, Math.max(0.12, litR * 0.84), 0.30)

            var vis = Math.max(0.0, Math.cos(clampedMidA))
            if (vis > 0.12) {
              creaseSegs.push([tx0, crownY, cmx, midCrownY])
              creaseSegs.push([tx1, crownY, cmx, midCrownY])
              creaseSegs.push([gx0, girdleY, cmx, midCrownY])
              creaseSegs.push([gx1, girdleY, cmx, midCrownY])
              creaseSegs.push([gx0, girdleY, pmx, midPavY])
              creaseSegs.push([gx1, girdleY, pmx, midPavY])
              creaseSegs.push([pmx, midPavY, cx, culetY])
            }
          }

          // Continuous sweeping mirror reflection sheen
          var sweepX = -6.0 + sheen * 32.0
          var refl = ctx.createLinearGradient(sweepX - 5.2, 2.0, sweepX + 5.2, 16.0)
          refl.addColorStop(0.0, "transparent")
          refl.addColorStop(0.5, Qt.rgba(1, 1, 1, 0.58 + flash * 0.28))
          refl.addColorStop(1.0, "transparent")
          ctx.fillStyle = refl
          ctx.fillRect(0, 0, 20, 20)

          // Internal origami fold creases
          ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.54)
          ctx.lineWidth = 0.55
          ctx.beginPath()
          ctx.moveTo(cx - girdleHalfW, girdleY)
          ctx.lineTo(cx + girdleHalfW, girdleY)
          for (var r = 0; r < ridgeAngles.length; ++r) {
            var u = Math.sin(ridgeAngles[r])
            ctx.moveTo(cx + u * crownHalfW, crownY)
            ctx.lineTo(cx + u * girdleHalfW, girdleY)
            ctx.lineTo(cx, culetY)
          }
          for (var c = 0; c < creaseSegs.length; ++c) {
            var seg = creaseSegs[c]
            ctx.moveTo(seg[0], seg[1])
            ctx.lineTo(seg[2], seg[3])
          }
          ctx.stroke()

          ctx.restore() // end diamond clip

          // Crisp outer side-view diamond contour
          ctx.strokeStyle = Qt.rgba(ink.r, ink.g, ink.b, 0.88)
          ctx.lineWidth = 1.05
          ctx.beginPath()
          ctx.moveTo(cx - crownHalfW, crownY)
          ctx.lineTo(cx + crownHalfW, crownY)
          ctx.lineTo(cx + girdleHalfW, girdleY)
          ctx.lineTo(cx, culetY)
          ctx.lineTo(cx - girdleHalfW, girdleY)
          ctx.closePath()
          ctx.stroke()

          // Smoothly blooming 4-point reflection sparkle on each ridge passing the light sweet spot
          for (var r = 0; r < ridgeAngles.length; ++r) {
            var ra = ridgeAngles[r]
            var spark = Math.pow(Math.max(0.0, Math.cos(ra + 0.42)), 10.0)
            if (spark > 0.06) {
              var sx = cx + Math.sin(ra) * girdleHalfW
              var sy = girdleY
              var arm = (1.1 + 1.5 * spark) * (1.0 + flash * 0.30)
              var waist = arm * 0.24
              ctx.fillStyle = Qt.rgba(1, 1, 1, Math.min(1.0, spark * 0.95))
              ctx.beginPath()
              ctx.moveTo(sx, sy - arm)
              ctx.lineTo(sx + waist, sy - waist)
              ctx.lineTo(sx + arm, sy)
              ctx.lineTo(sx + waist, sy + waist)
              ctx.lineTo(sx, sy + arm)
              ctx.lineTo(sx - waist, sy + waist)
              ctx.lineTo(sx - arm, sy)
              ctx.lineTo(sx - waist, sy - waist)
              ctx.closePath()
              ctx.fill()
            }
          }

          ctx.restore()
        }
      }

      HoverHandler {
        onHoveredChanged: if (hovered) root.triggerFold()
      }
    }
  }

  // Unified orientation-adaptive strip: keeps the same BarIconButton, Canvas,
  // and keyed workspace pills alive across top/bottom/left/right transitions.
  GridLayout {
    id: stripLayout
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    rowSpacing: Style.space(2)
    columnSpacing: Style.space(2)

    BarIconButton {
      id: origamiButton
      visible: root.drawsMark
      Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
      bar: root.bar
      iconComponent: origamiIconComponent
      active: root.panelOpen
      useActiveColor: false
      onPressed: function(button) {
        root.triggerFold()
        // On the Island: left opens the Omarchy launcher (the menu), middle opens Omagami,
        // right opens this popup.
        if (root.isIslandActive) {
          if (button === Qt.LeftButton) {
            // Through the shell, so a cloned menu (luke.menu…) answers too.
            var payload = JSON.stringify({ menu: "root" })
            if (!root.bar || !root.bar.shell || typeof root.bar.shell.toggle !== "function"
                || !root.bar.shell.toggle("omarchy.menu", payload))
              root.runDetached("omarchy-menu toggle root")
          }
          else if (button === Qt.MiddleButton) root.runDetached(root.toggleAppCommand)
          else root.toggle()
          return
        }
        if (button === Qt.LeftButton) root.runDetached(root.toggleAppCommand)
        else if (button === Qt.MiddleButton) root.runDetached("omagami --displays")
        else root.toggle()
      }
    }

    // The workspaces. On the Omagami bar they are a bar element of their own
    // (the omarchy.workspaces slot), moved independently of the mark.
    Item {
      id: spaceTray
      visible: root.drawsSpaces && root.showWorkspacePills && root.pillKeys.length > 0
      Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
      Layout.leftMargin: root.vertical || !root.drawsMark ? 0 : Style.space(4)
      Layout.topMargin: root.vertical && root.drawsMark ? Style.space(4) : 0
      implicitWidth: root.vertical ? root.barSize : pillRow.implicitWidth
      implicitHeight: root.vertical ? pillRow.implicitHeight : root.barSize
      Layout.preferredWidth: implicitWidth
      Layout.preferredHeight: implicitHeight

      GridLayout {
        id: pillRow
        anchors.centerIn: parent
        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rowSpacing: Style.space(1)
        columnSpacing: Style.space(1)

        Repeater {
          model: ScriptModel { values: root.showWorkspacePills ? root.pillKeys : [] }
          delegate: Item {
            id: wsPill
            required property string modelData
            readonly property var pillData: root.pillByKey[modelData] || null
            readonly property bool isActive: !!(pillData && pillData.active)
            readonly property bool isOccupied: !!(pillData && pillData.occupied)
            readonly property string labelText: pillData ? String(pillData.label || "") : ""
            readonly property string tipText: pillData ? String(pillData.tip || "") : ""
            readonly property bool tooltipHovered: visible && pillArea.containsMouse
            property var registeredBar: null

            implicitWidth: root.vertical ? root.barSize : Math.max(Style.space(22), pillText.implicitWidth + Style.space(10))
            implicitHeight: root.vertical ? Style.space(22) : root.barSize
            Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: implicitHeight

            function triggerPress(button) {
              if (button === Qt.LeftButton && wsPill.pillData) root.activatePill(wsPill.pillData)
            }
            function syncClickTarget() {
              if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(wsPill)
              registeredBar = root.bar
              if (registeredBar && registeredBar.registerClickTarget) registeredBar.registerClickTarget(wsPill)
            }
            Component.onCompleted: syncClickTarget()
            Component.onDestruction: if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(wsPill)
            Connections {
              target: root
              function onBarChanged() { wsPill.syncClickTarget() }
            }

            Rectangle {
              anchors.centerIn: parent
              width: root.vertical ? Math.min(root.barSize - Style.space(4), Style.space(22)) : (parent.width - Style.space(2))
              height: root.vertical ? Style.space(20) : Math.min(root.barSize - Style.space(6), Style.space(20))
              radius: root.chipRadius
              color: wsPill.isActive
                ? Util.alpha(root.accent, 0.24)
                : pillArea.containsMouse ? Util.alpha(root.fg, 0.12) : "transparent"
              border.width: wsPill.isActive ? 1 : 0
              border.color: Util.alpha(root.accent, 0.7)
              Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }

              Text {
                id: pillText
                anchors.centerIn: parent
                text: wsPill.labelText
                textFormat: Text.PlainText
                font.family: root.monoFont
                font.pixelSize: Style.font.caption
                font.weight: wsPill.isActive ? Font.DemiBold : Font.Normal
                color: wsPill.isActive ? root.accent
                  : wsPill.isOccupied ? root.fg : Util.alpha(root.fg, 0.45)
              }
            }

            Accessible.role: Accessible.Button
            Accessible.name: wsPill.tipText || wsPill.labelText
            Accessible.checked: wsPill.isActive
            Accessible.onPressAction: if (wsPill.pillData) root.activatePill(wsPill.pillData)

            MouseArea {
              id: pillArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (wsPill.pillData) root.activatePill(wsPill.pillData)
              onEntered: if (root.bar && typeof root.bar.showTooltip === "function" && wsPill.tipText) root.bar.showTooltip(wsPill, wsPill.tipText)
              onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(wsPill)
            }
          }
        }
      }
    }
  }

  readonly property real uiRadius: Style.cornerRadius > 0 ? Math.min(8, Style.cornerRadius) : 6

  // Keyboard focus ring for the panel's controls: 2 px, 2 px outside, in the
  // accent, shown only for keyboard focus (a click never gives these focus).
  component PanelFocusRing: Rectangle {
    property bool shown: false
    property real controlRadius: 0
    anchors.fill: parent
    anchors.margins: -(Ix.ringWidth + Ix.ringOffset)
    radius: controlRadius > 0 ? controlRadius + Ix.ringWidth + Ix.ringOffset : 0
    color: "transparent"
    border.width: Ix.ringWidth
    border.color: Ix.ringColor(Commons.Color.accent, Commons.Color.popups.text, Commons.Color.popups.background)
    visible: shown
  }

  // Reusable small button inside the popup card (supports primary, subtle, and borderless ghost variants).
  component QuickChip: Rectangle {
    id: chip
    property string label: ""
    property bool selected: false
    property bool primary: false
    property bool ghost: false
    signal triggered()

    implicitHeight: Style.space(28)
    implicitWidth: chipText.implicitWidth + Style.space(16)
    // Same contract as the app's controls (docs/interaction-language-plan.md §5).
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.checkable: selected
    Accessible.checked: selected
    Accessible.onPressAction: chip.triggered()
    Keys.onReturnPressed: chip.triggered()
    Keys.onEnterPressed: chip.triggered()
    Keys.onSpacePressed: chip.triggered()
    radius: root.uiRadius
    color: primary
      ? (chipMouse.pressed ? Qt.darker(Commons.Color.accent, 1.12)
         : chipMouse.containsMouse ? Qt.lighter(Commons.Color.accent, 1.08)
         : Commons.Color.accent)
      : selected
        ? Util.alpha(Commons.Color.accent, 0.24)
        : ghost
          ? (chipMouse.pressed ? Util.alpha(Commons.Color.popups.text, Ix.pressed * 1.5)
             : chipMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, Ix.hover * 2)
             : "transparent")
          : (chipMouse.pressed ? Util.alpha(Commons.Color.popups.text, 0.07 + Ix.pressed)
             : chipMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.07 + Ix.hover)
             : Util.alpha(Commons.Color.popups.text, 0.07))
    border.width: primary || ghost ? 0 : 1
    border.color: selected
      ? Util.alpha(Commons.Color.accent, 0.55)
      : Util.alpha(Commons.Color.popups.text, 0.12)
    scale: chipMouse.pressed ? Ix.pressScale : 1.0
    Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }

    Text {
      id: chipText
      anchors.centerIn: parent
      text: chip.label
      textFormat: Text.PlainText
      font.family: root.monoFont
      font.pixelSize: Style.font.caption
      font.weight: chip.selected || chip.primary ? Font.DemiBold : Font.Medium
      color: chip.primary ? Commons.Color.background
        : chip.ghost
          ? (chipMouse.containsMouse ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.78))
          : Commons.Color.popups.text
      Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.triggered()
    }

    PanelFocusRing { shown: chip.activeFocus; controlRadius: chip.radius }
  }

  // Modern Web UI recessed segmented control with smoothly sliding elevated thumb.
  component SegmentControl: Rectangle {
    id: seg
    property var items: []
    property string currentKey: ""
    signal picked(string key)

    readonly property int activeIndex: {
      for (var i = 0; i < items.length; ++i)
        if (items[i] && items[i].key === currentKey) return i
      return -1
    }
    readonly property Item activeItem: activeIndex >= 0 && activeIndex < segRepeater.count
      ? segRepeater.itemAt(activeIndex) : null

    implicitHeight: Style.space(30)
    radius: root.uiRadius + 2
    color: Util.alpha(Commons.Color.popups.text, 0.065)
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, 0.10)

    Rectangle {
      visible: !!seg.activeItem && seg.activeItem.width > 0
      x: seg.activeItem ? segRow.x + seg.activeItem.x : 3
      y: 3
      width: seg.activeItem ? seg.activeItem.width : 0
      height: Math.max(0, seg.height - 6)
      radius: root.uiRadius
      color: Util.alpha(Commons.Color.popups.text, 0.15)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.text, 0.18)
      Behavior on x { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      Behavior on width { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
    }

    RowLayout {
      id: segRow
      anchors.fill: parent
      anchors.margins: 3
      spacing: 2

      Repeater {
        id: segRepeater
        model: seg.items
        delegate: Item {
          id: segOption
          required property var modelData
          required property int index
          readonly property bool selected: seg.currentKey === modelData.key
          // One Tab stop per control; arrows move the choice within it.
          activeFocusOnTab: selected || activeFocus || (seg.activeIndex < 0 && index === 0)
          Accessible.role: Accessible.RadioButton
          Accessible.name: modelData.label
          Accessible.checkable: true
          Accessible.checked: selected
          Accessible.onPressAction: seg.picked(modelData.key)
          Keys.onPressed: function(event) {
            var key = Util.readingKey(event)
            var n = seg.items.length
            var next = -1
            if (key === Qt.Key_Right || key === Qt.Key_Down) next = (index + 1) % n
            else if (key === Qt.Key_Left || key === Qt.Key_Up) next = (index - 1 + n) % n
            else if (key === Qt.Key_Home) next = 0
            else if (key === Qt.Key_End) next = n - 1
            else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) next = index
            if (next < 0) return
            event.accepted = true
            seg.picked(seg.items[next].key)
            var target = segRepeater.itemAt(next)
            if (target) target.forceActiveFocus(Qt.TabFocusReason)
          }
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredWidth: 1

          Rectangle {
            anchors.fill: parent
            radius: root.uiRadius
            color: !segOption.selected && segOptMouse.containsMouse
              ? Util.alpha(Commons.Color.popups.text, Ix.hover) : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
          }

          Text {
            anchors.centerIn: parent
            text: segOption.modelData.label
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            font.weight: segOption.selected ? Font.DemiBold : Font.Medium
            color: segOption.selected
              ? Commons.Color.popups.text
              : (segOptMouse.containsMouse ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.66))
            Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
          }

          MouseArea {
            id: segOptMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: seg.picked(segOption.modelData.key)
          }

          PanelFocusRing { shown: segOption.activeFocus; controlRadius: root.uiRadius }
        }
      }
    }
  }

  // Omagami Quick Controls KeyboardPanel (layer-shell surface so Hyprland applies
  // the exact same live frosted glass blur & theme surface as every other shell panel).
  KeyboardPanel {
    id: popup
    anchorItem: origamiButton
    bar: root.bar
    owner: root
    open: root.panelOpen
    focusTarget: popupKeyCatcher
    gap: Style.gapsOut + (root.isOmagamiBarActive && (root.currentMonitorBar.style === "pill" || (root.currentMonitorBar.style !== "island" && root.currentMonitorBar.background !== "transparent" && root.currentMonitorBar.width < 100)) ? Math.round(Style.space(8)) : 0)
    contentWidth: popup.fittedContentWidth(Style.space(304))
    contentHeight: popup.fittedContentHeight(popupCol.implicitHeight)

    Item {
      id: popupKeyCatcher
      focus: true
      Keys.onEscapePressed: function(event) {
        root.close()
        event.accepted = true
      }
    }

    ColumnLayout {
      id: popupCol
      width: parent.width
      spacing: Style.spacing.md

      // Header
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Text {
          text: strings.t("omagami.title")
          textFormat: Text.PlainText
          font.family: root.monoFont
          font.pixelSize: Style.font.heading
          font.weight: Font.DemiBold
          color: Commons.Color.popups.text
        }
        Rectangle {
          visible: root.screenName !== ""
          radius: height / 2
          color: Util.alpha(Commons.Color.popups.text, 0.09)
          implicitWidth: monBadgeLabel.implicitWidth + Style.space(12)
          implicitHeight: Style.space(20)
          Text {
            id: monBadgeLabel
            anchors.centerIn: parent
            text: root.screenName
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
            color: Util.alpha(Commons.Color.popups.text, 0.82)
          }
        }
        Item { Layout.fillWidth: true }
        QuickChip {
          label: strings.t("omagami.displays")
          primary: true
          onTriggered: {
            root.close()
            root.runDetached("omagami --displays")
          }
        }
      }

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Util.alpha(Commons.Color.popups.text, 0.12)
      }

      // Same order as the Bar page in the app: which bar; then the Omagami
      // bar's style, position, background and width.
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Text {
          text: strings.t("omagami.bar.title")
          textFormat: Text.PlainText
          font.family: root.monoFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
          color: Util.alpha(Commons.Color.popups.text, 0.72)
        }

        SegmentControl {
          Layout.fillWidth: true
          currentKey: root.isOmagamiBarActive ? "omagami" : "default"
          items: [
            { key: "default", label: strings.t("omagami.bar.mode.default") },
            { key: "omagami", label: strings.t("omagami.bar.mode.omagami") }
          ]
          onPicked: function(key) {
            if (key === "default" && root.isOmagamiBarActive) root.switchBarMode("default")
            else if (key === "omagami" && !root.isOmagamiBarActive) root.switchBarMode("omagami")
          }
        }
      }

      ColumnLayout {
        visible: root.isOmagamiBarActive
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xs
          Text {
            text: strings.t("omagami.bar.mode.omagami")
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
            color: Util.alpha(Commons.Color.popups.text, 0.72)
          }
          Item { Layout.fillWidth: true }
          Text {
            visible: Quickshell.screens.length > 1 && root.allBarsMatch
            text: strings.t("omagami.bar.allDisplays")
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            color: Util.alpha(Commons.Color.popups.text, 0.5)
          }
          QuickChip {
            visible: Quickshell.screens.length > 1 && !root.allBarsMatch
            ghost: true
            label: strings.t("omagami.bar.syncAll")
            onTriggered: root.syncAllMonitorBars()
          }
        }

        SegmentControl {
          Layout.fillWidth: true
          currentKey: root.isIslandActive ? "island" : "pill"
          items: [
            { key: "island", label: strings.t("omagami.bar.island") },
            { key: "pill", label: strings.t("omagami.bar.pill") }
          ]
          onPicked: function(key) {
            if (key === "island" && !root.isIslandActive) root.switchBarMode("island")
            else if (key === "pill" && root.isIslandActive) root.switchBarMode("omagami")
          }
        }

        SegmentControl {
          Layout.fillWidth: true
          currentKey: root.currentMonitorBar.position || "top"
          items: [
            { key: "top", label: strings.t("omagami.bar.top") },
            { key: "bottom", label: strings.t("omagami.bar.bottom") },
            { key: "left", label: strings.t("omagami.bar.left") },
            { key: "right", label: strings.t("omagami.bar.right") }
          ]
          onPicked: function(key) { root.updateMonitorBar("position", key) }
        }

        SegmentControl {
          Layout.fillWidth: true
          currentKey: root.currentMonitorBar.background || "solid"
          items: [
            { key: "solid", label: strings.t("omagami.bar.solid") },
            { key: "blur", label: strings.t("omagami.bar.blur") },
            { key: "transparent", label: strings.t("omagami.bar.transparent") }
          ]
          onPicked: function(key) { root.updateMonitorBar("background", key) }
        }

        // Pill: how much of the edge it spans. Island: never shorter than
        // its widgets; this stretches it further (0 = fit).
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          readonly property bool isl: root.isIslandActive
          readonly property int saved: isl ? root.currentMonitorBar.islandWidth : root.currentMonitorBar.width
          Text {
            text: (root.currentMonitorBar.position === "left" || root.currentMonitorBar.position === "right")
              ? strings.t("omagami.bar.length") : strings.t("omagami.bar.width")
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            color: Util.alpha(Commons.Color.popups.text, 0.72)
          }
          PanelSlider {
            id: widthSlider
            Layout.fillWidth: true
            bar: root.bar
            minimum: parent.isl ? 0 : 15
            maximum: 100
            step: 1
            integer: true
            value: parent.saved
            onMoved: function(v) { root.previewWidth(v) }
            onReleased: function(v) {
              root.updateMonitorBar(parent.isl ? "islandWidth" : "width", Math.round(v))
              root.previewWidth(-1)
            }
          }
          Text {
            Layout.minimumWidth: 34
            horizontalAlignment: Text.AlignRight
            text: parent.isl && Math.round(widthSlider.liveValue) <= 0
              ? strings.t("omagami.bar.fit") : Math.round(widthSlider.liveValue) + "%"
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            color: Util.alpha(Commons.Color.popups.text, 0.72)
          }
        }
      }

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Util.alpha(Commons.Color.popups.text, 0.12)
      }

      // Quick navigation links (borderless ghost row matching Omagami's Spaces · Themes · Settings nav)
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.xs

        QuickChip {
          Layout.fillWidth: true
          ghost: true
          label: strings.t("omagami.workspaces")
          onTriggered: {
            root.close()
            root.runDetached("omagami")
          }
        }
        QuickChip {
          Layout.fillWidth: true
          ghost: true
          label: strings.t("omagami.themes")
          onTriggered: {
            root.close()
            root.runDetached("omagami --themes")
          }
        }
        QuickChip {
          Layout.fillWidth: true
          ghost: true
          label: strings.t("omagami.settings")
          onTriggered: {
            root.close()
            root.runDetached("omagami --settings")
          }
        }
      }
    }
  }
}
