import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "luke.omagami-widget"

  property bool panelOpen: false
  readonly property bool isOpen: panelOpen
  readonly property bool opened: panelOpen
  property string fixedEdge: "center"
  property bool underFullscreen: false
  readonly property bool acceptsUnderFullscreen: true
  onUnderFullscreenChanged: { if (underFullscreen && panelOpen) close() }
  readonly property Item openPanelIndicatorItem: origamiButton
  property bool popoutSwitchClosing: false
  property real foldProgress: 0.0
  property bool omagamiWasActive: false

  SequentialAnimation {
    id: origamiFoldAnim
    NumberAnimation {
      target: root
      property: "foldProgress"
      to: 1.0
      duration: Style.duration(95)
      easing.type: Easing.OutCubic
    }
    NumberAnimation {
      target: root
      property: "foldProgress"
      to: 0.0
      duration: Style.duration(170)
      easing.type: Easing.OutCubic
    }
  }

  function triggerFold() {
    if (Style.duration(1) <= 0)
      return
    origamiFoldAnim.restart()
  }

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property color fg: bar ? bar.barForeground : Commons.Color.bar.text
  readonly property color accent: bar ? bar.urgent : Commons.Color.bar.active
  readonly property string monoFont: bar ? bar.fontFamily : Style.font.family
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
  readonly property bool isOmagamiBarActive: activeBarOwner === "luke.omagami"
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
    var target = mode === "default" ? "default" : "omagami"
    root.close()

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
            config.bar.layout = { tray: [{ id: "luke.omagami-widget" }] }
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
              return id !== "luke.omagami" && id !== "luke.omagami-widget"
            })
          }
          if (hasTrayWidget) {
            var tray = Array.isArray(config.bar.layout.tray)
              ? config.bar.layout.tray.filter(function(e) { return entryIdOf(e) !== "luke.omagami" })
              : []
            var hasOmagamiInTray = tray.some(function(e) { return entryIdOf(e) === "luke.omagami-widget" })
            if (!hasOmagamiInTray) tray.push({ id: "luke.omagami-widget" })
            config.bar.layout.tray = tray
          } else {
            config.bar.layout.right.unshift({ id: "luke.omagami-widget" })
          }
          if (!hasWorkspaces) {
            var left = config.bar.layout.left
            var firstId = left.length > 0 ? entryIdOf(left[0]) : ""
            var at = (firstId === "omarchy.menu" || firstId.endsWith(".menu")) ? 1 : 0
            left.splice(at, 0, { id: "omarchy.workspaces" })
          }
        } else {
          config.bar.id = "luke.omagami"
          if (!hadLayout) return
          var allSections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
          for (var s = 0; s < allSections.length; s++) {
            var secName = allSections[s]
            if (!Array.isArray(config.bar.layout[secName])) continue
            config.bar.layout[secName] = config.bar.layout[secName].filter(function(e) {
              var id = entryIdOf(e)
              return id !== "luke.omagami" && id !== "luke.omagami-widget"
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
        config.bar.id = "luke.omagami"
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
        config.bar.id = "luke.omagami"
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

  // Monochrome folded-paper origami crane emblem (no color tint), with smooth wing-fold animation.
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
      readonly property real fold: root.foldProgress
      readonly property bool active: root.panelOpen

      onInkColorChanged: origamiCanvas.requestPaint()
      onFoldChanged: origamiCanvas.requestPaint()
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
          var f = Math.max(0, Math.min(1, origamiWrap.fold))
          var ink = origamiWrap.inkColor

          ctx.save()
          ctx.scale(s, s)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          ctx.strokeStyle = ink
          ctx.lineWidth = 1.15

          var backTipX = 5.4 + f * 2.4
          var backTipY = 2.6 + f * 4.5
          var frontTipX = 14.6 - f * 2.1
          var frontTipY = 2.4 + f * 4.4

          // Tail + keel silhouette (clean monochrome negative space at bar scale)
          ctx.beginPath()
          ctx.moveTo(1.5, 8.4)
          ctx.lineTo(6.8, 10.8)
          ctx.lineTo(9.4, 12.0)
          ctx.lineTo(13.2, 10.6)
          ctx.lineTo(10.5, 17.4)
          ctx.lineTo(5.8, 13.8)
          ctx.closePath()
          ctx.fillStyle = Qt.rgba(ink.r, ink.g, ink.b, origamiWrap.active ? 0.26 : 0.14)
          ctx.fill()
          ctx.stroke()

          // Back wing (open crisp paper outline)
          ctx.beginPath()
          ctx.moveTo(6.8, 10.8)
          ctx.lineTo(backTipX, backTipY)
          ctx.lineTo(10.8, 8.6)
          ctx.lineTo(9.4, 12.0)
          ctx.closePath()
          ctx.stroke()

          // Front soaring wing (bold accent facet for unmistakable crane silhouette)
          ctx.beginPath()
          ctx.moveTo(9.4, 12.0)
          ctx.lineTo(10.8, 8.6)
          ctx.lineTo(frontTipX, frontTipY)
          ctx.lineTo(13.2, 10.6)
          ctx.closePath()
          ctx.fillStyle = Qt.rgba(ink.r, ink.g, ink.b, origamiWrap.active ? 0.52 : 0.36)
          ctx.fill()
          ctx.stroke()

          // Neck + beak
          ctx.beginPath()
          ctx.moveTo(13.2, 10.6)
          ctx.lineTo(16.0, 6.2)
          ctx.lineTo(18.7, 7.6)
          ctx.lineTo(16.5, 8.4)
          ctx.lineTo(12.6, 13.0)
          ctx.stroke()

          ctx.restore()
        }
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
      Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
      bar: root.bar
      iconComponent: origamiIconComponent
      active: root.panelOpen
      useActiveColor: false
      tooltipText: strings.t("omagami.tooltip")
      onPressed: function(button) {
        if (button === Qt.RightButton) { root.triggerFold(); root.runDetached("omagami") }
        else if (button === Qt.MiddleButton) { root.triggerFold(); root.runDetached("omagami --displays") }
        else root.toggle()
      }
    }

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
          Behavior on color { ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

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

  readonly property real uiRadius: Style.cornerRadius > 0 ? Math.min(8, Style.cornerRadius) : 6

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
    radius: root.uiRadius
    color: primary
      ? (chipMouse.pressed ? Qt.darker(Commons.Color.accent, 1.12)
         : chipMouse.containsMouse ? Qt.lighter(Commons.Color.accent, 1.08)
         : Commons.Color.accent)
      : selected
        ? Util.alpha(Commons.Color.accent, 0.24)
        : ghost
          ? (chipMouse.pressed ? Util.alpha(Commons.Color.popups.text, 0.16)
             : chipMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.10)
             : "transparent")
          : (chipMouse.pressed ? Util.alpha(Commons.Color.popups.text, 0.18)
             : chipMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.13)
             : Util.alpha(Commons.Color.popups.text, 0.07))
    border.width: primary || ghost ? 0 : 1
    border.color: selected
      ? Util.alpha(Commons.Color.accent, 0.55)
      : Util.alpha(Commons.Color.popups.text, 0.12)
    scale: chipMouse.pressed ? 0.98 : 1.0
    Behavior on color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(80); easing.type: Easing.OutCubic } }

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
      Behavior on color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.triggered()
    }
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
      Behavior on x { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
      Behavior on width { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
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
          readonly property bool selected: seg.currentKey === modelData.key
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredWidth: 1

          Rectangle {
            anchors.fill: parent
            radius: root.uiRadius
            color: !segOption.selected && segOptMouse.containsMouse
              ? Util.alpha(Commons.Color.popups.text, 0.06) : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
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
            Behavior on color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
          }

          MouseArea {
            id: segOptMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: seg.picked(segOption.modelData.key)
          }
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
    gap: Style.gapsOut + (root.isOmagamiBarActive && (root.currentMonitorBar.style === "pill" || (root.currentMonitorBar.background !== "transparent" && root.currentMonitorBar.width < 100)) ? Math.round(Style.space(8)) : 0)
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

      // Bar mode switcher (Omagami bar vs Omarchy default bar with Omagami in tray)
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Text {
          text: strings.t("omagami.bar.mode")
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
            { key: "omagami", label: strings.t("omagami.bar.mode.omagami") },
            { key: "default", label: strings.t("omagami.bar.mode.default") }
          ]
          onPicked: function(key) {
            if (key === "omagami" && !root.isOmagamiBarActive) root.switchBarMode("omagami")
            else if (key === "default" && root.isOmagamiBarActive) root.switchBarMode("default")
          }
        }

        Text {
          visible: !root.isOmagamiBarActive
          Layout.fillWidth: true
          text: strings.t("omagami.bar.defaultHint")
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          font.family: root.monoFont
          font.pixelSize: Style.font.caption
          color: Util.alpha(Commons.Color.popups.text, 0.58)
        }
      }

      // Per-display / synced bar settings (when Omagami bar is active)
      ColumnLayout {
        visible: root.isOmagamiBarActive
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xs

          Text {
            text: root.allBarsMatch && Quickshell.screens.length > 1
              ? strings.t("omagami.bar.section.all") : strings.t("omagami.bar.section")
            textFormat: Text.PlainText
            font.family: root.monoFont
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
            color: Util.alpha(Commons.Color.popups.text, 0.72)
          }
          Item { Layout.fillWidth: true }
          QuickChip {
            visible: Quickshell.screens.length > 1 && !root.allBarsMatch
            ghost: true
            label: strings.t("omagami.bar.syncAll")
            onTriggered: root.syncAllMonitorBars()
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

        SegmentControl {
          Layout.fillWidth: true
          currentKey: root.currentMonitorBar.style || "default"
          items: [
            { key: "default", label: strings.t("omagami.bar.default") },
            { key: "pill", label: strings.t("omagami.bar.pill") }
          ]
          onPicked: function(key) { root.updateMonitorBar("style", key) }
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
