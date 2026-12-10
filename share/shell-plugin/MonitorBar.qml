import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Interaction.js" as Ix

// Single-monitor bar surface hosted by Omagami's Bar.qml.
// Each connected display gets its own isolated instance with independent
// position, width %, height, background (solid / blur / transparent), and style (default / pill / island).
Item {
  id: root

  property var targetScreen: null
  readonly property string targetScreenName: targetScreen ? String(targetScreen.name || "") : ""
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var omagamiWidgetComponent: null
  property var shell: null
  property var manifest: null
  property var barConfig: ({})
  property bool barHidden: false
  property var joinedWidgets: null

  signal popoutRequested()
  signal backgroundCycleRequested()

  readonly property bool sessionLocked: !!(root.shell && root.shell.sessionLocked)
  property int fullscreenRefreshSerial: 0
  readonly property bool underFullscreen: {
    var _tick = fullscreenRefreshSerial
    if (!targetScreen) return false
    var mon = Hyprland.monitorFor(targetScreen)
    if (!mon || !mon.activeWorkspace) return false
    // If a special workspace (e.g. Quake console) is open on this monitor, the bar is visible above fullscreen.
    if (mon.lastIpcObject && mon.lastIpcObject.specialWorkspace && Number(mon.lastIpcObject.specialWorkspace.id) !== 0)
      return false
    var wsId = mon.activeWorkspace.id
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl || !tl.workspace || tl.workspace.id !== wsId) continue
      if (tl.lastIpcObject && (Number(tl.lastIpcObject.fullscreen) & 2) !== 0)
        return true
    }
    return false
  }
  readonly property string position: {
    var pos = String(barConfig && barConfig.position || "top")
    return ["top", "bottom", "left", "right"].indexOf(pos) !== -1 ? pos : "top"
  }
  readonly property bool vertical: position === "left" || position === "right"
  readonly property string backgroundMode: {
    var bg = String(barConfig && barConfig.background || "solid")
    return ["solid", "blur", "transparent"].indexOf(bg) !== -1 ? bg : "solid"
  }
  // The Island is a bar mode (bar.variant), not a per-display style: it
  // reads as its own style everywhere the bar's shape is decided.
  readonly property string barStyle: {
    if (island) return "island"
    return "pill"
  }

  // Island: the bar hangs from its edge as one notch. At rest it shows only
  // the centre cluster (and what is playing); pointing at it, dragging a
  // button or opening a popout unfolds it to the whole bar.
  readonly property bool island: String(barConfig && barConfig.variant || "") === "island"
  readonly property var islandOptions: barConfig && barConfig.islandOptions && typeof barConfig.islandOptions === "object"
    ? barConfig.islandOptions : ({})
  readonly property string islandUnfold: ["hover", "click", "off"].indexOf(String(islandOptions.unfold)) !== -1
    ? String(islandOptions.unfold) : "hover"
  readonly property bool islandCard: islandOptions.card !== false
  readonly property bool islandActivityOn: islandOptions.activity !== false
  // Where it sits along its edge, 0..1 (0.5 = the middle); set by dragging.
  readonly property real islandOffset: {
    var o = Number(barConfig && barConfig.islandOffset)
    return isFinite(o) ? Math.max(0, Math.min(1, o)) : 0.5
  }
  property bool islandClicked: false
  property bool islandHovered: false
  // ---- every other popout on the Island: part of the island ----
  // A widget's panel is taken in by the island: hung from the island
  // itself (not from its icon), flush, without its own border, and the
  // island grows around it: wider if the panel is, and out by its depth.
  property var islandPanel: null
  property var islandPanelOwner: null
  // What it was before, put back when the bar stops being the Island.
  property var islandAdopted: []
  readonly property int islandPanelPad: Style.space(8)
  // A card from another window (the Omarchy menu) held in the island by its
  // size alone: { w, h }. It draws itself over the island's surface.
  property var islandHosted: null
  readonly property real islandPanelW: islandHosted ? islandHosted.w
    : islandPanel ? (Number(islandPanel.contentWidth) || Number(islandPanel.implicitWidth) || 0) : 0
  readonly property real islandPanelH: islandHosted ? islandHosted.h
    : islandPanel
    ? (islandPanel.drawnHeight !== undefined ? Number(islandPanel.drawnHeight) : (Number(islandPanel.contentHeight) || Number(islandPanel.implicitHeight) || 0)) : 0
  // Kept through the fold back.
  property real islandPanelAlong: 0
  property real islandPanelAcross: 0
  onIslandPanelWChanged: islandPanelMeasure()
  onIslandPanelHChanged: islandPanelMeasure()
  onIslandPanelChanged: islandPanelMeasure()
  onIslandHostedChanged: islandPanelMeasure()
  function islandPanelMeasure() {
    if (!islandPanel && !islandHosted) return
    // A hosted card brings its own padding.
    var pad = islandHosted ? 0 : islandPanelPad
    islandPanelAlong = Math.ceil((vertical ? islandPanelH : islandPanelW) + pad * 2)
    islandPanelAcross = Math.ceil((vertical ? islandPanelW : islandPanelH) + pad)
  }
  // Hold a card of about the given size; answers the size it gets and
  // where on the screen it goes: { x, y, w, h, room, radius, edge }, or ""
  // when this bar isn't the Island. Along the bar the card is exactly as
  // long as the island, so it drops out of it at its own width; across,
  // it keeps its own depth, up to the room there is.
  function islandHost(w, h) {
    if (!island || !targetScreen) return ""
    var len = Math.max(0, Math.round(barWindow.islandLength))
    var room = Math.max(0, islandPanelRoom - 2)
    w = Math.max(0, Math.round(Number(w) || 0))
    h = Math.max(0, Math.round(Number(h) || 0))
    if (vertical) { h = len; w = Math.min(w, room) }
    else { w = len; h = Math.min(h, room) }
    // Asked again while it holds the card (to follow the island's length):
    // only the size and place change.
    if (!islandHosted) {
      if (islandPanel || activePopout) closeActivePopout()
      islandTime = false
      islandClicked = false
    }
    if (!islandHosted || islandHosted.w !== w || islandHosted.h !== h) islandHosted = { w: w, h: h }
    var sw = targetScreen.width, sh = targetScreen.height
    var along = vertical ? h : w
    var full = Math.min(barWindow.screenLength, Math.max(barWindow.islandLength, along))
    var c = barWindow.islandCentreFor(full)
    var near = outerGap + barSize
    var edge = barWindow.surfaceEdge
    var x = edge === "left" ? near : edge === "right" ? sw - near - w : Math.round(c - w / 2)
    var y = edge === "top" ? near : edge === "bottom" ? sh - near - h : Math.round(c - h / 2)
    return JSON.stringify({ x: x, y: y, w: w, h: h, room: room, radius: root.barStyle !== "default" ? Math.round(barSize / 2) : 0, edge: edge })
  }
  function islandUnhost() { islandHosted = null }
  function islandFindPanel(obj, owner, depth, seen) {
    if (!obj || depth > 7 || seen.indexOf(obj) !== -1) return null
    seen.push(obj)
    try {
      if (obj.coordinatorKey !== undefined && obj.coordinatorKey === owner
          && obj.anchorItem !== undefined && obj.borderSpec !== undefined) return obj
    } catch (e) {}
    var kids = []
    try { if (obj.item && typeof obj.item === "object") kids.push(obj.item) } catch (e) {}
    try { if (obj.data) for (var i = 0; i < obj.data.length; i++) kids.push(obj.data[i]) } catch (e) {}
    try { if (obj.children) for (var j = 0; j < obj.children.length; j++) kids.push(obj.children[j]) } catch (e) {}
    for (var k = 0; k < kids.length; k++) {
      var found = islandFindPanel(kids[k], owner, depth + 1, seen)
      if (found) return found
    }
    return null
  }
  // The panel's own card (its fill and rounded corners) inside it.
  function islandFindCard(obj, depth) {
    if (!obj || depth > 4) return null
    try {
      if (obj.contentTopInset !== undefined && obj.color !== undefined && obj.radius !== undefined) return obj
    } catch (e) {}
    var kids = []
    try { if (obj.contentItem && typeof obj.contentItem === "object") kids.push(obj.contentItem) } catch (e) {}
    try { if (obj.data) for (var i = 0; i < obj.data.length; i++) kids.push(obj.data[i]) } catch (e) {}
    try { if (obj.children) for (var j = 0; j < obj.children.length; j++) kids.push(obj.children[j]) } catch (e) {}
    for (var k = 0; k < kids.length; k++) {
      var found = islandFindCard(kids[k], depth + 1)
      if (found) return found
    }
    return null
  }
  function islandAdopt(owner) {
    var panel = islandFindPanel(owner, owner, 0, [])
    if (!panel) return null
    var keep = null
    for (var i = 0; i < islandAdopted.length; i++) if (islandAdopted[i].panel === panel) keep = islandAdopted[i]
    if (!keep) {
      keep = { panel: panel, anchorItem: panel.anchorItem, borderSpec: panel.borderSpec }
      if (panel.gap !== undefined) keep.gap = panel.gap
      if (panel.margin !== undefined) keep.margin = panel.margin
      keep.card = islandFindCard(panel, 0)
      if (panel.contentWidth !== undefined) keep.contentWidth = Number(panel.contentWidth) || 0
      islandAdopted = islandAdopted.concat([keep])
    }
    if (panel.anchorItem !== barWindow.islandAnchor) panel.anchorItem = barWindow.islandAnchor
    panel.borderSpec = { color: "transparent", widths: { top: 0, right: 0, bottom: 0, left: 0 }, gradient: null }
    if (panel.gap !== undefined) panel.gap = 0
    else if (panel.margin !== undefined) panel.margin = 0
    // No card of its own: what it holds sits straight on the island's
    // surface, in the island's shape. Across the bar it also fills the
    // island's width, so the two read as one piece.
    if (keep.card) keep.card.color = "transparent"
    if (keep.contentWidth !== undefined && !root.vertical) {
      var own = keep.contentWidth
      panel.contentWidth = Qt.binding(function() {
        return Math.max(own, Math.round(barWindow.islandLength - root.islandPanelPad * 2))
      })
    }
    return panel
  }
  function islandRestorePanels() {
    for (var i = 0; i < islandAdopted.length; i++) {
      var keep = islandAdopted[i]
      try {
        keep.panel.anchorItem = keep.anchorItem
        keep.panel.borderSpec = keep.borderSpec
        if (keep.gap !== undefined) keep.panel.gap = keep.gap
        if (keep.margin !== undefined) keep.panel.margin = keep.margin
        if (keep.contentWidth !== undefined) keep.panel.contentWidth = keep.contentWidth
        if (keep.card) keep.card.color = Qt.binding(function() { return Tone.popups.background })
      } catch (e) {}
    }
    islandAdopted = []
    islandPanel = null
    islandPanelOwner = null
  }
  onIslandChanged: if (!island) { islandRestorePanels(); ccDragging = null; ccEditActions = false; islandGuestIds = []; islandGuestToOpen = ""; islandHosted = null }
  Component.onDestruction: islandRestorePanels()

  // The clock (or weather) on the Island opens its time, calendar and
  // weather inside the island, not as a popout of its own.
  property bool islandTime: false
  function islandOwnsPopout(owner) {
    if (!island || !owner) return false
    var id = String(owner.moduleName || "")
    return id === "omarchy.clock" || id === "omarchy.weather"
  }
  onIslandHoveredChanged: {
    if (!islandHovered) islandTime = false
    else islandTimeAutoClose.stop()
  }
  onIslandTimeChanged: {
    if (islandTime) {
      islandCalendarMonth = 0
      islandWeatherRefresh()
      if (!islandHovered) islandTimeAutoClose.restart()
    }
  }
  // Opened from a hotkey with no pointer on it: it folds back by itself.
  Timer { id: islandTimeAutoClose; interval: 8000; onTriggered: root.islandTime = false }
  // Months away from this one, browsed in the calendar.
  property int islandCalendarMonth: 0
  property date islandNow: new Date()
  Timer {
    running: root.island
    interval: 1000
    repeat: true
    onTriggered: root.islandNow = new Date()
  }

  // ---- weather, from the location the weather panel keeps ----
  property var islandWeather: null
  property real islandWeatherAt: 0
  WatchedFile {
    id: islandWeatherPlace
    path: root.island ? Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json" : ""
  }
  onIslandPlaceChanged: islandWeatherAt = 0
  readonly property var islandPlace: {
    try {
      var d = JSON.parse(String(islandWeatherPlace.text || "{}"))
      return isFinite(Number(d.latitude)) && isFinite(Number(d.longitude)) && d.latitude !== null
        ? { name: String(d.name || ""), lat: Number(d.latitude), lon: Number(d.longitude) } : null
    } catch (e) { return null }
  }
  function islandWeatherRefresh() {
    if (!islandPlace || islandWeatherProc.running) return
    if (islandWeather && Date.now() - islandWeatherAt < 10 * 60 * 1000) return
    islandWeatherProc.command = ["curl", "-fsS", "--max-time", "8", "-A", "omarchy-shell (+https://github.com/omacom/omarchy)",
      "https://api.open-meteo.com/v1/forecast?latitude=" + islandPlace.lat + "&longitude=" + islandPlace.lon
      + "&current=temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m"
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=4"]
    islandWeatherProc.running = true
  }
  Process {
    id: islandWeatherProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          if (d && d.current) { root.islandWeather = d; root.islandWeatherAt = Date.now() }
        } catch (e) {}
      }
    }
  }
  function islandSky(code, day) {
    var c = Number(code)
    if (c === 0) return { glyph: day === false ? "\u{F0594}" : "\u{F0599}", label: "Clear" }
    if (c === 1 || c === 2) return { glyph: day === false ? "\u{F0F31}" : "\u{F0595}", label: c === 1 ? "Mostly clear" : "Partly cloudy" }
    if (c === 3) return { glyph: "\u{F0590}", label: "Cloudy" }
    if (c === 45 || c === 48) return { glyph: "\u{F0591}", label: "Fog" }
    if (c >= 51 && c <= 57) return { glyph: "\u{F0F33}", label: "Drizzle" }
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return { glyph: c >= 65 || c === 82 ? "\u{F0596}" : "\u{F0597}", label: c >= 65 || c === 82 ? "Heavy rain" : "Rain" }
    if ((c >= 71 && c <= 77) || c === 85 || c === 86) return { glyph: "\u{F0598}", label: "Snow" }
    if (c >= 95) return { glyph: "\u{F0593}", label: "Thunder" }
    return { glyph: "\u{F0590}", label: "" }
  }
  // The month shown in the calendar, as a list of weeks (Monday first).
  readonly property var islandMonth: {
    var now = islandNow
    var first = new Date(now.getFullYear(), now.getMonth() + islandCalendarMonth, 1)
    var lead = (first.getDay() + 6) % 7
    var days = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
    var cells = []
    for (var i = 0; i < lead; i++) cells.push(0)
    for (var d = 1; d <= days; d++) cells.push(d)
    while (cells.length % 7) cells.push(0)
    var today = islandCalendarMonth === 0 ? now.getDate() : -1
    return { title: first.toLocaleDateString(Qt.locale(), "MMMM yyyy"), cells: cells, today: today }
  }
  // The island never stretches: it is as long as its widgets. What it has
  // to say drops out of it, at its own width: a notification as it
  // arrives, or the player card when pointed at (or clicked).
  readonly property string islandExpansion: {
    if (!island || dragSource || barDragActive || resizing) return ""
    if (islandPanel || islandHosted) return "panel"
    if (islandNote) return "note"
    if (islandTime) return "time"
    var asked = !!ccDragging || ccCarrying || ccEditActions || (islandUnfold === "hover" && islandHovered) || (islandUnfold === "click" && islandClicked)
    return asked ? "control" : ""
  }
  readonly property bool islandOpen: islandExpansion !== ""
  // Kept through the fold back, so the content fades with the island.
  property string islandShowing: ""
  onIslandExpansionChanged: if (islandExpansion !== "") islandShowing = islandExpansion
  function islandPointer(inside) {
    if (inside) { islandLeaveTimer.stop(); if (!islandHovered) islandDwellTimer.restart() }
    else { islandDwellTimer.stop(); if (islandHovered) islandLeaveTimer.restart() }
  }
  // Pointing at a notification holds it, as hovering the deck does.
  readonly property bool islandHolding: island && islandHovered && !!islandNote
  onIslandHoldingChanged: Quickshell.execDetached(["omarchy-shell", "-q", "notifications", "islandHold", islandHolding ? "true" : "false"])
  function islandNoteCall(method, args) {
    Quickshell.execDetached(["omarchy-shell", "-q", "notifications", method].concat(args || []))
  }

  // Notifications, handed over by the notification daemon while the bar is
  // the Island (it hides its own cards then, and keeps the rest: timers,
  // actions, history).
  WatchedFile {
    id: islandNotesFile
    path: root.island ? Quickshell.env("HOME") + "/.local/state/omagami/island-notifications.json" : ""
  }
  readonly property var islandNotes: {
    if (!island) return []
    try {
      var doc = JSON.parse(String(islandNotesFile.text || "{}"))
      return doc && doc.island === true && Array.isArray(doc.items) ? doc.items : []
    } catch (e) {
      return []
    }
  }
  readonly property var islandNote: islandNotes.length > 0 ? islandNotes[0] : null
  // A short dwell, so sweeping past the island on the way to something
  // else never unfolds it; a longer grace on leaving, so it never snaps
  // shut under a pointer that slipped off for a moment.
  Timer { id: islandDwellTimer; interval: 90; onTriggered: root.islandHovered = true }
  Timer { id: islandLeaveTimer; interval: 420; onTriggered: { root.islandHovered = false; root.islandClicked = false } }

  // What is playing, for the island's live activity.
  readonly property var islandPlayer: {
    if (!island) return null
    var list = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      if (p && p.isPlaying && (p.trackTitle || p.trackArtist)) return p
    }
    return null
  }
  readonly property bool islandMedia: islandPlayer !== null && islandActivityOn
  // For the card: what is playing, or failing that what was last paused.
  readonly property var islandCardPlayer: {
    if (!island) return null
    if (islandPlayer) return islandPlayer
    var list = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      if (p && (p.trackTitle || p.trackArtist)) return p
    }
    return null
  }
  // How far the open island reaches past the bar row for its card.
  // The same thickness on every edge: on a side edge it is drawn sideways.
  readonly property int islandCardSize: Math.ceil(islandControl.implicitHeight + Style.space(14) * 2)
  readonly property int islandNoteSize: 92
  // The most the island can drop out (the surface is made this thick).
  readonly property int islandMaxDrop: 340
  readonly property int islandPanelRoom: {
    var sc = targetScreen
    var room = sc ? (vertical ? sc.width : sc.height) * 0.72 : 720
    return Math.max(islandMaxDrop, Math.round(room))
  }

  // ---- the control centre's switches, sliders and actions ----
  function islandService(id) {
    return island && shell && typeof shell.firstPartyServiceFor === "function" ? shell.firstPartyServiceFor(id) : null
  }
  readonly property var islandQuiet: islandService("omarchy.notifications")
  readonly property var islandNight: islandService("omarchy.nightlight")
  readonly property var islandIdle: islandService("omarchy.idle")
  function islandSwitchOn(key) {
    if (key === "dnd") return !!(islandQuiet && islandQuiet.doNotDisturb)
    if (key === "nightlight") return !!(islandNight && islandNight.enabled)
    if (key === "awake") return !!(islandIdle && islandIdle.stayAwake)
    return false
  }
  // Opens a shell panel or menu through the plugin API, so the user's
  // clones (copies of omarchy.menu) answer for the stock ids; the CLI only as a fallback.
  function islandOpen_(id, payload) {
    islandClicked = false
    var json = payload ? JSON.stringify(payload) : ""
    if (shell && typeof shell.toggle === "function" && shell.toggle(id, json)) return
    Quickshell.execDetached(["omarchy-shell", "-q", "shell", "toggle", id].concat(json ? [json] : []))
  }
  function islandSwitch(key) {
    if (key === "wifi") islandOpen_("omarchy.network")
    else if (key === "bluetooth") islandOpen_("omarchy.bluetooth")
    else if (key === "dnd" && islandQuiet) islandQuiet.setDoNotDisturb(!islandQuiet.doNotDisturb)
    else if (key === "nightlight" && islandNight) islandNight.setNightlight(!islandNight.enabled)
    // Staying awake is idling switched off.
    else if (key === "awake" && islandIdle) islandIdle.setIdleEnabled(islandIdle.stayAwake)
  }
  function islandRun(argv) {
    islandClicked = false
    Quickshell.execDetached(argv)
  }
  readonly property var islandSink: island ? Pipewire.defaultAudioSink : null
  PwObjectTracker { objects: root.islandSink ? [root.islandSink] : [] }
  readonly property real islandVolume: islandSink && islandSink.audio ? Number(islandSink.audio.volume) || 0 : 0
  readonly property bool islandSinkMuted: !!(islandSink && islandSink.audio && islandSink.audio.muted)

  // A switch or action in the control centre: on shows in the accent.
  component IslandTile: Rectangle {
    id: tile
    property string glyph: ""
    property string label: ""
    property bool on: false
    property bool compact: false
    signal activated()
    implicitHeight: compact ? 36 : 50
    implicitWidth: compact ? 44 : 72
    radius: 12
    color: on ? Tone.accent
      : (tileArea.containsMouse ? Util.alpha(root.barForeground, 0.16) : Util.alpha(root.barForeground, 0.08))
    Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    scale: tileArea.pressed ? Ix.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    Column {
      anchors.centerIn: parent
      spacing: 2
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.glyph
        font.family: root.fontFamily
        font.pixelSize: 16
        color: tile.on ? Tone.bar.background : root.barForeground
      }
      Text {
        visible: !tile.compact
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, tile.width - 8)
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        text: tile.label
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        color: tile.on ? Tone.bar.background : Util.alpha(root.barForeground, 0.8)
      }
    }
    MouseArea {
      id: tileArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tile.activated()
      onContainsMouseChanged: if (tile.compact) { if (containsMouse) root.showTooltip(tile, tile.label); else root.hideTooltip(tile) }
    }
    Accessible.role: Accessible.Button
    Accessible.name: tile.label
    Accessible.checkable: !tile.compact
    Accessible.checked: tile.on
    Accessible.onPressAction: tile.activated()
  }
  // ---- control centre blocks ----
  readonly property var ccDefaultOrder: ["media", "tiles", "volume", "actions"]
  property var ccLocalOrder: null
  readonly property var ccOrder: {
    if (ccLocalOrder) return ccLocalOrder
    var saved = islandOptions && Array.isArray(islandOptions.controlOrder) ? islandOptions.controlOrder : []
    var out = []
    for (var i = 0; i < saved.length; i++) {
      // Connections and Switches became one grid of tiles.
      var k = saved[i] === "connect" || saved[i] === "toggles" ? "tiles" : saved[i]
      if (ccDefaultOrder.indexOf(k) !== -1 && out.indexOf(k) === -1) out.push(k)
    }
    for (var j = 0; j < ccDefaultOrder.length; j++)
      if (out.indexOf(ccDefaultOrder[j]) === -1) out.push(ccDefaultOrder[j])
    return out
  }
  onIslandOptionsChanged: { ccLocalOrder = null; ccLocalActions = null; ccLocalTiles = null }
  // The tiles, each movable on its own.
  readonly property var ccTileDefault: ["wifi", "bluetooth", "dnd", "nightlight", "awake"]
  property var ccLocalTiles: null
  readonly property var ccTileOrder: {
    if (ccLocalTiles) return ccLocalTiles
    var saved = islandOptions && Array.isArray(islandOptions.tileOrder) ? islandOptions.tileOrder : []
    var out = []
    for (var i = 0; i < saved.length; i++)
      if (ccTileDefault.indexOf(saved[i]) !== -1 && out.indexOf(saved[i]) === -1) out.push(saved[i])
    for (var j = 0; j < ccTileDefault.length; j++)
      if (out.indexOf(ccTileDefault[j]) === -1) out.push(ccTileDefault[j])
    return out
  }
  // Set from root: the tile that asks is rebuilt as soon as the order changes.
  function ccSetTiles(order) {
    ccLocalTiles = order
    ccSaveOption("tileOrder", order)
  }
  function ccSaveOption(key, value) {
    if (!shell || typeof shell.mutateShellConfig !== "function") return
    shell.mutateShellConfig(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      if (!config.bar.islandOptions || typeof config.bar.islandOptions !== "object") config.bar.islandOptions = {}
      config.bar.islandOptions[key] = value
    })
  }
  // Moves one item of a list from one place to another.
  function ccMoved(list, from, to) {
    var out = list.slice()
    var k = out.splice(from, 1)[0]
    out.splice(to, 0, k)
    return out
  }
  // Something carried within its block (a tile, a button) keeps the centre open too.
  property bool ccCarrying: false
  // Holding anything in a block (a moment, then moving) carries the block;
  // a quick click still does what it says. The centre stays open meanwhile.
  property var ccDragging: null
  property real ccDragFrom: 0
  readonly property int ccHoldMs: 320
  function ccBlockOf(it) {
    while (it && it.ccBlockKey === undefined) it = it.parent
    return it || null
  }
  // While one is carried, the others make room: each knows its place
  // among the shown blocks, and steps aside by the carried block's height.
  property int ccFromSlot: -1
  property int ccToSlot: -1
  property real ccGap: 0
  function ccShown() {
    var out = []
    for (var i = 0; i < ccRepeater.count; i++) {
      var it = ccRepeater.itemAt(i)
      if (it && it.visible) out.push(it)
    }
    return out
  }
  function ccHold(it, m) {
    var b = ccBlockOf(it)
    if (!b) return
    var shown = ccShown()
    for (var i = 0; i < shown.length; i++) shown[i].slot = i
    ccDragFrom = it.mapToItem(islandControl, m.x, m.y).y
    b.dragY = 0
    ccGap = b.height + islandControl.spacing
    ccFromSlot = b.slot
    ccToSlot = b.slot
    ccDragging = b
  }
  function ccMove(it, m) {
    if (!ccDragging) return
    var b = ccDragging
    b.dragY = it.mapToItem(islandControl, m.x, m.y).y - ccDragFrom
    var centre = b.y + b.dragY + b.height / 2
    var shown = ccShown()
    var to = 0
    for (var i = 0; i < shown.length; i++)
      if (shown[i] !== b && shown[i].y + shown[i].height / 2 < centre) to++
    ccToSlot = to
  }
  function ccRelease() {
    if (!ccDragging) return false
    var b = ccDragging
    var to = ccToSlot
    ccDragging = null
    ccFromSlot = -1
    ccToSlot = -1
    b.dragY = 0
    ccDrop(b.index, to)
    return true
  }
  // A block let go with its middle at centreY takes the place there.
  // The block at index `from` goes to place `target` among the shown blocks
  // (hidden ones, like Now playing with nothing playing, keep their place).
  function ccDrop(from, target) {
    var order = ccOrder.slice()
    var key = order[from]
    order.splice(from, 1)
    var visibleSeen = 0, at = order.length
    for (var k = 0; k < order.length; k++) {
      var other = ccRepeater.itemAt(k >= from ? k + 1 : k)
      if (other && !other.visible) continue
      if (visibleSeen === target) { at = k; break }
      visibleSeen++
    }
    order.splice(at, 0, key)
    if (JSON.stringify(order) === JSON.stringify(ccOrder)) return
    ccLocalOrder = order
    if (shell && typeof shell.mutateShellConfig === "function") {
      shell.mutateShellConfig(function(config) {
        if (!config.bar || typeof config.bar !== "object") config.bar = {}
        if (!config.bar.islandOptions || typeof config.bar.islandOptions !== "object") config.bar.islandOptions = {}
        config.bar.islandOptions.controlOrder = order
      })
    }
  }
  // ---- the Actions block: your own buttons, from a tray (like One UI) ----
  readonly property var ccActionCatalog: [
    { key: "screenshot", glyph: "\u{F0104}", label: "Screenshot", cmd: ["omarchy-capture-screenshot"] },
    { key: "region", glyph: "\u{F019E}", label: "Capture region", cmd: ["omarchy-capture-region"] },
    { key: "record", glyph: "\u{F044A}", label: "Record", cmd: ["omarchy-capture-screenrecording"] },
    { key: "text", glyph: "\u{F113A}", label: "Capture text", cmd: ["omarchy-capture-text"] },
    { key: "qr", glyph: "\u{F0433}", label: "Scan QR", cmd: ["omarchy-capture-qr"] },
    { key: "picker", glyph: "\u{F020A}", label: "Colour picker", cmd: ["hyprpicker", "-a"] },
    { key: "lock", glyph: "\u{F033E}", label: "Lock", cmd: ["omarchy-system-lock"] },
    { key: "sleep", glyph: "\u{F04B2}", label: "Sleep", cmd: ["omarchy-system-sleep-lock"] },
    { key: "power", glyph: "\u{F0425}", label: "Power", menu: "system" },
    { key: "omagami", glyph: "\u{F01C8}", label: "Omagami", cmd: ["omagami", "--toggle"] },
    { key: "clipboard", glyph: "\u{F0147}", label: "Clipboard", cmd: ["omarchy-menu-clipboard"] },
    { key: "emoji", glyph: "\u{F0785}", label: "Emoji", cmd: ["omarchy-menu-emoji"] },
    { key: "wallpaper", glyph: "\u{F02F9}", label: "Next wallpaper", cmd: ["omarchy-theme-bg-next"] },
    { key: "files", glyph: "\u{F024B}", label: "Files", cmd: ["omarchy-launch-files"] },
    { key: "terminal", glyph: "\u{F018D}", label: "Terminal", cmd: ["omarchy-launch-terminal"] },
    { key: "browser", glyph: "\u{F059F}", label: "Browser", cmd: ["omarchy-launch-browser"] },
    { key: "screensaver", glyph: "\u{F0374}", label: "Screensaver", cmd: ["omarchy-launch-screensaver"] },
    { key: "gaps", glyph: "\u{F04C3}", label: "Window gaps", cmd: ["omarchy-hyprland-window-gaps-toggle"] },
    { key: "transparency", glyph: "\u{F05C9}", label: "Transparency", cmd: ["omarchy-hyprland-window-transparency-toggle"] }
  ]
  readonly property var ccActionDefault: ["screenshot", "record", "lock", "omagami", "power"]
  readonly property int ccActionMax: 7
  function ccAction(key) {
    for (var i = 0; i < ccActionCatalog.length; i++) if (ccActionCatalog[i].key === key) return ccActionCatalog[i]
    return null
  }
  property var ccLocalActions: null
  readonly property var ccActions: {
    if (ccLocalActions) return ccLocalActions
    var saved = islandOptions && Array.isArray(islandOptions.actions) ? islandOptions.actions : ccActionDefault
    var out = []
    for (var i = 0; i < saved.length && out.length < ccActionMax; i++)
      if (ccAction(saved[i]) && out.indexOf(saved[i]) === -1) out.push(saved[i])
    return out
  }
  readonly property var ccActionsSpare: ccActionCatalog.filter(function(a) { return ccActions.indexOf(a.key) === -1 })
  // Editing them keeps the control centre open until Done.
  property bool ccEditActions: false
  function ccSetActions(keys) {
    ccLocalActions = keys
    if (shell && typeof shell.mutateShellConfig === "function") {
      shell.mutateShellConfig(function(config) {
        if (!config.bar || typeof config.bar !== "object") config.bar = {}
        if (!config.bar.islandOptions || typeof config.bar.islandOptions !== "object") config.bar.islandOptions = {}
        config.bar.islandOptions.actions = keys
      })
    }
  }
  function ccRunAction(key) {
    var a = ccAction(key)
    if (!a) return
    if (a.menu) islandOpen_("omarchy.menu", { menu: a.menu })
    else islandRun(a.cmd)
  }

  // Wi-Fi and Bluetooth, as the shell's own panels read them.
  readonly property var ccWifiDevice: {
    var devs = Networking.devices ? Networking.devices.values : []
    var fallback = null
    for (var i = 0; i < devs.length; i++) {
      if (!devs[i] || devs[i].type !== DeviceType.Wifi) continue
      if (devs[i].connected) return devs[i]
      if (!fallback) fallback = devs[i]
    }
    return fallback
  }
  readonly property bool ccWifiOn: !!Networking.wifiEnabled
  readonly property string ccWifiName: {
    var nets = ccWifiDevice && ccWifiDevice.networks ? ccWifiDevice.networks.values : []
    for (var i = 0; i < nets.length; i++) if (nets[i] && nets[i].connected) return String(nets[i].name || "")
    return ""
  }
  function ccToggleWifi() { Quickshell.execDetached(["omarchy-network-wifi", ccWifiOn ? "off" : "on"]) }
  readonly property var ccBtAdapter: island ? Bluetooth.defaultAdapter : null
  readonly property bool ccBtOn: !!(ccBtAdapter && ccBtAdapter.enabled)
  readonly property var ccBtConnected: {
    var devs = island && Bluetooth.devices ? Bluetooth.devices.values : []
    var out = []
    for (var i = 0; i < devs.length; i++)
      if (devs[i] && devs[i].connected) out.push(String(devs[i].deviceName || devs[i].name || ""))
    return out
  }
  function ccToggleBluetooth() { if (ccBtAdapter) ccBtAdapter.enabled = !ccBtAdapter.enabled }

  // One block of the control centre.
  component CcBlock: Rectangle {
    id: ccb
    property bool shown: true
    // False while the block is being edited: holding then does the edit's work.
    property bool holdable: true
    signal secondaryClicked()
    default property alias content: ccbBody.data
    implicitHeight: ccbBody.implicitHeight + Style.space(12) * 2
    radius: 18
    color: Util.alpha(root.barForeground, 0.06)
    // Its bare parts (gaps, words, cover) can be held too.
    MouseArea {
      id: ccbHold
      anchors.fill: parent
      enabled: ccb.holdable
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: function(m) { if (m.button === Qt.RightButton) ccb.secondaryClicked() }
      pressAndHoldInterval: root.ccHoldMs
      cursorShape: root.ccDragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
      onPressAndHold: function(m) { root.ccHold(ccbHold, m) }
      onPositionChanged: function(m) { root.ccMove(ccbHold, m) }
      onReleased: root.ccRelease()
      onCanceled: root.ccRelease()
    }
    ColumnLayout {
      id: ccbBody
      x: Style.space(12)
      y: Style.space(12)
      width: parent.width - Style.space(12) * 2
      spacing: Style.space(8)
    }
  }
  // A switch with its state written under it; "more" adds a way into its panel.
  component CcTile: Rectangle {
    id: cct
    property string glyph: ""
    property string label: ""
    property string status: ""
    property bool on: false
    property bool more: false
    // Carried on its own (rather than lifting its block) when set.
    property bool carry: false
    property bool carrying: false
    signal activated()
    signal moreActivated()
    signal carryStart(real x, real y)
    signal carryMove(real x, real y)
    signal carryEnd()
    implicitHeight: 54
    radius: 14
    color: cctArea.containsMouse ? Util.alpha(root.barForeground, 0.08) : Util.alpha(root.barForeground, 0.04)
    Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    scale: cctArea.pressed ? Ix.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    MouseArea {
      id: cctArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: root.ccDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
      // Dragging a few pixels, or holding still a moment, picks it up;
      // a plain click still clicks.
      preventStealing: true
      property real pressX: 0
      property real pressY: 0
      property bool carried: false
      onPressed: function(m) { pressX = m.x; pressY = m.y; carried = false }
      onClicked: if (!carried) cct.activated()
      pressAndHoldInterval: root.ccHoldMs
      onPressAndHold: function(m) {
        if (cct.carrying) return
        if (cct.carry) { carried = true; cct.carrying = true; cct.carryStart(m.x, m.y) }
        else root.ccHold(cctArea, m)
      }
      onPositionChanged: function(m) {
        if (pressed && cct.carry && !cct.carrying
            && Math.abs(m.x - pressX) + Math.abs(m.y - pressY) > 6) {
          carried = true
          cct.carrying = true
          // (lifted)
          cct.carryStart(pressX, pressY)
        }
        if (cct.carrying) cct.carryMove(m.x, m.y)
        else root.ccMove(cctArea, m)
      }
      onReleased: {
        if (cct.carrying) { cct.carrying = false; cct.carryEnd() }
        else root.ccRelease()
      }
      onCanceled: {
        if (cct.carrying) { cct.carrying = false; cct.carryEnd() }
        else root.ccRelease()
      }
    }
    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)
      Rectangle {
        implicitWidth: 36
        implicitHeight: 36
        radius: 18
        color: cct.on ? Tone.accent : Util.alpha(root.barForeground, 0.10)
        Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
        Text {
          anchors.centerIn: parent
          text: cct.glyph
          font.family: root.fontFamily
          font.pixelSize: 17
          color: cct.on ? Tone.bar.background : root.barForeground
        }
      }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: 1
        Text {
          Layout.fillWidth: true
          text: cct.label
          elide: Text.ElideRight
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          color: root.barForeground
        }
        Text {
          Layout.fillWidth: true
          text: cct.status
          elide: Text.ElideRight
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: Util.alpha(root.barForeground, 0.6)
        }
      }
      IslandIconButton {
        visible: cct.more
        glyph: "\u{F0142}"
        label: cct.label + " settings"
        onActivated: cct.moreActivated()
      }
    }
    Accessible.role: Accessible.Button
    Accessible.name: cct.label
    Accessible.description: cct.status
    Accessible.checkable: true
    Accessible.checked: cct.on
    Accessible.onPressAction: cct.activated()
  }
  // A round action.
  component CcRound: Rectangle {
    id: ccr
    property string glyph: ""
    property string label: ""
    // "+" or "−" in a corner, while editing.
    property string badge: ""
    property bool holdable: true
    property bool faint: false
    property bool carry: false
    property bool carrying: false
    signal activated()
    signal carryStart(real x, real y)
    signal carryMove(real x, real y)
    signal carryEnd()
    implicitWidth: 44
    implicitHeight: 44
    radius: 22
    color: ccrArea.containsMouse ? Util.alpha(root.barForeground, 0.14) : Util.alpha(root.barForeground, ccr.faint ? 0.0 : 0.07)
    border.width: ccr.faint ? 1 : 0
    border.color: Util.alpha(root.barForeground, 0.16)
    Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    scale: ccrArea.pressed ? Ix.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    Text {
      anchors.centerIn: parent
      text: ccr.glyph
      font.family: root.fontFamily
      font.pixelSize: 17
      color: Util.alpha(root.barForeground, ccr.faint ? 0.6 : 1)
    }
    Rectangle {
      visible: ccr.badge.length > 0
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.rightMargin: -3
      anchors.topMargin: -3
      width: 18
      height: 18
      radius: 9
      color: ccr.badge === "+" ? Tone.accent : Util.alpha(root.barForeground, 0.85)
      Text {
        anchors.centerIn: parent
        text: ccr.badge
        font.family: root.fontFamily
        font.pixelSize: 13
        font.weight: Font.Bold
        color: Tone.bar.background
      }
    }
    MouseArea {
      id: ccrArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: root.ccDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
      // Dragging a few pixels, or holding still a moment, picks it up;
      // a plain click still clicks.
      preventStealing: true
      property real pressX: 0
      property real pressY: 0
      property bool carried: false
      onPressed: function(m) { pressX = m.x; pressY = m.y; carried = false }
      onClicked: if (!carried) ccr.activated()
      pressAndHoldInterval: root.ccHoldMs
      onPressAndHold: function(m) {
        if (ccr.carrying) return
        if (ccr.carry) { carried = true; ccr.carrying = true; root.hideTooltip(ccr); ccr.carryStart(m.x, m.y) }
        else if (ccr.holdable) root.ccHold(ccrArea, m)
        else ccr.activated()
      }
      onPositionChanged: function(m) {
        if (pressed && ccr.carry && !ccr.carrying
            && Math.abs(m.x - pressX) + Math.abs(m.y - pressY) > 6) {
          carried = true
          ccr.carrying = true
          root.hideTooltip(ccr)
          ccr.carryStart(pressX, pressY)
        }
        if (ccr.carrying) ccr.carryMove(m.x, m.y)
        else root.ccMove(ccrArea, m)
      }
      onReleased: {
        if (ccr.carrying) { ccr.carrying = false; ccr.carryEnd() }
        else root.ccRelease()
      }
      onCanceled: {
        if (ccr.carrying) { ccr.carrying = false; ccr.carryEnd() }
        else root.ccRelease()
      }
      onContainsMouseChanged: if (containsMouse) root.showTooltip(ccr, ccr.label); else root.hideTooltip(ccr)
    }
    Accessible.role: Accessible.Button
    Accessible.name: ccr.label
    Accessible.onPressAction: ccr.activated()
  }
  component IslandIconButton: Item {
    id: iconButton
    property string glyph: ""
    property string label: ""
    signal activated()
    implicitWidth: 28
    implicitHeight: 28
    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: iconArea.containsMouse ? Util.alpha(root.barForeground, 0.16) : "transparent"
      Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    }
    Text {
      anchors.centerIn: parent
      text: iconButton.glyph
      font.family: root.fontFamily
      font.pixelSize: 16
      color: root.barForeground
    }
    MouseArea {
      id: iconArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: iconButton.activated()
    }
    Accessible.role: Accessible.Button
    Accessible.name: iconButton.label
    Accessible.onPressAction: iconButton.activated()
  }
  readonly property bool islandCardShown: island && islandCard && islandCardPlayer !== null
  readonly property int islandTimeSize: Math.min(islandPanelRoom - 2, Math.ceil(islandTimeBody.implicitHeight + Style.space(14) * 2))
  readonly property int islandExtraSize: islandShowing === "panel" ? islandPanelAcross
    : islandShowing === "note" ? islandNoteSize
    : (islandShowing === "time" ? islandTimeSize : islandCardSize)
  // While an edge is dragged, the size being shown: the length in pixels
  // (smooth, not in whole-percent steps) and the thickness. After release
  // they hold until the saved config says the same, so the bar never snaps
  // back to the old size while the write goes round.
  property real liveLength: -1
  property int liveHeight: -1
  property bool resizeHeld: false
  readonly property bool resizing: liveLength >= 0 || liveHeight >= 0
  // What was saved, waiting to come back from the config.
  property real pendingWidthPercent: -1
  property int pendingHeight: -1
  // The space reserved for the bar is frozen during a drag: changing it
  // on every move would make Hyprland re-tile every window each time.
  property int frozenReserve: -1

  readonly property real configWidthPercent: {
    var w = Number(barConfig && barConfig.widthPercent)
    return isFinite(w) && w >= 15 && w <= 100 ? Math.round(w * 10) / 10 : 100
  }
  readonly property int configHeight: {
    var h = Number(barConfig && barConfig.height)
    return isFinite(h) && h > 0 ? Math.round(h) : 0
  }
  readonly property real configIslandWidth: {
    var w = Number(barConfig && barConfig.islandWidth)
    return isFinite(w) ? Math.max(0, Math.min(100, w)) : 0
  }
  // The Width slider's live value (from Bar.qml), held after it is let go
  // until the saved size arrives, so the bar never jumps back.
  property real previewPercent: -1
  property real heldPreview: -1
  onPreviewPercentChanged: {
    if (previewPercent >= 0) { heldPreview = previewPercent; previewHold.stop() }
    else if (heldPreview >= 0) previewHold.restart()
  }
  onConfigIslandWidthChanged: if (previewPercent < 0) heldPreview = -1
  Timer { id: previewHold; interval: 1500; onTriggered: root.heldPreview = -1 }
  readonly property real widthPercent: liveLength >= 0 && barWindow && barWindow.screenLength > 0
    ? Math.max(15, Math.min(100, liveLength / barWindow.screenLength * 100))
    : (!island && heldPreview >= 0 ? Math.max(15, heldPreview) : configWidthPercent)
  // The Island is never shorter than what it holds; this only stretches it.
  readonly property real islandWidthPercent: island && heldPreview >= 0 ? heldPreview : configIslandWidth
  readonly property int requestedHeight: liveHeight >= 0 ? liveHeight : configHeight

  function beginResize() {
    resizeTimeout.stop()
    pendingWidthPercent = -1
    pendingHeight = -1
    if (frozenReserve < 0) frozenReserve = reservedThickness
  }
  function releaseLive() {
    resizeTimeout.stop()
    liveLength = -1
    liveHeight = -1
    pendingWidthPercent = -1
    pendingHeight = -1
    frozenReserve = -1
  }
  // Let go of the live size once the config has caught up.
  function settleResize() {
    if (!resizing) return
    var widthDone = pendingWidthPercent < 0 || Math.abs(configWidthPercent - pendingWidthPercent) < 0.05
    var heightDone = pendingHeight < 0 || configHeight === pendingHeight
    if (widthDone && heightDone) releaseLive()
  }
  onConfigWidthPercentChanged: {
    settleResize()
    if (previewPercent < 0) heldPreview = -1
  }
  onConfigHeightChanged: settleResize()
  Timer { id: resizeTimeout; interval: 1500; onTriggered: root.releaseLive() }

  // Writes a size dragged out on the bar's edges. Displays that shared this
  // bar's size before the drag keep sharing it.
  function commitResize(widthPercent, height) {
    if (widthPercent < 0 && height < 0) { releaseLive(); return }
    pendingWidthPercent = widthPercent >= 0 ? Math.round(widthPercent * 10) / 10 : -1
    pendingHeight = height
    // Already what the config says: nothing to wait for.
    if ((pendingWidthPercent < 0 || Math.abs(configWidthPercent - pendingWidthPercent) < 0.05)
        && (pendingHeight < 0 || configHeight === pendingHeight)) { releaseLive(); return }
    resizeTimeout.restart()
    if (!targetScreenName || !root.shell || typeof root.shell.mutateShellConfig !== "function") { releaseLive(); return }
    var name = targetScreenName
    var newW = pendingWidthPercent, newH = pendingHeight
    root.shell.mutateShellConfig(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      if (!config.bar.monitors || typeof config.bar.monitors !== "object") config.bar.monitors = {}
      var rows = config.bar.monitors
      var mine = rows[name] && typeof rows[name] === "object" ? rows[name] : null
      var oldW = mine ? Number(mine.width) || 100 : 100
      var oldH = mine ? Number(mine.height) || 0 : 0
      var targets = [name]
      for (var i = 0; i < Quickshell.screens.length; i++) {
        var other = String(Quickshell.screens[i].name || "")
        if (!other || other === name) continue
        var row = rows[other]
        if (row && typeof row === "object" && (Number(row.width) || 100) === oldW && (Number(row.height) || 0) === oldH)
          targets.push(other)
      }
      for (var j = 0; j < targets.length; j++) {
        var r = rows[targets[j]]
        if (!r || typeof r !== "object") r = {
          enabled: true, position: root.position, background: root.backgroundMode,
          style: root.barStyle, contentSize: 0
        }
        if (newW >= 0) r.width = newW
        if (newH >= 0) r.height = newH
        rows[targets[j]] = r
      }
    })
  }
  readonly property int baseBarSize: vertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal
  readonly property int barSize: requestedHeight > 0 ? Math.max(baseBarSize, Math.min(80, requestedHeight)) : baseBarSize
  readonly property int outerGap: !island && (barStyle === "pill" || (backgroundMode !== "transparent" && widthPercent < 100))
    ? Math.round(Style.space(8)) : 0
  readonly property int panelThickness: barSize + outerGap
  // The layer surface is always this thick (the bar is drawn inside it and
  // the rest is transparent and click-through), so changing the bar's height
  // or style animates in place instead of resizing the surface.
  readonly property int maxPanelThickness: island
    // Fixed, so nothing that drops out ever resizes (and so re-maps) it:
    // deep enough for the tallest panel a widget hangs from it.
    ? Math.max(80 + Math.round(Style.space(8)), barSize + islandPanelRoom + 2)
    : 80 + Math.round(Style.space(8))
  readonly property int reservedThickness: barHidden || !targetScreen ? 0
    : (frozenReserve >= 0 ? frozenReserve : panelThickness)

  property bool barReady: false
  Component.onCompleted: {
    syncLayoutFromConfig()
    barReady = true
  }

  Timer {
    id: barCompensateTimer
    interval: 85
    repeat: false
    onTriggered: {
      var mon = root.targetScreenName
      if (!mon || !/^[A-Za-z0-9_.:-]+$/.test(mon)) return
      Quickshell.execDetached([
        "hyprctl", "eval",
        "if o.omagami_compensate_bar then o.omagami_compensate_bar(\"" + mon + "\") end"
      ])
    }
  }

  function scheduleFrameCompensation() {
    if (barReady && targetScreenName)
      barCompensateTimer.restart()
  }

  onPositionChanged: scheduleFrameCompensation()
  onReservedThicknessChanged: scheduleFrameCompensation()
  onBarHiddenChanged: scheduleFrameCompensation()

  readonly property string fontFamily: Style.font.family
  readonly property int iconSize: Style.bar.iconSize
  readonly property int iconSlot: Style.bar.iconSlot
  readonly property int statusSlot: Style.bar.statusSlot
  readonly property bool transparent: backgroundMode === "transparent"
  readonly property bool glassy: backgroundMode === "blur"
  readonly property bool foregroundAnimationEnabled: true
  readonly property bool traySectionDragActive: !!dragSource && !dragSource.hostsTray && (dragSource.region === "tray" || dragNearTray)
  readonly property bool traySectionPopoutOpen: {
    if (!activePopout) return false
    for (var i = 0; i < loadedWidgets.length; i++) {
      var entry = loadedWidgets[i]
      if (entry && entry.region === "tray" && entry.item === activePopout) return true
    }
    return false
  }

  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  WatchedFile {
    id: omagamiSettingsFile
    path: root.configHome + "/omagami/settings.json"
  }
  WatchedFile {
    id: omagamiGlassFile
    path: root.configHome + "/omagami/glass"
  }
  readonly property var omagamiSettings: {
    try {
      var parsed = JSON.parse(String(omagamiSettingsFile.text || ""))
      return parsed && typeof parsed === "object" ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }
  readonly property bool omagamiGlass: {
    var raw = String(omagamiGlassFile.text || "").trim()
    if (raw === "off") return false
    if (omagamiSettings.glass === false) return false
    return true
  }
  readonly property real omagamiGlassOpacity: {
    var v = Number(omagamiSettings.glassOpacity)
    return isFinite(v) ? Math.max(0.15, Math.min(1.0, v / 100.0)) : 0.78
  }
  readonly property int omagamiBlurStrength: {
    var v = Number(omagamiSettings.blurStrength)
    return isFinite(v) ? Math.max(0, Math.min(100, Math.round(v))) : 50
  }
  readonly property real omagamiAccentTint: {
    var v = Number(omagamiSettings.accentTint)
    return isFinite(v) ? Math.max(0.0, Math.min(0.5, v / 100.0)) : 0.15
  }

  property color foreground: Tone.bar.text
  property color barForeground: Tone.bar.text
  property color background: Tone.bar.background
  property color urgent: Tone.bar.active
  readonly property color accentColor: Tone.accent
  readonly property color glassBackground: {
    var t = omagamiGlass ? omagamiAccentTint : 0.0
    var r = background.r * (1.0 - t) + accentColor.r * t
    var g = background.g * (1.0 - t) + accentColor.g * t
    var b = background.b * (1.0 - t) + accentColor.b * t
    var a = omagamiGlass ? omagamiGlassOpacity : 1.0
    return Qt.rgba(r, g, b, a)
  }
  readonly property color surfaceColor: transparent ? "transparent" : (glassy ? glassBackground : background)

  Behavior on barForeground { ColorAnimation { duration: Style.duration(Ix.medium); easing.type: Easing.OutCubic } }
  Behavior on background { ColorAnimation { duration: Style.duration(Ix.medium); easing.type: Easing.OutCubic } }
  Behavior on urgent { ColorAnimation { duration: Style.duration(Ix.medium); easing.type: Easing.OutCubic } }

  // Memoized per-section layout keyed by stable poolKey so appearance or edge
  // changes never trigger Repeater teardown or widget remounts.
  property string _layoutSignature: ""
  property var layoutConfig: ({ left: [], centerBegin: [], center: [], centerEnd: [], right: [], tray: [] })
  property var layoutKeys: ({ left: [], centerBegin: [], center: [], centerEnd: [], right: [], tray: [], _activeKeys: ({}) })
  property var layoutEntries: ({})

  function syncLayoutFromConfig() {
    var src = barConfig && barConfig.layout && typeof barConfig.layout === "object"
      ? barConfig.layout : ({})
    var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
    var out = ({})
    var hasOmagami = false
    for (var i = 0; i < sections.length; i++) {
      var name = sections[i]
      var arr = Array.isArray(src[name]) ? src[name].slice() : []
      var cleaned = []
      for (var j = 0; j < arr.length; j++) {
        var id = entryId(arr[j])
        if (!id || isHiddenBarId(id) || canonicalWidgetId(id) === "omagami.widget") continue
        if (canonicalWidgetId(id) === "omagami.bar") hasOmagami = true
        cleaned.push(arr[j])
      }
      out[name] = cleaned
    }
    if (!hasOmagami) {
      var left = out.left.slice()
      var firstId = left.length > 0 ? entryId(left[0]) : ""
      var insertAt = (firstId === "omarchy.menu" || firstId.endsWith(".menu")) ? 1 : 0
      left.splice(insertAt, 0, { id: "omagami.bar" })
      out.left = left
    }

    var sig = JSON.stringify(out)
    if (sig === _layoutSignature) return
    _layoutSignature = sig

    var counts = ({})
    var keys = ({})
    var activeKeys = ({})
    var allList = []
    var entries = ({})
    for (var s = 0; s < sections.length; s++) {
      var secName = sections[s]
      var list = out[secName]
      var keyList = []
      for (var k = 0; k < list.length; k++) {
        var cid = canonicalWidgetId(entryId(list[k]))
        if (!cid) continue
        var occ = counts[cid] || 0
        counts[cid] = occ + 1
        var pKey = cid + "#" + occ
        activeKeys[pKey] = true
        allList.push(pKey)
        entries[pKey] = list[k]
        keyList.push(pKey)
      }
      keys[secName] = keyList
    }
    allList.sort()
    keys._activeKeys = activeKeys
    keys.allList = allList

    if (dragSource) clearDrag()
    layoutEntries = entries
    layoutConfig = out
    layoutKeys = keys
  }

  onBarConfigChanged: syncLayoutFromConfig()

  readonly property bool allMainWidgetsReady: {
    if (_layoutSignature === "") return false
    var _rev = barWidgetRegistry ? barWidgetRegistry.revision : -1
    var widgets = barWidgetRegistry ? barWidgetRegistry.widgets : null
    var omagamiComp = omagamiWidgetComponent
    var sections = ["left", "centerBegin", "center", "centerEnd", "right"]
    for (var s = 0; s < sections.length; s++) {
      var keys = layoutKeys[sections[s]] || []
      for (var i = 0; i < keys.length; i++) {
        var entry = layoutEntries[keys[i]]
        var canon = canonicalWidgetId(entryId(entry))
        if (!canon) continue
        var hasComp = (widgets && widgets[canon] && widgets[canon].component)
          || ((canon === "omagami.bar" || isWorkspacesId(canon)) && !!omagamiComp)
        if (!hasComp) return false
      }
    }
    return true
  }

  property var activePopout: null
  property var popoutCard: null
  property var clickTargets: []
  property var loadedWidgets: []
  property var dragSlots: []
  property var dragSource: null
  property var dragTarget: null
  property bool dragNearTray: false
  property bool dragRemoveArmed: false
  property url dragImageUrl: ""
  property real dragSceneX: 0
  property real dragSceneY: 0
  property real dragScreenX: 0
  property real dragScreenY: 0
  property real dragOffsetX: 0
  property real dragOffsetY: 0
  property real dragGhostWidth: 0
  property real dragGhostHeight: 0
  readonly property real dragRemoveDistance: Style.space(48)
  property var pluginBarApis: ({})
  property var tooltipTarget: null
  property string tooltipText: ""
  property bool tooltipShown: false

  // The drawn bar in this display's coordinates (follows its animations).
  readonly property var barRect: {
    if (!targetScreen || barHidden) return null
    var ox = barWindow.surfaceEdge === "right" ? Math.max(0, targetScreen.width - barWindow.width) : 0
    var oy = barWindow.surfaceEdge === "bottom" ? Math.max(0, targetScreen.height - barWindow.height) : 0
    return { x: ox + barSurface.x, y: oy + barSurface.y, w: barSurface.width, h: barSurface.height,
             edge: barWindow.surfaceEdge }
  }

  readonly property var screenBarSizes: {
    var map = ({})
    if (targetScreenName) map[targetScreenName] = reservedThickness
    return map
  }

  function barSizeFor(screenName) {
    // On the Island a panel hangs from the island's own edge.
    if (island) return barSize
    if (screenName && screenName === targetScreenName) return reservedThickness
    return barSize
  }

  function entryId(entry) {
    if (typeof entry === "string") return entry
    if (entry && typeof entry === "object" && entry.id !== undefined) return String(entry.id)
    return ""
  }

  function entrySettings(entry) {
    if (!entry || typeof entry !== "object") return ({})
    var copy = ({})
    for (var k in entry) {
      if (k !== "id") copy[k] = entry[k]
    }
    return copy
  }

  function canonicalWidgetId(id) {
    var s = String(id || "")
    if (!s) return ""
    return s.indexOf(".") !== -1 ? s : ("omarchy." + s)
  }

  function resolveWidgetComponent(id) {
    var canon = canonicalWidgetId(id)
    var widgets = barWidgetRegistry ? barWidgetRegistry.widgets : null
    if (widgets && widgets[canon] && widgets[canon].component)
      return widgets[canon].component
    if ((canon === "omagami.bar" || isWorkspacesId(canon)) && root.omagamiWidgetComponent)
      return root.omagamiWidgetComponent
    return null
  }

  function isFirstParty(id) {
    var canon = canonicalWidgetId(id)
    if (!barWidgetRegistry || typeof barWidgetRegistry.metadataFor !== "function")
      return canon.indexOf("omarchy.") === 0
    var meta = barWidgetRegistry.metadataFor(canon)
    return !!(meta && meta.firstParty === true)
  }

  Component {
    id: pluginBarApiComponent
    PluginBarApi {}
  }

  function pluginBarApiFor(pluginId, moduleName) {
    var key = String(pluginId || moduleName || "")
    var pluginShell = null
    if (key === "omagami.bar")
      pluginShell = root.shell
    else if (root.shell && typeof root.shell.pluginShellForBarWidget === "function")
      pluginShell = root.shell.pluginShellForBarWidget(key)
    else if (root.shell && typeof root.shell.pluginShellForBarEntry === "function")
      pluginShell = root.shell.pluginShellForBarEntry(key, moduleName)

    if (pluginBarApis[key]) {
      pluginBarApis[key].shell = pluginShell
      return pluginBarApis[key]
    }

    var api = pluginBarApiComponent.createObject(root, {
      pluginId: key,
      moduleName: String(moduleName || ""),
      shell: pluginShell,
      _showTooltip: function(target, text) { root.showTooltip(target, text) },
      _hideTooltip: function(target) { root.hideTooltip(target) },
      _registerClickTarget: function(target) { root.registerClickTarget(target) },
      _unregisterClickTarget: function(target) { root.unregisterClickTarget(target) },
      _requestPopout: function(owner) { root.requestPopout(owner) },
      _releasePopout: function(owner) { root.releasePopout(owner) },
      _notePopoutCard: function(card) { root.notePopoutCard(card) },
      _popoutCardFor: function(owner) { return root.popoutCardFor(owner) },
      _switchPanelFrom: function(owner, dir) { return root.switchPanelFrom(owner, dir) },
      _targetBelongsToWindow: function(target, win) { return root.targetBelongsToWindow(target, win) },
      _moduleWidgets: function(id) { return root.moduleWidgets(id) },
      _run: function(cmd) { root.run(cmd) }
    })
    api.foreground = Qt.binding(function() { return root.foreground })
    api.barForeground = Qt.binding(function() { return root.barForeground })
    api.background = Qt.binding(function() { return root.background })
    api.urgent = Qt.binding(function() { return root.urgent })
    api.fontFamily = Qt.binding(function() { return root.fontFamily })
    api.position = Qt.binding(function() { return root.position })
    api.vertical = Qt.binding(function() { return root.vertical })
    api.barHidden = Qt.binding(function() { return root.barHidden })
    api.sessionLocked = Qt.binding(function() { return root.sessionLocked })
    api.barSize = Qt.binding(function() { return root.barSize })
    api.transparent = Qt.binding(function() { return root.transparent })
    api.foregroundAnimationEnabled = Qt.binding(function() { return root.foregroundAnimationEnabled })
    api.traySectionDragActive = Qt.binding(function() { return root.traySectionDragActive })
    api.traySectionPopoutOpen = Qt.binding(function() { return root.traySectionPopoutOpen })
    api.layoutConfig = Qt.binding(function() { return JSON.parse(JSON.stringify(root.layoutConfig || {})) })
    api.activePopout = Qt.binding(function() { return root.activePopout })
    api.clickTargets = Qt.binding(function() { return root.clickTargets })
    pluginBarApis[key] = api
    return api
  }

  function registerWidget(entry) {
    loadedWidgets = loadedWidgets.concat([entry])
  }

  function unregisterWidget(entry) {
    loadedWidgets = loadedWidgets.filter(function(w) { return w !== entry })
  }

  function ownWidgets(pluginId) {
    var canon = canonicalWidgetId(pluginId)
    var out = []
    for (var i = 0; i < loadedWidgets.length; i++) {
      var w = loadedWidgets[i]
      if (w && w.item && w.canonId === canon) out.push(w.item)
    }
    return out
  }

  function moduleWidgets(pluginId) {
    if (typeof joinedWidgets === "function") return joinedWidgets(pluginId)
    return ownWidgets(pluginId)
  }

  function showTooltip(target, text) {
    var clean = String(text || "").trim()
    if (!target || !clean) { hideTooltip(target); return }
    tooltipTarget = target
    tooltipText = clean
    tooltipDelay.restart()
  }

  function hideTooltip(target) {
    if (target && tooltipTarget && tooltipTarget !== target) return
    tooltipDelay.stop()
    tooltipShown = false
    tooltipTarget = null
    tooltipText = ""
  }

  Timer {
    id: tooltipDelay
    interval: 320
    onTriggered: {
      if (root.tooltipTarget && root.tooltipText !== "" && !root.activePopout)
        root.tooltipShown = true
    }
  }

  // Dismisses stranded tooltips if the hovered target hides or collapses under the pointer.
  Timer {
    id: tooltipWatchdog
    interval: 150
    repeat: true
    running: root.tooltipShown && root.tooltipTarget !== null
    onTriggered: {
      var t = root.tooltipTarget
      if (!t || !t.visible || t.opacity === 0
          || ("tooltipHovered" in t && t.tooltipHovered === false)
          || root.activePopout) {
        root.hideTooltip(null)
      }
    }
  }

  function registerClickTarget(target) {
    if (!target || clickTargets.indexOf(target) !== -1) return
    clickTargets = clickTargets.concat([target])
  }

  function unregisterClickTarget(target) {
    clickTargets = clickTargets.filter(function(t) { return t !== target })
  }

  function registerDragSlot(slot) {
    if (!slot || dragSlots.indexOf(slot) !== -1) return
    dragSlots = dragSlots.concat([slot])
  }

  function unregisterDragSlot(slot) {
    dragSlots = dragSlots.filter(function(s) { return s !== slot })
    if (dragSource === slot) clearDrag()
  }

  function moduleTargetClickable(target) {
    return !!target && target.visible === true && target.enabled === true
      && target.opacity > 0 && typeof target.triggerPress === "function"
      && target.interactive !== false && target.pressable !== false
      && target.concealed !== true
  }

  function moduleClickTargetAt(slot, localX, localY) {
    for (var i = clickTargets.length - 1; i >= 0; i--) {
      var target = clickTargets[i]
      if (!moduleTargetClickable(target)) continue
      if (Util.itemContainsPoint(target, slot, localX, localY)) return target
    }
    if (slot && moduleTargetClickable(slot.item)) return slot.item
    return null
  }

  function pressModuleClickTarget(slot, button, localX, localY) {
    var target = moduleClickTargetAt(slot, localX, localY)
    if (!target) return false
    target.triggerPress(button)
    return true
  }

  function clearDrag() {
    dragSource = null
    dragTarget = null
    dragNearTray = false
    dragRemoveArmed = false
    dragImageUrl = ""
    dragSceneX = 0
    dragSceneY = 0
    dragScreenX = 0
    dragScreenY = 0
    dragOffsetX = 0
    dragOffsetY = 0
    dragGhostWidth = 0
    dragGhostHeight = 0
    barWindow.lockedLength = 0
  }

  // ---- Whole-bar drag: grab empty bar space and drop toward any edge.
  property bool barDragActive: false
  property string barDragEdge: ""
  property real barDragScreenX: 0
  property real barDragScreenY: 0

  function nearestEdge(px, py) {
    if (!targetScreen) return position
    var w = targetScreen.width, h = targetScreen.height
    // Measured as a share of the screen, so the long sides of a wide display
    // do not win every drop.
    var d = { top: py / h, bottom: (h - py) / h, left: px / w, right: (w - px) / w }
    var best = "top"
    for (var k in d) if (d[k] < d[best]) best = k
    return best
  }

  function updateBarDrag(scenePoint) {
    var pt = windowScreenPoint(scenePoint)
    barDragScreenX = pt.x
    barDragScreenY = pt.y
    barDragEdge = nearestEdge(pt.x, pt.y)
  }

  function commitBarDrag() {
    var edge = barDragEdge
    barDragActive = false
    barDragEdge = ""
    if (!edge || !targetScreenName) return
    // The Island also takes the spot along the edge where it was let go.
    var islandOff = -1
    if (island && targetScreen) {
      var o = edge === "top" || edge === "bottom" ? barDragScreenX / targetScreen.width : barDragScreenY / targetScreen.height
      o = Math.max(0, Math.min(1, o))
      islandOff = Math.abs(o - 0.5) < 0.04 ? 0.5 : Math.round(o * 1000) / 1000
    }
    if (edge === position && (islandOff < 0 || Math.abs(islandOff - islandOffset) < 0.001)) return
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    var name = targetScreenName
    root.shell.mutateShellConfig(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      if (!config.bar.monitors || typeof config.bar.monitors !== "object") config.bar.monitors = {}
      var row = config.bar.monitors[name]
      if (!row || typeof row !== "object") row = {
        enabled: true, width: 100, height: 0, background: root.backgroundMode,
        style: root.barStyle, contentSize: 0
      }
      row.position = edge
      if (islandOff >= 0) row.islandOffset = islandOff
      config.bar.monitors[name] = row
      // One display: keep the host's own bar edge in step too.
      if (Quickshell.screens.length <= 1) config.bar.position = edge
    })
  }

  function windowScreenPoint(scenePoint) {
    var x = scenePoint ? scenePoint.x : 0
    var y = scenePoint ? scenePoint.y : 0
    if (!targetScreen) return { x: x, y: y }
    if (position === "bottom") y += Math.max(0, targetScreen.height - barWindow.height)
    else if (position === "right") x += Math.max(0, targetScreen.width - barWindow.width)
    return { x: x, y: y }
  }

  function distanceOutsideBar(scenePoint) {
    if (!scenePoint) return 0
    var left = barSurface.x
    var top = barSurface.y
    var right = left + barSurface.width
    var bottom = top + barSurface.height
    var dx = scenePoint.x < left ? left - scenePoint.x : (scenePoint.x > right ? scenePoint.x - right : 0)
    var dy = scenePoint.y < top ? top - scenePoint.y : (scenePoint.y > bottom ? scenePoint.y - bottom : 0)
    return Math.hypot(dx, dy)
  }

  function beginDrag(sourceSlot, pressX, pressY) {
    if (!sourceSlot) return
    hideTooltip(null)
    closeActivePopout()
    var item = sourceSlot.item
    if (item && (item.opened === true || item.panelOpen === true) && typeof item.close === "function")
      item.close()
    barWindow.lockedLength = Math.ceil(root.vertical ? barSurface.height : barSurface.width)
    dragNearTray = (sourceSlot.region === "tray")
    dragSource = sourceSlot
    dragTarget = null
    dragRemoveArmed = false
    dragOffsetX = pressX
    dragOffsetY = pressY
    dragGhostWidth = Math.max(1, Math.ceil(sourceSlot.itemW))
    dragGhostHeight = Math.max(1, Math.ceil(sourceSlot.itemH))
    dragImageUrl = ""
    if (item && typeof item.grabToImage === "function") {
      item.grabToImage(function(result) {
        if (root.dragSource !== sourceSlot || !result || !result.url) return
        root.dragImageUrl = result.url
      }, Qt.size(dragGhostWidth, dragGhostHeight))
    }
  }

  // The workspaces slot is drawn by Omagami's own workspace strip, as a bar
  // element of its own. Other workspace widgets are still hidden.
  function isWorkspacesId(id) {
    return canonicalWidgetId(id) === "omarchy.workspaces"
  }
  function isHiddenBarId(id) {
    var canon = canonicalWidgetId(id)
    return canon === "yakumy.station" || (canon !== "omarchy.workspaces" && canon.endsWith(".workspaces"))
  }
  // Whether the layout gives the workspaces their own element; if not, the
  // Omagami mark carries them, so they never go missing.
  readonly property bool hasWorkspacesEntry: {
    var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
    for (var s = 0; s < sections.length; s++) {
      var keys = layoutKeys[sections[s]] || []
      for (var i = 0; i < keys.length; i++)
        if (isWorkspacesId(entryId(layoutEntries[keys[i]]))) return true
    }
    return false
  }
  function omagamiPartFor(canon) {
    if (isWorkspacesId(canon)) return "spaces"
    if (canon === "omagami.bar") return hasWorkspacesEntry ? "mark" : "both"
    return ""
  }

  function visibleToRawIndex(rawList, visualIndex) {
    var seen = 0
    for (var i = 0; i < rawList.length; i++) {
      var id = entryId(rawList[i])
      if (!id || isHiddenBarId(id)) continue
      if (seen === visualIndex) return i
      seen++
    }
    return rawList.length
  }

  function trayDrawerSceneRect(traySlot) {
    if (!traySlot || !traySlot.hostsTray || !traySlot.item) return null
    var shown = traySlot.traySectionNow()
    try {
      var pad = Style.space(6)
      if (shown) {
        var origin = traySlot.item.mapToItem(barWindow.contentItem, shown.x, shown.y)
        return {
          x: origin.x - pad,
          y: origin.y - pad,
          width: Math.max(Style.space(28), shown.width + pad * 2),
          height: Math.max(Style.space(28), shown.height + pad * 2)
        }
      }
      if (traySlot.item.drawerOpen === true) {
        var fallbackOrigin = traySlot.item.mapToItem(barWindow.contentItem, 0, 0)
        return {
          x: fallbackOrigin.x,
          y: fallbackOrigin.y,
          width: Math.max(Style.space(28), traySlot.itemW),
          height: Math.max(Style.space(28), traySlot.itemH)
        }
      }
      return null
    } catch (e) {
      return null
    }
  }

  function indicatorForSlot(slot, after) {
    if (!slot) return null
    try {
      var pt = slot.mapToItem(barSurface, 0, 0)
      if (root.vertical) {
        var iy = after ? (pt.y + slot.height) : pt.y
        return { x: Style.space(4), y: Math.max(Style.space(2), Math.min(barSurface.height - Style.space(4), iy - 1)), w: Math.max(Style.space(12), barSurface.width - Style.space(8)), h: 2 }
      }
      var ix = after ? (pt.x + slot.width) : pt.x
      return { x: Math.max(Style.space(2), Math.min(barSurface.width - Style.space(4), ix - 1)), y: Style.space(4), w: 2, h: Math.max(Style.space(12), barSurface.height - Style.space(8)) }
    } catch (e) {
      return null
    }
  }

  function indicatorForSceneRect(rect) {
    if (!rect) return null
    var bx = rect.x - barSurface.x
    var by = rect.y - barSurface.y
    if (root.vertical) {
      return { x: Style.space(4), y: Math.max(Style.space(2), Math.min(barSurface.height - Style.space(4), by + rect.height / 2 - 1)), w: Math.max(Style.space(12), barSurface.width - Style.space(8)), h: 2 }
    }
    return { x: Math.max(Style.space(2), Math.min(barSurface.width - Style.space(4), bx + rect.width / 2 - 1)), y: Style.space(4), w: 2, h: Math.max(Style.space(12), barSurface.height - Style.space(8)) }
  }

  function computeDropTarget(scenePoint, sourceSlot) {
    if (!scenePoint || !sourceSlot) return null
    if (distanceOutsideBar(scenePoint) >= dragRemoveDistance) return null

    var intoTray = !sourceSlot.hostsTray
    var traySlot = null
    var trayCandidates = []
    var barCandidates = []

    for (var i = 0; i < dragSlots.length; i++) {
      var slot = dragSlots[i]
      if (!slot || !slot.visible || !slot.activeOrientation || slot.itemW <= 0 || slot.itemH <= 0) continue
      if (slot.region === "tray" && !intoTray) continue
      if (intoTray && slot.hostsTray) traySlot = slot
      var pt = null
      try {
        pt = slot.mapToItem(barWindow.contentItem, 0, 0)
      } catch (e) {
        continue
      }
      var row = { slot: slot, region: slot.region, x: pt.x, y: pt.y, w: slot.itemW, h: slot.itemH }
      if (slot.region === "tray") trayCandidates.push(row)
      else barCandidates.push(row)
    }

    var axis = root.vertical ? scenePoint.y : scenePoint.x

    // 1. Check proximity to tray (only open the tray drawer when dragging near it,
    //    so reordering buttons elsewhere never resizes a pill bar).
    if (intoTray && traySlot && traySlot.item) {
      var trayOpen = traySlot.item.drawerOpen === true
      var trayPt = null
      try { trayPt = traySlot.mapToItem(barWindow.contentItem, 0, 0) } catch (e) { trayPt = null }
      if (sourceSlot.region === "tray") {
        dragNearTray = true
      } else if (trayPt) {
        var tLeft = trayPt.x
        var tTop = trayPt.y
        var tRight = tLeft + traySlot.itemW
        var tBottom = tTop + traySlot.itemH
        var tdx = scenePoint.x < tLeft ? (tLeft - scenePoint.x) : (scenePoint.x > tRight ? (scenePoint.x - tRight) : 0)
        var tdy = scenePoint.y < tTop ? (tTop - scenePoint.y) : (scenePoint.y > tBottom ? (scenePoint.y - tBottom) : 0)
        var trayDist = Math.hypot(tdx, tdy)
        if (trayDist <= Style.space(22)) dragNearTray = true
        else if (trayDist >= Style.space(64)) dragNearTray = false
      }

      if (trayOpen) {
        var trayRect = trayDrawerSceneRect(traySlot)
        if (trayRect && scenePoint.x >= trayRect.x && scenePoint.x <= trayRect.x + trayRect.width
            && scenePoint.y >= trayRect.y && scenePoint.y <= trayRect.y + trayRect.height) {
          if (trayCandidates.length > 0) {
            var bestTray = null
            var bestTrayDist = 1e9
            for (var t = 0; t < trayCandidates.length; t++) {
              var tc = trayCandidates[t]
              var tcMid = root.vertical ? (tc.y + tc.h / 2) : (tc.x + tc.w / 2)
              var tDist = Math.abs(axis - tcMid)
              if (tDist < bestTrayDist) { bestTrayDist = tDist; bestTray = tc }
            }
            if (bestTray) {
              if (bestTray.slot === sourceSlot) {
                return { region: "tray", index: sourceSlot.slotIndex, slot: sourceSlot, after: false, home: true, indicator: null }
              }
              var tMid = root.vertical ? (bestTray.y + bestTray.h / 2) : (bestTray.x + bestTray.w / 2)
              var tAfter = (dragTarget && dragTarget.slot === bestTray.slot && Math.abs(axis - tMid) < Style.space(3))
                ? dragTarget.after : (axis >= tMid)
              return {
                region: "tray",
                index: tAfter ? bestTray.slot.slotIndex + 1 : bestTray.slot.slotIndex,
                slot: bestTray.slot,
                after: tAfter,
                home: false,
                indicator: indicatorForSlot(bestTray.slot, tAfter)
              }
            }
          }
          return {
            region: "tray",
            index: 0,
            slot: null,
            after: false,
            home: false,
            indicator: indicatorForSceneRect(trayRect)
          }
        }
      }
    }

    // 2. Nearest non-tray slot along the bar axis.
    if (barCandidates.length === 0) return null
    var best = null
    var bestDist = 1e9
    for (var j = 0; j < barCandidates.length; j++) {
      var c = barCandidates[j]
      var start = root.vertical ? c.y : c.x
      var end = start + (root.vertical ? c.h : c.w)
      var dist = axis < start ? (start - axis) : (axis > end ? (axis - end) : 0)
      if (dist < bestDist) {
        bestDist = dist
        best = c
      }
    }
    if (!best) return null
    if (best.slot === sourceSlot) {
      return {
        region: sourceSlot.region,
        index: sourceSlot.slotIndex,
        slot: sourceSlot,
        after: false,
        home: true,
        indicator: null
      }
    }
    var mid = root.vertical ? (best.y + best.h / 2) : (best.x + best.w / 2)
    var after = (dragTarget && dragTarget.slot === best.slot && Math.abs(axis - mid) < Style.space(3))
      ? dragTarget.after : (axis >= mid)
    return {
      region: best.region,
      index: after ? best.slot.slotIndex + 1 : best.slot.slotIndex,
      slot: best.slot,
      after: after,
      home: false,
      indicator: indicatorForSlot(best.slot, after)
    }
  }

  function updateDrag(sourceSlot, localX, localY) {
    if (!sourceSlot || dragSource !== sourceSlot) return
    var scenePoint = sourceSlot.mapToItem(barWindow.contentItem, localX, localY)
    var screenPoint = windowScreenPoint(scenePoint)
    dragSceneX = scenePoint.x
    dragSceneY = scenePoint.y
    dragScreenX = screenPoint.x
    dragScreenY = screenPoint.y
    var drop = computeDropTarget(scenePoint, sourceSlot)
    dragTarget = drop
    dragRemoveArmed = !drop && distanceOutsideBar(scenePoint) >= dragRemoveDistance
  }

  function normalizeAllSections(config) {
    if (!config.bar || typeof config.bar !== "object") config.bar = {}
    if (!config.bar.layout || typeof config.bar.layout !== "object") config.bar.layout = {}
    var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
    for (var i = 0; i < sections.length; i++) {
      var key = sections[i]
      var src = Array.isArray(config.bar.layout[key]) ? config.bar.layout[key] : []
      var clean = []
      for (var j = 0; j < src.length; j++) {
        var norm = Util.normalizeLayoutEntry(src[j])
        if (norm) clean.push(norm)
      }
      config.bar.layout[key] = clean
    }
  }

  function hasOmagamiInConfig(config) {
    var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
    for (var i = 0; i < sections.length; i++) {
      var list = config.bar.layout[sections[i]]
      for (var j = 0; j < list.length; j++) {
        if (entryId(list[j]) === "omagami.bar") return true
      }
    }
    return false
  }

  function materializeOmagamiIfNeeded(config) {
    if (hasOmagamiInConfig(config)) return
    var left = config.bar.layout.left
    var insertAt = 0
    for (var i = 0; i < left.length; i++) {
      var id = entryId(left[i])
      if (isHiddenBarId(id)) continue
      if (id === "omarchy.menu" || id.endsWith(".menu")) insertAt = i + 1
      break
    }
    left.splice(insertAt, 0, { id: "omagami.bar" })
  }

  function commitDrag() {
    var source = dragSource
    var target = dragTarget
    var armed = dragRemoveArmed
    clearDrag()
    if (!source || !root.shell || typeof root.shell.mutateShellConfig !== "function") return

    var fromRegion = source.region
    var fromIndex = source.slotIndex
    var sourceCanon = source.canonId

    if (armed) {
      root.shell.mutateShellConfig(function(config) {
        normalizeAllSections(config)
        materializeOmagamiIfNeeded(config)
        var list = config.bar.layout[fromRegion]
        var rawIdx = visibleToRawIndex(list, fromIndex)
        if (rawIdx < 0 || rawIdx >= list.length) return
        if (sourceCanon === "omagami.bar" || isWorkspacesId(sourceCanon)) {
          // Tuck Omagami (or its workspaces) into the tray rather than
          // stranding bar controls.
          if (fromRegion !== "tray") {
            var moved = list.splice(rawIdx, 1)[0]
            config.bar.layout.tray.push(moved)
          }
        } else {
          list.splice(rawIdx, 1)
        }
      })
      return
    }

    if (!target || !target.region || target.home === true) return
    var toRegion = target.region
    var toIndex = target.index
    if (fromRegion === toRegion && (toIndex === fromIndex || toIndex === fromIndex + 1)) return

    root.shell.mutateShellConfig(function(config) {
      normalizeAllSections(config)
      if (sourceCanon === "omagami.bar" || fromRegion === "left" || toRegion === "left")
        materializeOmagamiIfNeeded(config)
      var srcList = config.bar.layout[fromRegion]
      var dstList = config.bar.layout[toRegion]
      if (!Array.isArray(srcList) || !Array.isArray(dstList)) return
      var fromRaw = visibleToRawIndex(srcList, fromIndex)
      if (fromRaw < 0 || fromRaw >= srcList.length) return
      var toRaw = visibleToRawIndex(dstList, toIndex)
      var entry = srcList.splice(fromRaw, 1)[0]
      if (fromRegion === toRegion && fromRaw < toRaw) toRaw--
      toRaw = Math.max(0, Math.min(dstList.length, toRaw))
      dstList.splice(toRaw, 0, entry)
    })
  }

  function popoutSectionOf(owner) {
    if (!owner) return ""
    for (var i = 0; i < loadedWidgets.length; i++) {
      var w = loadedWidgets[i]
      if (w && w.item === owner) {
        if (w.region === "centerBegin" || w.region === "center" || w.region === "centerEnd")
          return "center"
        if (w.region === "tray") return "right"
        return w.region
      }
    }
    return ""
  }

  function navigationRegions(region) {
    if (region === "center" || region === "centerBegin" || region === "centerEnd")
      return ["centerBegin", "center", "centerEnd"]
    return [region]
  }

  function isPanelWidget(item) {
    // Omagami's workspaces strip shares the widget but opens no panel.
    if (item && item.part === "spaces") return false
    return !!item && typeof item.open === "function" && typeof item.close === "function"
      && ("opened" in item || "panelOpen" in item)
  }

  function panelNavigationSlots(region) {
    var regions = navigationRegions(String(region || ""))
    var out = []
    for (var r = 0; r < regions.length; r++) {
      var entries = layoutConfig[regions[r]] || []
      for (var i = 0; i < entries.length; i++) {
        var id = canonicalWidgetId(entryId(entries[i]))
        for (var j = 0; j < dragSlots.length; j++) {
          var slot = dragSlots[j]
          if (!slot || !slot.activeOrientation || slot.region !== regions[r] || slot.canonId !== id) continue
          var item = slot.item
          if (!item || !item.visible || !slot.visible || slot.itemW <= 0 || slot.itemH <= 0) continue
          if (!isPanelWidget(item)) continue
          out.push(slot)
          break
        }
      }
    }
    return out
  }

  function requestPopout(owner) {
    hideTooltip(null)
    if (islandOwnsPopout(owner)) {
      // Its own popout never shows: the island opens instead (or closes,
      // when it already is open — a second click on the clock).
      Qt.callLater(function() { if (typeof owner.close === "function") owner.close() })
      islandTime = !islandTime
      return
    }
    if (island) {
      var panel = islandAdopt(owner)
      islandTime = false
      islandClicked = false
      islandPanelOwner = panel ? owner : null
      islandPanel = panel
    }
    var prev = activePopout
    activePopout = owner
    if (prev && prev !== owner) {
      if ("closeForPopoutSwitch" in prev && typeof prev.closeForPopoutSwitch === "function")
        prev.closeForPopoutSwitch()
      else if (typeof prev.close === "function")
        prev.close()
    }
    popoutRequested()
  }

  function releasePopout(owner) {
    if (islandPanelOwner === owner) { islandPanel = null; islandPanelOwner = null }
    if (activePopout === owner) {
      activePopout = null
    }
  }

  function closeActivePopout() {
    islandPanel = null
    islandPanelOwner = null
    if (activePopout && typeof activePopout.close === "function") activePopout.close()
    activePopout = null
    popoutCard = null
  }

  function notePopoutCard(card) {
    popoutCard = card ? {
      screen: String(card.screen || targetScreenName),
      section: popoutSectionOf(activePopout),
      x: Number(card.x) || 0, y: Number(card.y) || 0,
      width: Number(card.width) || 0, height: Number(card.height) || 0
    } : null
  }

  function popoutCardFor(owner) {
    if (!popoutCard) return null
    var sec = popoutSectionOf(owner)
    if (popoutCard.section && sec && popoutCard.section !== sec) return null
    return popoutCard
  }

  function switchPanelFrom(owner, direction) {
    if (!owner) return false
    var currentSlot = null
    for (var i = 0; i < dragSlots.length; i++) {
      var s = dragSlots[i]
      if (s && s.activeOrientation && s.item === owner) {
        currentSlot = s
        break
      }
    }
    if (!currentSlot) return false
    var slots = panelNavigationSlots(currentSlot.region)
    if (slots.length < 2) return false
    var idx = slots.indexOf(currentSlot)
    if (idx < 0) return false
    var step = direction < 0 ? -1 : 1
    var nextSlot = slots[(idx + step + slots.length) % slots.length]
    if (!nextSlot || !nextSlot.item || nextSlot.item === owner) return false
    nextSlot.item.open()
    return true
  }

  function targetBelongsToWindow(target, win) {
    if (!target || !win) return false
    var itemWin = target.QsWindow ? target.QsWindow.window : null
    return itemWin === win
  }

  function run(command) {
    var cmd = String(command || "").trim()
    if (!cmd) return
    Quickshell.execDetached(["sh", "-c", cmd])
  }

  function summonBarWidget(pluginId) {
    var items = ownWidgets(pluginId)
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      if (item && typeof item.open === "function") { item.open(); return true }
      if (item && typeof item.toggle === "function") { item.toggle(); return true }
    }
    return islandSummonGuest(pluginId)
  }

  // ---- panels whose widget isn't on the Island ----
  // A shortcut, a menu or the control centre can ask for any widget's panel.
  // When that widget isn't laid out on the Island, the Island loads it unseen
  // (a guest) and opens its panel, which it takes in like any other.
  property var islandGuestIds: []
  property string islandGuestToOpen: ""
  function islandSummonGuest(pluginId) {
    var canon = canonicalWidgetId(pluginId)
    if (!island || !canon || canon === "omagami.bar" || canon === "omagami.widget" || isWorkspacesId(canon))
      return false
    if (!resolveWidgetComponent(canon) && !islandGuestSourceDir(canon)) return false
    if (islandGuestIds.indexOf(canon) === -1) islandGuestIds = islandGuestIds.concat([canon])
    islandGuestToOpen = canon
    islandGuestOpenTimer.tries = 0
    islandGuestOpenTimer.restart()
    return true
  }
  // A widget that isn't on any bar has no component yet: the shell only
  // compiles placed ones. Its folder is known, and its manifest names the file.
  function islandGuestSourceDir(canon) {
    if (!barWidgetRegistry || typeof barWidgetRegistry.metadataFor !== "function") return ""
    var meta = barWidgetRegistry.metadataFor(canon)
    return meta && meta.sourceDir ? String(meta.sourceDir).replace(/\/$/, "") : ""
  }
  Timer {
    id: islandGuestOpenTimer
    // The guest loads on the next frames; open it as soon as it is there.
    interval: 16
    property int tries: 0
    onTriggered: {
      var canon = root.islandGuestToOpen
      if (!canon) return
      var items = root.ownWidgets(canon)
      for (var i = 0; i < items.length; i++) {
        var item = items[i]
        if (item && typeof item.open === "function") { item.open(); root.islandGuestToOpen = ""; return }
        if (item && typeof item.toggle === "function") { item.toggle(); root.islandGuestToOpen = ""; return }
      }
      if (++tries < 30) restart()
      else root.islandGuestToOpen = ""
    }
  }

  function hideBarWidget(pluginId) {
    var items = ownWidgets(pluginId)
    var closed = false
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      if (item && typeof item.close === "function") { item.close(); closed = true }
    }
    return closed
  }

  function isBarWidgetOpen(pluginId) {
    var items = ownWidgets(pluginId)
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      if (item && (item.opened === true || item.isOpen === true || item.panelOpen === true || item.expanded === true))
        return true
    }
    return false
  }

  function panelWidgetIdAt(region, index) {
    var slots = panelNavigationSlots(String(region || ""))
    var zeroBased = Math.round(Number(index)) - 1
    var slot = (zeroBased >= 0 && zeroBased < slots.length) ? slots[zeroBased] : null
    return slot ? String(slot.canonId || "") : ""
  }

  function cycleBackground() {
    backgroundCycleRequested()
  }

  function debugBarGeometry() {
    if (!targetScreen || barHidden) return []
    var out = []
    for (var i = 0; i < dragSlots.length; i++) {
      var slot = dragSlots[i]
      if (!slot || !slot.activeOrientation) continue
      var pt = { x: 0, y: 0 }
      try { pt = slot.mapToItem(barWindow.contentItem, 0, 0) } catch (e) { }
      out.push({
        screen: targetScreenName,
        id: slot.canonId,
        section: slot.region,
        x: Math.round(pt.x),
        y: Math.round(pt.y),
        width: Math.round(slot.width),
        height: Math.round(slot.height),
        visible: slot.itemW > 0 && slot.itemH > 0,
        itemVisible: !!(slot.item && slot.item.visible),
        itemWidth: Math.round(slot.itemW),
        itemHeight: Math.round(slot.itemH)
      })
    }
    return out
  }

  // One live widget instance per unique layout key, hosted inside barWindow's
  // widgetPool and lent to whichever SlotHost currently displays it.
  // Uses Qt's native Loader.sourceComponent (mirroring Omarchy's Bar.qml) so
  // registry Component references always instantiate cleanly without JS createObject().
  component WidgetHost: Item {
    id: host
    required property string modelData
    property var pool: null
    readonly property string poolKey: modelData
    readonly property var entry: root.layoutEntries[poolKey] || null
    property var owner: null
    property bool placed: false
    property string fixedEdge: "center"
    property bool inTraySection: false
    readonly property string moduleName: root.entryId(entry)
    readonly property string canonId: root.canonicalWidgetId(moduleName)
    readonly property var moduleSettings: root.entrySettings(entry)
    readonly property bool firstParty: root.isFirstParty(moduleName)
    readonly property var widgetComponent: {
      var _rev = root.barWidgetRegistry ? root.barWidgetRegistry.revision : -1
      var widgets = root.barWidgetRegistry ? root.barWidgetRegistry.widgets : null
      var omagamiComp = root.omagamiWidgetComponent
      if (!canonId) return null
      if ((canonId === "omagami.bar" || root.isWorkspacesId(canonId)) && omagamiComp)
        return omagamiComp
      if (widgets && widgets[canonId] && widgets[canonId].component)
        return widgets[canonId].component
      return null
    }
    readonly property var activeItem: widgetLoader.item
    readonly property real itemW: activeItem && activeItem.visible ? (root.vertical ? root.barSize : Math.max(0, activeItem.implicitWidth)) : 0
    readonly property real itemH: activeItem && activeItem.visible ? Math.max(0, activeItem.implicitHeight) : 0

    parent: owner ? owner.widgetRoom : pool
    width: itemW
    height: itemH

    Component.onCompleted: if (pool) pool.addHost(host)
    Component.onDestruction: if (pool) pool.removeHost(host)

    onOwnerChanged: {
      if (!owner) {
        unplacedTimer.restart()
        return
      }
      unplacedTimer.stop()
      fixedEdge = owner.fixedEdge
      inTraySection = (owner.region === "tray")
      placed = true
    }

    Timer {
      id: unplacedTimer
      interval: 0
      onTriggered: if (!host.owner) host.placed = false
    }

    Connections {
      target: host.owner
      function onFixedEdgeChanged() { if (host.owner) host.fixedEdge = host.owner.fixedEdge }
      function onRegionChanged() { if (host.owner) host.inTraySection = (host.owner.region === "tray") }
    }

    Loader {
      id: widgetLoader
      active: host.placed && host.widgetComponent !== null
      sourceComponent: host.widgetComponent
      width: host.itemW
      height: host.itemH
      onLoaded: host.injectProps()
    }

    function injectProps() {
      if (typeof root === "undefined" || !root || typeof root.pluginBarApiFor !== "function") return
      var target = activeItem
      if (!target) return
      if ("fixedEdge" in target) target.fixedEdge = host.fixedEdge
      if ("inTraySection" in target) target.inTraySection = host.inTraySection
      if ("underFullscreen" in target) target.underFullscreen = root.underFullscreen
      var part = root.omagamiPartFor(host.canonId)
      if ("part" in target && part) target.part = part
      // The workspaces strip is Omagami's, so it talks to the bar as Omagami.
      if ("bar" in target) target.bar = part === "spaces"
        ? root.pluginBarApiFor("omagami.bar", "omagami.bar")
        : host.firstParty ? root : root.pluginBarApiFor(host.canonId, host.moduleName)
      if ("moduleName" in target && part !== "spaces") target.moduleName = host.moduleName
      if ("settings" in target) target.settings = host.moduleSettings
    }

    onActiveItemChanged: Qt.callLater(injectProps)
    onFirstPartyChanged: injectProps()
    onModuleSettingsChanged: injectProps()
    onFixedEdgeChanged: injectProps()
    onInTraySectionChanged: injectProps()

    Connections {
      target: root
      function onHasWorkspacesEntryChanged() { host.injectProps() }
      function onUnderFullscreenChanged() {
        if (host.activeItem && "underFullscreen" in host.activeItem)
          host.activeItem.underFullscreen = root.underFullscreen
      }
    }
  }

  // A grip on one of the bar's edges (see the bar surface).
  component EdgeGrip: MouseArea {
    id: grip
    // "length" for the ends, "thickness" for the inner edge
    property string axis: "length"
    // +1 when dragging away from the bar's centre grows it, -1 otherwise
    property int sign: 1
    readonly property real grab: axis === "length" ? Style.space(5) : Style.space(3)
    z: 50
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    preventStealing: true
    cursorShape: (axis === "length") !== root.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
    property real startPos: 0
    property real startLength: 0
    property real startThickness: 0
    function along(mouse) {
      var p = grip.mapToItem(null, mouse.x, mouse.y)
      var horizontalMotion = (axis === "length") !== root.vertical
      return horizontalMotion ? p.x : p.y
    }
    onPressed: function(mouse) {
      root.hideTooltip(null)
      root.closeActivePopout()
      root.beginResize()
      startPos = along(mouse)
      startLength = barWindow.effectiveLength
      startThickness = root.barSize
    }
    onPositionChanged: function(mouse) {
      if (!pressed) return
      var delta = (along(mouse) - startPos) * sign
      if (axis === "length") {
        var screenLen = Math.max(1, barWindow.screenLength)
        root.liveLength = Math.max(screenLen * 0.15, Math.min(screenLen, startLength + delta * 2))
      } else {
        root.liveHeight = Math.max(root.baseBarSize, Math.min(80, Math.round(startThickness + delta)))
      }
    }
    onReleased: {
      if (axis === "length") root.commitResize(root.liveLength >= 0 ? root.widthPercent : -1, -1)
      else root.commitResize(-1, root.liveHeight < 0 ? -1 : (root.liveHeight === root.baseBarSize ? 0 : root.liveHeight))
    }
    onCanceled: root.releaseLive()
    onDoubleClicked: {
      root.beginResize()
      root.commitResize(axis === "length" ? 100 : -1, axis === "length" ? -1 : 0)
    }
  }

  // Reusable widget slot for every section. Claims its persistent WidgetHost
  // from barWindow's widgetPool so moving edges or reordering widgets never
  // destroys or recreates live widget instances.
  component SlotHost: Item {
    id: slotHost
    property string poolKey: ""
    readonly property var entry: root.layoutEntries[poolKey] || null
    property string region: ""
    property string fixedEdge: "center"
    property int slotIndex: 0
    property bool activeOrientation: true
    property var host: null
    readonly property alias widgetRoom: widgetRoom

    readonly property string moduleName: root.entryId(entry)
    readonly property string canonId: root.canonicalWidgetId(moduleName)
    readonly property var item: host ? host.activeItem : null
    readonly property bool hostsTray: region !== "tray" && !!item && ("sectionHost" in item)
    readonly property bool isDragSource: root.dragSource === slotHost

    readonly property real itemW: host ? host.itemW : 0
    readonly property real itemH: host ? host.itemH : 0
    readonly property bool panelOpen: !!item && (item.opened === true || item.panelOpen === true)
    property bool hasRevealed: false

    visible: true
    implicitWidth: itemW
    implicitHeight: itemH
    width: itemW
    height: itemH
    Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
    Layout.preferredWidth: itemW
    Layout.preferredHeight: itemH
    Layout.minimumWidth: itemW
    Layout.minimumHeight: itemH
    opacity: isDragSource ? 0.28 : (hasRevealed ? 1 : 0)
    clip: false

    Behavior on opacity {
      enabled: barWindow.initialRevealed && barWindow.settle === "" && !barWindow.resizeDue
      NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic }
    }

    property var regRecord: ({ region: slotHost.region, canonId: slotHost.canonId, item: null })

    function syncReg() {
      regRecord.region = slotHost.region
      regRecord.canonId = slotHost.canonId
      regRecord.item = slotHost.item
    }

    function syncReveal() {
      var ready = slotHost.itemW > 0 && slotHost.itemH > 0
      if (slotHost.hasRevealed !== ready) slotHost.hasRevealed = ready
    }

    function traySectionNow() {
      if (!hostsTray || !item || !("sectionShown" in item)) return null
      var s = item.sectionShown
      if (!s || s.width <= 0 || s.height <= 0) return null
      return s
    }

    function traySectionContains(localX, localY) {
      var s = traySectionNow()
      if (!s) return false
      return localX >= s.x && localX <= s.x + s.width && localY >= s.y && localY <= s.y + s.height
    }

    onItemChanged: syncReg()
    onRegionChanged: syncReg()
    onCanonIdChanged: syncReg()
    onItemWChanged: syncReveal()
    onItemHChanged: syncReveal()
    onPoolKeyChanged: if (slotCompleted) widgetPool.claim(slotHost)

    property bool slotCompleted: false

    Component.onCompleted: {
      slotCompleted = true
      root.registerWidget(regRecord)
      root.registerDragSlot(slotHost)
      widgetPool.claim(slotHost)
      syncReg()
      syncReveal()
    }
    Component.onDestruction: {
      widgetPool.release(slotHost)
      root.unregisterDragSlot(slotHost)
      root.unregisterWidget(regRecord)
    }

    Item {
      id: widgetRoom
      width: slotHost.itemW
      height: slotHost.itemH
    }

    // Accent bar under the active open panel widget (anchors to openPanelIndicatorItem when exposed).
    Rectangle {
      id: openPanelIndicator
      z: 20
      readonly property int inset: Style.space(2)
      readonly property Item anchorItem: slotHost.item && ("openPanelIndicatorItem" in slotHost.item) && slotHost.item.openPanelIndicatorItem
        ? slotHost.item.openPanelIndicatorItem : slotHost
      readonly property real anchorX: anchorItem === slotHost ? 0 : anchorItem.mapToItem(slotHost, 0, 0).x
      readonly property real anchorY: anchorItem === slotHost ? 0 : anchorItem.mapToItem(slotHost, 0, 0).y
      readonly property real anchorW: anchorItem === slotHost ? slotHost.width : anchorItem.width
      readonly property real anchorH: anchorItem === slotHost ? slotHost.height : anchorItem.height
      visible: opacity > 0
      opacity: slotHost.panelOpen && !slotHost.isDragSource ? 0.9 : 0
      color: Tone.accent
      radius: Math.min(width, height) / 2
      width: root.vertical ? Style.space(2) : Math.max(Style.space(10), Math.min(anchorW - Style.space(6), Style.space(18)))
      height: root.vertical ? Math.max(Style.space(10), Math.min(anchorH - Style.space(6), Style.space(18))) : Style.space(2)
      x: root.vertical
        ? (root.position === "left" ? slotHost.width - width - inset : inset)
        : Math.round(anchorX + (anchorW - width) / 2)
      y: root.vertical
        ? Math.round(anchorY + (anchorH - height) / 2)
        : (root.position === "top" ? slotHost.height - height - inset : inset)

      Behavior on opacity { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
    }

    // Host `tray` section widgets (e.g. superwhisper.panel, omagami.bar) inside omarchy.tray's drawer.
    Loader {
      id: traySectionLoader
      readonly property Item hostItem: slotHost.hostsTray ? slotHost.item.sectionHost : null
      parent: hostItem || slotHost
      active: !!hostItem
      sourceComponent: traySectionComponent
    }

    HoverHandler {
      id: slotHover
    }

    // Left-button drag overlay matching default Omarchy bar behavior:
    // drags reorder across all sections & tray, dragging off the bar removes,
    // and plain clicks pass through to WidgetButton targets or underlying MouseAreas.
    MouseArea {
      id: slotPointer
      anchors.fill: parent
      z: 10
      acceptedButtons: Qt.LeftButton
      enabled: slotHost.visible && slotHost.itemW > 0 && slotHost.itemH > 0
      propagateComposedEvents: true
      cursorShape: dragging ? Qt.ClosedHandCursor
        : (slotHover.hovered && root.moduleClickTargetAt(slotHost, slotHover.point.position.x, slotHover.point.position.y)
          ? Qt.PointingHandCursor : Qt.ArrowCursor)

      property bool dragging: false
      property bool suppressClick: false
      property var heldTarget: null
      property real pressedX: 0
      property real pressedY: 0
      readonly property bool canReorder: root.shell && typeof root.shell.mutateShellConfig === "function"
      readonly property real dragThreshold: Style.space(4)

      function hold(target, button) {
        if (heldTarget && heldTarget !== target && "heldButtons" in heldTarget)
          heldTarget.heldButtons = Qt.NoButton
        heldTarget = target && "heldButtons" in target ? target : null
        if (heldTarget) heldTarget.heldButtons = button
      }

      onPressed: function(mouse) {
        if (slotHost.traySectionContains(mouse.x, mouse.y)) {
          mouse.accepted = false
          return
        }
        dragging = false
        suppressClick = false
        pressedX = mouse.x
        pressedY = mouse.y
        hold(root.moduleClickTargetAt(slotHost, mouse.x, mouse.y), mouse.button)
        if (root.dragSource || root.dragTarget || root.dragRemoveArmed)
          root.clearDrag()
      }

      onPositionChanged: function(mouse) {
        if (!canReorder || !(mouse.buttons & Qt.LeftButton)) return
        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance >= dragThreshold) {
          if (!dragging) root.beginDrag(slotHost, pressedX, pressedY)
          dragging = true
          hold(null, Qt.NoButton)
          root.hideTooltip(slotHost.item)
        }
        if (dragging && root.dragSource === slotHost) {
          root.updateDrag(slotHost, mouse.x, mouse.y)
        }
      }

      onReleased: function(mouse) {
        var wasDragging = dragging
        hold(null, Qt.NoButton)
        dragging = false
        if (wasDragging) {
          suppressClick = true
          if (root.dragSource === slotHost) root.commitDrag()
          mouse.accepted = true
        } else {
          root.clearDrag()
          mouse.accepted = false
        }
      }

      onCanceled: {
        dragging = false
        suppressClick = false
        hold(null, Qt.NoButton)
        if (root.dragSource === slotHost) root.clearDrag()
      }

      onClicked: function(mouse) {
        if (suppressClick) {
          suppressClick = false
          mouse.accepted = true
          return
        }
        if (!root.pressModuleClickTarget(slotHost, mouse.button, mouse.x, mouse.y))
          mouse.accepted = false
      }

      onDoubleClicked: function(mouse) {
        mouse.accepted = true
      }
    }
  }

  Component {
    id: traySectionComponent
    GridLayout {
      flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
      rowSpacing: 0
      columnSpacing: 0
      Repeater {
        model: ScriptModel { values: root.layoutKeys.tray || [] }
        delegate: SlotHost {
          required property int index
          required property string modelData
          slotIndex: index
          poolKey: modelData
          region: "tray"
          fixedEdge: "end"
          activeOrientation: true
        }
      }
    }
  }

  // The actual per-monitor layer-shell bar window.
  // Spans the full monitor edge so wlr-layer-shell exclusionZone always reserves
  // clean space across the edge; barSurface renders centered at widthPercent and
  // the input mask limits pointer hits strictly to barSurface.
  PanelWindow {
    id: barWindow
    screen: root.targetScreen
    visible: !!root.targetScreen && !root.barHidden && !remapping
    color: "transparent"
    surfaceFormat.opaque: false

    // A layer surface keeps the namespace it was created with, and Hyprland's
    // blur rule keys on it. When glass is turned on or off (or the settings
    // land after the surface was made at startup) the surface is remade once.
    readonly property string wantedNamespace: (root.glassy && root.omagamiGlass) ? "omagami-bar-blur" : "omagami-bar"
    property bool remapping: false
    // The namespace the current surface was made with.
    property string madeWith: ""
    function checkNamespace() {
      if (visible && madeWith !== "" && madeWith !== wantedNamespace) remapTimer.restart()
    }
    onWantedNamespaceChanged: checkNamespace()
    onPresentedChanged: checkNamespace()
    Timer {
      id: remapTimer
      interval: 60
      onTriggered: {
        barWindow.remapping = true
        Qt.callLater(function() { barWindow.remapping = false })
      }
    }
    WlrLayershell.namespace: wantedNamespace
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    exclusionMode: root.barHidden ? ExclusionMode.Ignore : ExclusionMode.Normal
    exclusiveZone: visible ? root.reservedThickness : 0

    // Wayland surface resize settle state (mirrors Omarchy's Bar.qml):
    // when changing orientation or thickness, clear the strip for 2 frames so
    // Hyprland never stretches the old buffer across the new size, then reveal
    // cleanly once a frame at the new size lands.
    property string surfaceEdge: root.position
    property int surfaceThickness: Math.max(root.maxPanelThickness, root.panelThickness)
    readonly property bool surfaceVertical: surfaceEdge === "left" || surfaceEdge === "right"
    property bool presented: false
    property bool initialRevealed: false
    property string settle: ""
    property int settleFrames: 0
    readonly property bool resizeDue: presented && (root.position !== surfaceEdge || root.panelThickness > surfaceThickness
      || Math.max(root.maxPanelThickness, root.panelThickness) !== surfaceThickness)
    readonly property bool surfaceShown: initialRevealed && settle === "" && !resizeDue
    readonly property bool canAnimateGeometry: initialRevealed && settle === "" && !resizeDue && !root.dragSource && !root.resizing

    function holdSurface() {
      var thick = Math.max(root.maxPanelThickness, root.panelThickness)
      var changed = (surfaceEdge !== root.position) || (surfaceThickness !== thick)
      surfaceEdge = root.position
      surfaceThickness = thick
      if (changed) root.scheduleFrameCompensation()
    }

    function finishSettle() {
      settleWatchdog.stop()
      holdSurface()
      settle = ""
    }

    function requestFrame() {
      var win = barSurface.Window.window
      if (win) win.update()
    }

    function followSurface() {
      if (!presented || settle !== "") return
      if (resizeDue && visible && !root.barHidden && !root.underFullscreen && surfaceThickness > 0 && root.panelThickness > 0) {
        // Fade the old bar out first, then resize the hidden surface.
        settle = "fading"
        settleFrames = 0
        settleWatchdog.restart()
        fadeOutTimer.restart()
      } else {
        holdSurface()
      }
    }

    function triggerInitialReveal() {
      if (initialRevealed) return
      initialRevealTimer.stop()
      initialRevealWatchdog.stop()
      holdSurface()
      initialRevealed = true
    }

    Component.onCompleted: {
      if (visible) madeWith = wantedNamespace
      if (visible && !initialRevealed && root.allMainWidgetsReady)
        initialRevealTimer.restart()
    }
    onVisibleChanged: {
      if (visible) { madeWith = wantedNamespace; checkNamespace() }
      if (visible && !initialRevealed && root.allMainWidgetsReady)
        initialRevealTimer.restart()
    }

    Timer {
      id: initialRevealTimer
      interval: 32
      repeat: false
      onTriggered: barWindow.triggerInitialReveal()
    }

    Timer {
      id: initialRevealWatchdog
      interval: 420
      repeat: false
      running: barWindow.visible && !barWindow.initialRevealed
      onTriggered: barWindow.triggerInitialReveal()
    }

    Timer {
      id: followSurfaceTimer
      interval: 0
      repeat: false
      onTriggered: barWindow.followSurface()
    }

    // Shown amount (0..1), eased, so every reveal and hide is a smooth fade.
    property real reveal: surfaceShown ? 1 : 0
    Behavior on reveal { NumberAnimation { duration: Style.duration(Ix.medium); easing.type: Easing.OutCubic } }

    Timer {
      id: fadeOutTimer
      interval: Style.duration(Ix.medium)
      repeat: false
      onTriggered: {
        if (barWindow.settle !== "fading") return
        barWindow.settle = "clearing"
        barWindow.settleFrames = 0
        settleWatchdog.restart()
        barWindow.requestFrame()
      }
    }

    Timer {
      id: settleWatchdog
      repeat: false
      interval: 700
      onTriggered: if (barWindow.settle !== "") barWindow.finishSettle()
    }

    Connections {
      target: root
      function onPositionChanged() { followSurfaceTimer.restart() }
      function onPanelThicknessChanged() { followSurfaceTimer.restart() }
      function onBarHiddenChanged() { if (root.barHidden && barWindow.settle !== "") barWindow.finishSettle() }
      function onAllMainWidgetsReadyChanged() {
        if (barWindow.visible && !barWindow.initialRevealed && root.allMainWidgetsReady)
          initialRevealTimer.restart()
      }
    }

    Connections {
      target: !barWindow.presented && barWindow.visible ? barSurface.Window.window : null
      function onFrameSwapped() {
        barWindow.holdSurface()
        barWindow.presented = true
      }
    }

    Connections {
      target: barWindow.settle !== "" ? barSurface.Window.window : null
      function onFrameSwapped() {
        if (barWindow.settle === "fading") return
        barWindow.settleFrames++
        if (barWindow.settle === "clearing") {
          if (barWindow.settleFrames >= 2) {
            barWindow.holdSurface()
            barWindow.settle = "revealing"
            barWindow.settleFrames = 0
          }
        } else if (barWindow.resizeDue) {
          barWindow.settle = "clearing"
          barWindow.settleFrames = 0
          settleWatchdog.restart()
        } else {
          var span = barWindow.surfaceVertical ? barWindow.width : barWindow.height
          if (span === barWindow.surfaceThickness && barWindow.settleFrames >= 1) {
            barWindow.finishSettle()
            return
          }
        }
        barWindow.requestFrame()
      }
    }

    anchors {
      top: barWindow.surfaceEdge === "top" || barWindow.surfaceVertical
      bottom: barWindow.surfaceEdge === "bottom" || barWindow.surfaceVertical
      left: barWindow.surfaceEdge === "left" || !barWindow.surfaceVertical
      right: barWindow.surfaceEdge === "right" || !barWindow.surfaceVertical
    }

    implicitWidth: barWindow.surfaceVertical ? barWindow.surfaceThickness : (root.targetScreen ? root.targetScreen.width : 0)
    implicitHeight: barWindow.surfaceVertical ? (root.targetScreen ? root.targetScreen.height : 0) : barWindow.surfaceThickness

    readonly property int screenLength: root.targetScreen
      ? (barWindow.surfaceVertical ? root.targetScreen.height : root.targetScreen.width) : 0
    readonly property int edgeMargin: root.barStyle !== "default" ? Style.space(8) : Style.space(4)
    readonly property int sectionGap: Style.space(10)
    readonly property int centerClusterGap: Style.space(6)
    readonly property real leftSpan: root.vertical ? leftSection.implicitHeight : leftSection.implicitWidth
    readonly property real rightSpan: root.vertical ? rightSection.implicitHeight : rightSection.implicitWidth
    readonly property real centerMainSpan: root.vertical ? centerSection.implicitHeight : centerSection.implicitWidth
    readonly property real centerBeginRaw: root.vertical ? centerBeginSection.implicitHeight : centerBeginSection.implicitWidth
    readonly property real centerEndRaw: root.vertical ? centerEndSection.implicitHeight : centerEndSection.implicitWidth
    readonly property real centerBeginSpan: centerBeginRaw > 0 ? (centerBeginRaw + centerClusterGap) : 0
    readonly property real centerEndSpan: centerEndRaw > 0 ? (centerEndRaw + centerClusterGap) : 0
    readonly property real centerTotalSpan: centerBeginSpan + centerMainSpan + centerEndSpan
    // Long enough that the centre (the clock) sits in the true middle: each
    // side gets room for the wider of the two, so neither pushes it over.
    readonly property real sideSpan: centerMainSpan > 0
      ? Math.max(leftSpan + (leftSpan > 0 ? sectionGap : 0) + centerBeginSpan,
                 rightSpan + (rightSpan > 0 ? sectionGap : 0) + centerEndSpan)
      : 0
    readonly property int minContentLength: centerMainSpan > 0
      ? Math.ceil(edgeMargin * 2 + sideSpan * 2 + centerMainSpan)
      : Math.ceil(edgeMargin * 2
        + leftSpan + rightSpan + centerTotalSpan
        + (centerTotalSpan > 0 ? sectionGap * 2 : sectionGap))
    readonly property int desiredLength: Math.max(minContentLength, Math.round(screenLength * root.widthPercent / 100))
    property int lockedLength: 0
    readonly property int effectiveLength: root.dragSource && lockedLength > 0
      ? Math.max(lockedLength, desiredLength) : desiredLength

    // Island geometry, along the bar. The content is always laid out at the
    // full length; the island is a window onto it that slides open.
    // The Island is as long as what it holds (and its live activity).
    readonly property int islandLength: Math.min(screenLength, Math.max(220,
      (root.dragSource && lockedLength > 0 ? Math.max(lockedLength - activitySpan * 2, minContentLength) : minContentLength)
      + activitySpan * 2, Math.round(screenLength * root.islandWidthPercent / 100)))
    readonly property int fullLength: root.island
      ? Math.min(screenLength, islandLength + (root.islandShowing === "panel" ? Math.max(0, root.islandPanelAlong - islandLength) * islandT : 0))
      : Math.min(screenLength, effectiveLength)
    // How far the island's own row sits in from the ends while a wider
    // panel has widened it: the row never moves or stretches.
    readonly property real islandInset: root.island ? Math.max(0, (fullLength - islandLength) / 2) : 0
    // What an adopted panel hangs from: the island's row, at its middle.
    property Item islandAnchor: Item {
      parent: barWindow.contentItem
      x: barWindow.surfaceVertical ? (barWindow.surfaceEdge === "left" ? 0 : barWindow.width - root.barSize) : Math.round(barWindow.islandCentre - width / 2)
      y: barWindow.surfaceVertical ? Math.round(barWindow.islandCentre - height / 2) : (barWindow.surfaceEdge === "top" ? 0 : barWindow.height - root.barSize)
      width: barWindow.surfaceVertical ? root.barSize : barWindow.islandLength
      height: barWindow.surfaceVertical ? barWindow.islandLength : root.barSize
    }
    readonly property int islandArt: Math.max(12, Math.round(root.barSize * 0.62))
    readonly property int activitySpan: root.island && root.islandMedia ? islandArt + Style.space(8) : 0
    // 0 = just the island, 1 = what it says has dropped out of it.
    property real islandT: root.islandOpen ? 1 : 0
    Behavior on islandT {
      enabled: barWindow.initialRevealed
      NumberAnimation {
        duration: barWindow.islandT < 0.5 ? Style.duration(Ix.medium) : Style.duration(Ix.short)
        easing.type: Easing.OutCubic
      }
    }
    readonly property real surfaceLength: fullLength
    readonly property real contentOffset: edgeMargin + activitySpan
    readonly property int shoulder: Math.min(Style.space(10), Math.round(root.barSize / 2))
    readonly property real cardExtra: root.island ? root.islandExtraSize * islandT : 0
    // The island's middle along its edge, kept so the open island fits.
    readonly property real islandCentre: islandCentreFor(fullLength)
    function islandCentreFor(length) {
      var half = length / 2 + shoulder
      var len = screenLength
      if (half * 2 >= len) return len / 2
      return Math.max(half, Math.min(len - half, len * root.islandOffset))
    }

    // In-window widget pool so every WidgetHost always keeps barWindow as its
    // QsWindow.window and moves seamlessly between slots without recreation.
    Item {
      id: widgetPool
      property var hosts: ({})
      property var slots: ({})
      width: 0
      height: 0
      clip: true

      function claim(slot) {
        var key = slot.poolKey
        if (!key) return
        var last = slots[key]
        if (last && last !== slot) last.host = null
        slots[key] = slot
        var host = hosts[key] || null
        slot.host = host
        if (host) host.owner = slot
      }

      function release(slot) {
        var key = slot.poolKey
        if (!key || slots[key] !== slot) return
        delete slots[key]
        slot.host = null
        if (hosts[key]) hosts[key].owner = null
      }

      function addHost(host) {
        hosts[host.poolKey] = host
        var slot = slots[host.poolKey] || null
        host.owner = slot
        if (slot) slot.host = host
      }

      function removeHost(host) {
        if (hosts[host.poolKey] !== host) return
        delete hosts[host.poolKey]
        var slot = slots[host.poolKey]
        if (slot) slot.host = null
      }

      Instantiator {
        model: ScriptModel { values: root.layoutKeys.allList || [] }
        delegate: WidgetHost { pool: widgetPool }
      }
    }

    // The Island's guests: widgets not on its layout, loaded unseen so their
    // panels can open inside it (see islandSummonGuest).
    Item {
      id: islandGuestRoom
      width: 0
      height: 0
      clip: true
      Repeater {
        model: root.island ? root.islandGuestIds : []
        delegate: Item {
          id: guest
          required property string modelData
          readonly property bool firstParty: root.isFirstParty(modelData)
          property var regRecord: ({ region: "island", canonId: modelData, item: null })
          width: guestLoader.item ? guestLoader.item.implicitWidth : 0
          height: guestLoader.item ? guestLoader.item.implicitHeight : 0
          readonly property var component: root.resolveWidgetComponent(modelData)
          readonly property string sourceDir: component ? "" : root.islandGuestSourceDir(modelData)
          property string entryUrl: ""
          FileView {
            path: guest.sourceDir ? guest.sourceDir + "/manifest.json" : ""
            onLoaded: {
              try {
                var ep = String(JSON.parse(text()).entryPoints.barWidget || "")
                guest.entryUrl = ep && ep.indexOf("..") === -1 ? "file://" + guest.sourceDir + "/" + ep : ""
              } catch (e) { guest.entryUrl = "" }
            }
          }
          Loader {
            id: guestLoader
            sourceComponent: guest.component
            source: guest.component ? "" : guest.entryUrl
            onLoaded: {
              var t = item
              if ("bar" in t) t.bar = guest.firstParty ? root : root.pluginBarApiFor(guest.modelData, guest.modelData)
              if ("moduleName" in t) t.moduleName = guest.modelData
              if ("settings" in t) t.settings = ({})
              if ("underFullscreen" in t) t.underFullscreen = root.underFullscreen
              guest.regRecord.item = t
            }
          }
          Component.onCompleted: root.registerWidget(regRecord)
          Component.onDestruction: root.unregisterWidget(regRecord)
        }
      }
    }

    mask: Region {
      x: (root.underFullscreen && !root.dragSource) ? 0 : barSurface.x
      y: (root.underFullscreen && !root.dragSource) ? 0 : barSurface.y
      width: (root.underFullscreen && !root.dragSource) ? 0 : barSurface.width
      height: (root.underFullscreen && !root.dragSource) ? 0 : barSurface.height
    }

    Rectangle {
      id: barSurface
      x: barWindow.surfaceVertical
        ? (barWindow.surfaceEdge === "left" ? root.outerGap : parent.width - root.outerGap - width)
        : (root.island ? Math.round(barWindow.islandCentre - width / 2) : Math.max(0, Math.round((parent.width - width) / 2)))
      y: barWindow.surfaceVertical
        ? (root.island ? Math.round(barWindow.islandCentre - height / 2) : Math.max(0, Math.round((parent.height - height) / 2)))
        : (barWindow.surfaceEdge === "top" ? root.outerGap : parent.height - root.outerGap - height)
      width: barWindow.surfaceVertical ? root.barSize + barWindow.cardExtra : barWindow.surfaceLength
      height: barWindow.surfaceVertical ? barWindow.surfaceLength : root.barSize + barWindow.cardExtra
      clip: root.island
      opacity: barWindow.reveal
      // Slides a little toward its edge as it fades out, and back as it fades in.
      transform: Translate {
        readonly property real off: (1 - barWindow.reveal) * Style.space(10)
        x: barWindow.surfaceEdge === "left" ? -off : (barWindow.surfaceEdge === "right" ? off : 0)
        y: barWindow.surfaceEdge === "top" ? -off : (barWindow.surfaceEdge === "bottom" ? off : 0)
      }
      color: root.surfaceColor
      radius: root.barStyle !== "default" ? Math.round(root.barSize / 2)
        : (root.widthPercent < 100 ? Math.min(Style.space(8), Style.cornerRadius) : 0)
      // The island is square where it meets its edge.
      readonly property string flushEdge: root.island ? barWindow.surfaceEdge : ""
      topLeftRadius: flushEdge === "top" || flushEdge === "left" ? 0 : radius
      topRightRadius: flushEdge === "top" || flushEdge === "right" ? 0 : radius
      bottomLeftRadius: flushEdge === "bottom" || flushEdge === "left" ? 0 : radius
      bottomRightRadius: flushEdge === "bottom" || flushEdge === "right" ? 0 : radius
      border.width: !root.island && (root.barStyle === "pill" || root.glassy || root.widthPercent < 100) && !root.transparent ? 1 : 0
      border.color: root.glassy && root.omagamiGlass && root.omagamiAccentTint > 0
        ? Util.alpha(root.accentColor, 0.22 + root.omagamiAccentTint * 0.45)
        : Util.alpha(Tone.bar.text, root.glassy ? 0.18 : 0.14)

      // The Island's size and place already move with islandT (and its own
      // drag): a second animation here lags behind the first, so on the
      // bottom or right edge the island lifts off its edge and snaps back.
      // The length eases with a velocity-tracking animation, so the Width
      // slider's stream of small steps retargets it smoothly instead of
      // restarting an ease on every step. Along the bar the surface stays
      // centred by its x (or y) binding, which follows the animated length
      // frame by frame; animating that too would lag behind and drift.
      Behavior on width {
        enabled: barWindow.canAnimateGeometry && !root.island
        SmoothedAnimation { duration: Style.duration(Ix.short); reversingMode: SmoothedAnimation.Immediate }
      }
      Behavior on height {
        enabled: barWindow.canAnimateGeometry && !root.island
        SmoothedAnimation { duration: Style.duration(Ix.short); reversingMode: SmoothedAnimation.Immediate }
      }
      Behavior on x {
        enabled: barWindow.canAnimateGeometry && !root.island && barWindow.surfaceVertical
        NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic }
      }
      Behavior on y {
        enabled: barWindow.canAnimateGeometry && !root.island && !barWindow.surfaceVertical
        NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic }
      }
      Behavior on radius {
        enabled: barWindow.canAnimateGeometry
        NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic }
      }
      Behavior on color { ColorAnimation { duration: Style.duration(Ix.medium); easing.type: Easing.OutCubic } }

      HoverHandler {
        enabled: root.island
        onHoveredChanged: root.islandPointer(hovered)
      }

      // Double-click empty bar space to cycle Solid -> Glassy -> Clear for this display.
      // Drag empty bar space toward any screen edge to move the bar there.
      MouseArea {
        id: barDragArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: root.barDragActive ? Qt.ClosedHandCursor : Qt.ArrowCursor
        property real pressedX: 0
        property real pressedY: 0
        readonly property real dragThreshold: Style.space(10)
        onPressed: function(mouse) {
          pressedX = mouse.x
          pressedY = mouse.y
        }
        onPositionChanged: function(mouse) {
          if (!(mouse.buttons & Qt.LeftButton)) return
          if (!root.barDragActive && Math.hypot(mouse.x - pressedX, mouse.y - pressedY) < dragThreshold) return
          if (!root.barDragActive) {
            root.hideTooltip(null)
            root.closeActivePopout()
            root.barDragActive = true
          }
          root.updateBarDrag(barDragArea.mapToItem(null, mouse.x, mouse.y))
        }
        onReleased: if (root.barDragActive) root.commitBarDrag()
        onCanceled: { root.barDragActive = false; root.barDragEdge = "" }
        onClicked: if (root.island && root.islandUnfold === "click") root.islandClicked = !root.islandClicked
        onDoubleClicked: root.backgroundCycleRequested()
      }

      // Resize by dragging the bar's edges: either end sets its length (the
      // bar stays centred, so both ends move), the edge facing the screen
      // sets its thickness. Thin strips over the very edges, above the
      // widgets, so they never cover a button.
      // The two ends.
      // The Island is as long as its widgets: no length grips on it.
      EdgeGrip {
        enabled: !root.island
        axis: "length"; sign: -1
        x: 0; y: 0
        width: root.vertical ? parent.width : grab
        height: root.vertical ? grab : parent.height
      }
      EdgeGrip {
        enabled: !root.island
        axis: "length"; sign: 1
        x: root.vertical ? 0 : parent.width - grab
        y: root.vertical ? parent.height - grab : 0
        width: root.vertical ? parent.width : grab
        height: root.vertical ? grab : parent.height
      }
      // The edge facing the screen.
      EdgeGrip {
        enabled: !root.island || !root.islandOpen
        axis: "thickness"
        sign: root.position === "top" || root.position === "left" ? 1 : -1
        x: root.position === "left" ? parent.width - grab : 0
        y: root.position === "top" ? parent.height - grab : 0
        width: root.vertical ? grab : parent.width
        height: root.vertical ? parent.height : grab
      }

      // Unified orientation-adaptive bar layout: switching between top/bottom
      // and left/right changes GridLayout.flow in place with zero SlotHost teardown.
      Item {
        id: contentArea
        // Laid out at the surface's drawn length, so while it eases to a new
        // width the sections (and the clock in the middle) move with it.
        readonly property real span: (root.island ? barWindow.islandLength
          : (barWindow.surfaceVertical ? barSurface.height : barSurface.width)) - barWindow.edgeMargin * 2 - barWindow.activitySpan * 2
        x: root.vertical ? (root.position === "right" ? parent.width - root.barSize : 0) : barWindow.contentOffset + barWindow.islandInset
        y: root.vertical ? barWindow.contentOffset + barWindow.islandInset : (root.position === "bottom" ? parent.height - root.barSize : 0)
        width: root.vertical ? root.barSize : span
        height: root.vertical ? span : root.barSize

        GridLayout {
          id: leftSection
          // Folded away with the island; back in as it opens.
          flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
          rowSpacing: 0
          columnSpacing: 0
          width: implicitWidth
          height: implicitHeight
          x: root.vertical ? Math.round((contentArea.width - width) / 2) : 0
          y: root.vertical ? 0 : Math.round((contentArea.height - height) / 2)
          Repeater {
            model: ScriptModel { values: root.layoutKeys.left || [] }
            delegate: SlotHost {
              required property int index
              required property string modelData
              slotIndex: index
              poolKey: modelData
              region: "left"
              fixedEdge: "start"
              activeOrientation: true
            }
          }
        }

        GridLayout {
          id: centerSection
          flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
          rowSpacing: 0
          columnSpacing: 0
          width: implicitWidth
          height: implicitHeight
          x: {
            if (root.vertical) return Math.round((contentArea.width - width) / 2)
            var leftLimit = barWindow.leftSpan + (barWindow.leftSpan > 0 ? barWindow.sectionGap : 0) + barWindow.centerBeginSpan
            var rightLimit = contentArea.width - barWindow.rightSpan - (barWindow.rightSpan > 0 ? barWindow.sectionGap : 0) - width - barWindow.centerEndSpan
            var ideal = Math.round((contentArea.width - width) / 2)
            if (leftLimit <= rightLimit)
              return Math.max(Math.ceil(leftLimit), Math.min(Math.floor(rightLimit), ideal))
            return Math.round((leftLimit + rightLimit) / 2)
          }
          y: {
            if (!root.vertical) return Math.round((contentArea.height - height) / 2)
            var topLimit = barWindow.leftSpan + (barWindow.leftSpan > 0 ? barWindow.sectionGap : 0) + barWindow.centerBeginSpan
            var bottomLimit = contentArea.height - barWindow.rightSpan - (barWindow.rightSpan > 0 ? barWindow.sectionGap : 0) - height - barWindow.centerEndSpan
            var ideal = Math.round((contentArea.height - height) / 2)
            if (topLimit <= bottomLimit)
              return Math.max(Math.ceil(topLimit), Math.min(Math.floor(bottomLimit), ideal))
            return Math.round((topLimit + bottomLimit) / 2)
          }
          Repeater {
            model: ScriptModel { values: root.layoutKeys.center || [] }
            delegate: SlotHost {
              required property int index
              required property string modelData
              slotIndex: index
              poolKey: modelData
              region: "center"
              fixedEdge: "center"
              activeOrientation: true
            }
          }
        }

        GridLayout {
          id: centerBeginSection
          flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
          rowSpacing: 0
          columnSpacing: 0
          width: implicitWidth
          height: implicitHeight
          x: root.vertical
            ? Math.round((contentArea.width - width) / 2)
            : Math.round(centerSection.x - width - barWindow.centerClusterGap)
          y: root.vertical
            ? Math.round(centerSection.y - height - barWindow.centerClusterGap)
            : Math.round((contentArea.height - height) / 2)
          Repeater {
            model: ScriptModel { values: root.layoutKeys.centerBegin || [] }
            delegate: SlotHost {
              required property int index
              required property string modelData
              slotIndex: index
              poolKey: modelData
              region: "centerBegin"
              fixedEdge: "end"
              activeOrientation: true
            }
          }
        }

        GridLayout {
          id: centerEndSection
          flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
          rowSpacing: 0
          columnSpacing: 0
          width: implicitWidth
          height: implicitHeight
          x: root.vertical
            ? Math.round((contentArea.width - width) / 2)
            : Math.round(centerSection.x + centerSection.width + barWindow.centerClusterGap)
          y: root.vertical
            ? Math.round(centerSection.y + centerSection.height + barWindow.centerClusterGap)
            : Math.round((contentArea.height - height) / 2)
          Repeater {
            model: ScriptModel { values: root.layoutKeys.centerEnd || [] }
            delegate: SlotHost {
              required property int index
              required property string modelData
              slotIndex: index
              poolKey: modelData
              region: "centerEnd"
              fixedEdge: "start"
              activeOrientation: true
            }
          }
        }

        GridLayout {
          id: rightSection
          // Folded away with the island; back in as it opens.
          flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
          rowSpacing: 0
          columnSpacing: 0
          width: implicitWidth
          height: implicitHeight
          x: root.vertical ? Math.round((contentArea.width - width) / 2) : Math.max(0, Math.round(contentArea.width - width))
          y: root.vertical ? Math.max(0, Math.round(contentArea.height - height)) : Math.round((contentArea.height - height) / 2)
          Repeater {
            model: ScriptModel { values: root.layoutKeys.right || [] }
            delegate: SlotHost {
              required property int index
              required property string modelData
              slotIndex: index
              poolKey: modelData
              region: "right"
              fixedEdge: "end"
              activeOrientation: true
            }
          }
        }
      }

      // The island's live activity while folded: what is playing, its cover
      // at the start and a level at the end. Gone as the island opens, where
      // the bar's own widgets take over.
      Item {
        id: islandActivity
        // On the island's own row, whatever drops out of it.
        // As long as the island itself, also while a wider panel is out.
        x: root.vertical ? (root.position === "right" ? parent.width - root.barSize : 0) : barWindow.islandInset
        y: root.vertical ? barWindow.islandInset : (root.position === "bottom" ? parent.height - root.barSize : 0)
        width: root.vertical ? root.barSize : barWindow.islandLength
        height: root.vertical ? barWindow.islandLength : root.barSize
        z: 20
        // Steps aside while the player card itself is out.
        readonly property real shown: root.islandMedia
          ? (root.islandShowing === "control" && root.islandCardShown ? Math.max(0, 1 - barWindow.islandT * 1.8) : 1) : 0
        visible: shown > 0.01
        opacity: shown
        readonly property int art: barWindow.islandArt
        readonly property int inset: barWindow.edgeMargin

        ClippingRectangle {
          id: islandCover
          width: islandActivity.art
          height: islandActivity.art
          x: root.vertical ? Math.round((parent.width - width) / 2) : islandActivity.inset
          y: root.vertical ? islandActivity.inset : Math.round((parent.height - height) / 2)
          radius: Math.round(width * 0.28)
          color: Util.alpha(root.barForeground, 0.14)
          readonly property string url: root.islandPlayer && root.islandPlayer.trackArtUrl ? String(root.islandPlayer.trackArtUrl) : ""

          Image {
            id: islandCoverImage
            anchors.fill: parent
            source: islandCover.url
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: islandActivity.art * 2
            sourceSize.height: islandActivity.art * 2
            asynchronous: true
            smooth: true
          }
          Text {
            anchors.centerIn: parent
            visible: islandCoverImage.status !== Image.Ready
            text: "\u266A"
            font.family: root.fontFamily
            font.pixelSize: Math.round(islandActivity.art * 0.6)
            color: root.barForeground
          }

          MouseArea {
            anchors.fill: parent
            enabled: islandActivity.shown > 0.5
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (root.islandPlayer && root.islandPlayer.canTogglePlaying) root.islandPlayer.togglePlaying()
            onContainsMouseChanged: {
              var p = root.islandPlayer
              if (containsMouse && p) root.showTooltip(islandCover, [p.trackTitle, p.trackArtist].filter(function(v) { return !!v }).join(" \u2014 "))
              else root.hideTooltip(islandCover)
            }
          }
          Accessible.role: Accessible.Button
          Accessible.name: root.islandPlayer ? String(root.islandPlayer.trackTitle || "") : ""
          Accessible.onPressAction: if (root.islandPlayer && root.islandPlayer.canTogglePlaying) root.islandPlayer.togglePlaying()
        }

        // A small level, in the accent. Mpris gives no audio, so it is a
        // lively stand-in that rests when motion is off.
        Item {
          id: islandLevel
          readonly property int bars: 4
          readonly property real barW: Math.max(2, Math.round(islandActivity.art / 7))
          readonly property real gap: Math.max(1.5, Math.round(barW * 0.7))
          readonly property real run: bars * barW + (bars - 1) * gap
          width: root.vertical ? islandActivity.art : run
          height: root.vertical ? run : islandActivity.art
          x: root.vertical ? Math.round((parent.width - width) / 2) : parent.width - islandActivity.inset - width
          y: root.vertical ? parent.height - islandActivity.inset - height : Math.round((parent.height - height) / 2)
          readonly property bool moving: islandActivity.visible && Style.duration(Ix.short) > 0

          Repeater {
            model: islandLevel.bars
            delegate: Rectangle {
              id: levelBar
              required property int index
              property real level: 0.35
              readonly property real len: Math.max(islandLevel.barW, islandActivity.art * level)
              radius: islandLevel.barW / 2
              color: Tone.accent
              x: root.vertical ? Math.round((islandLevel.width - len) / 2) : index * (islandLevel.barW + islandLevel.gap)
              y: root.vertical ? index * (islandLevel.barW + islandLevel.gap) : Math.round((islandLevel.height - len) / 2)
              width: root.vertical ? len : islandLevel.barW
              height: root.vertical ? islandLevel.barW : len
              Behavior on level { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
              Timer {
                running: islandLevel.moving
                repeat: true
                interval: 170 + levelBar.index * 23
                onTriggered: levelBar.level = 0.25 + Math.random() * 0.75
                onRunningChanged: if (!running) levelBar.level = 0.35
              }
            }
          }
        }
      }

      // The Island's card: what is playing, with its controls. It grows out
      // past the bar row as the island opens (and only then).
      Item {
        id: islandCardZone
        readonly property int size: root.islandCardSize
        visible: root.islandShowing === "control" && barWindow.islandT > 0.01
        opacity: Math.max(0, barWindow.islandT * 2 - 1)
        enabled: barWindow.islandT > 0.8
        x: !root.vertical ? 0 : (root.position === "left" ? root.barSize : parent.width - root.barSize - size)
        y: root.vertical ? 0 : (root.position === "top" ? root.barSize : parent.height - root.barSize - size)
        width: root.vertical ? size : parent.width
        height: root.vertical ? parent.height : size
        readonly property var player: root.islandCardPlayer
        readonly property bool playing: !!player && player.isPlaying

        // Drawn as on a top edge, then turned so its top faces the edge:
        // on a side edge it runs along the island, sideways.
        Item {
          id: islandCardFace
          anchors.centerIn: parent
          width: root.vertical ? parent.height : parent.width
          height: root.vertical ? parent.width : parent.height
          rotation: !root.vertical ? 0 : (root.position === "left" ? -90 : 90)

          // A hairline between the row and the card.
          Rectangle {
            color: Util.alpha(root.barForeground, 0.1)
            x: Style.space(14)
            y: root.position === "bottom" ? parent.height - 1 : 0
            width: parent.width - Style.space(28)
            height: 1
          }

          // The control centre: blocks (now playing, connections, switches,
          // volume, actions) in an order of your own: Edit, then drag them.
          ColumnLayout {
            id: islandControl
            width: Math.min(580, islandCardFace.width - Style.space(14) * 2)
            anchors.centerIn: parent
            spacing: Style.space(8)

            Repeater {
              id: ccRepeater
              model: root.ccOrder
              delegate: Item {
                id: ccBlock
                required property string modelData
                required property int index
                readonly property bool shown: blockLoader.item ? blockLoader.item.shown !== false : false
                // Marks the block for whatever inside it is held.
                readonly property string ccBlockKey: modelData
                readonly property bool lifted: root.ccDragging === ccBlock
                Layout.fillWidth: true
                visible: shown
                implicitHeight: blockLoader.item ? blockLoader.item.implicitHeight : 0
                z: lifted ? 10 : 0
                property real dragY: 0
                property int slot: -1
                // Making room for the carried block, sliding as it passes.
                readonly property real shiftY: {
                  var d = root.ccDragging
                  if (!d || lifted || slot < 0) return 0
                  var f = root.ccFromSlot, t = root.ccToSlot
                  if (f < t && slot > f && slot <= t) return -root.ccGap
                  if (f > t && slot >= t && slot < f) return root.ccGap
                  return 0
                }
                property real shownShift: shiftY
                Behavior on shownShift { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
                Loader {
                  id: blockLoader
                  width: parent.width
                  y: ccBlock.lifted ? ccBlock.dragY : ccBlock.shownShift
                  sourceComponent: ({ media: ccMedia, tiles: ccTiles,
                                      volume: ccVolume, actions: ccActionsBlock })[ccBlock.modelData] || null
                }
                // Held, a block lifts: outlined, a touch larger, following the pointer.
                Rectangle {
                  visible: ccBlock.lifted
                  y: ccBlock.dragY
                  width: parent.width
                  height: parent.height
                  radius: 18
                  color: Util.alpha(Tone.accent, 0.08)
                  border.width: 1.5
                  border.color: Util.alpha(Tone.accent, 0.85)
                }
                transform: Scale {
                  origin.x: ccBlock.width / 2
                  origin.y: ccBlock.height / 2 + ccBlock.dragY
                  xScale: ccBlock.lifted ? 1.02 : 1
                  yScale: xScale
                }
              }
            }

            Component {
              id: ccMedia
              CcBlock {
                shown: !!islandCardZone.player
                  RowLayout {
                    id: islandCardRow
                    Layout.fillWidth: true
                    spacing: Style.space(12)

                    ClippingRectangle {
                      id: islandCardCover
                      implicitWidth: 56
                      implicitHeight: 56
                      radius: 10
                      color: Util.alpha(root.barForeground, 0.14)
                      readonly property string url: islandCardZone.player && islandCardZone.player.trackArtUrl ? String(islandCardZone.player.trackArtUrl) : ""
                      Image {
                        id: islandCardImage
                        anchors.fill: parent
                        source: islandCardCover.url
                        visible: status === Image.Ready
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 112
                        sourceSize.height: 112
                        asynchronous: true
                      }
                      Text {
                        anchors.centerIn: parent
                        visible: islandCardImage.status !== Image.Ready
                        text: "\u{F075A}"
                        font.family: root.fontFamily
                        font.pixelSize: 26
                        color: root.barForeground
                      }
                    }

                    ColumnLayout {
                      Layout.fillWidth: true
                      spacing: Style.space(3)
                      Text {
                        Layout.fillWidth: true
                        text: islandCardZone.player ? String(islandCardZone.player.trackTitle || "") : ""
                        elide: Text.ElideRight
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        font.weight: Font.DemiBold
                        color: root.barForeground
                      }
                      Text {
                        Layout.fillWidth: true
                        text: islandCardZone.player ? String(islandCardZone.player.trackArtist || "") : ""
                        elide: Text.ElideRight
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        color: Util.alpha(root.barForeground, 0.62)
                      }
                      Item {
                        id: islandProgress
                        Layout.fillWidth: true
                        Layout.topMargin: Style.space(4)
                        implicitHeight: 4
                        readonly property real len: islandCardZone.player && islandCardZone.player.lengthSupported ? Number(islandCardZone.player.length) : 0
                        readonly property real pos: islandCardZone.player && islandCardZone.player.positionSupported ? Number(islandCardZone.player.position) : 0
                        visible: len > 0
                        Rectangle { anchors.fill: parent; radius: 2; color: Util.alpha(root.barForeground, 0.16) }
                        Rectangle {
                          width: parent.width * Math.max(0, Math.min(1, islandProgress.pos / Math.max(1, islandProgress.len)))
                          height: parent.height
                          radius: 2
                          color: Tone.accent
                        }
                        // Mpris reports position only when asked.
                        Timer {
                          running: islandCardZone.visible && islandCardZone.playing
                          repeat: true
                          interval: 1000
                          triggeredOnStart: true
                          onTriggered: if (islandCardZone.player) islandCardZone.player.positionChanged()
                        }
                      }
                    }

                    Repeater {
                      model: [
                        { glyph: "\u{F04AE}", label: "Previous", act: "previous" },
                        { glyph: "", label: "", act: "toggle" },
                        { glyph: "\u{F04AD}", label: "Next", act: "next" }
                      ]
                      delegate: Item {
                        id: islandControl
                        required property var modelData
                        readonly property bool big: modelData.act === "toggle"
                        readonly property var p: islandCardZone.player
                        readonly property bool can: !!p && (modelData.act === "previous" ? p.canGoPrevious
                          : modelData.act === "next" ? p.canGoNext : p.canTogglePlaying)
                        implicitWidth: big ? 36 : 30
                        implicitHeight: implicitWidth
                        opacity: can ? 1 : Ix.disabledOpacity
                        scale: controlArea.pressed ? Ix.pressScale : 1
                        Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
                        function act() {
                          if (!can) return
                          if (modelData.act === "previous") p.previous()
                          else if (modelData.act === "next") p.next()
                          else p.togglePlaying()
                        }
                        Rectangle {
                          anchors.fill: parent
                          radius: width / 2
                          color: islandControl.big ? Tone.accent
                            : (controlArea.containsMouse ? Util.alpha(root.barForeground, Ix.selected * 0.6) : "transparent")
                          Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
                        }
                        Text {
                          anchors.centerIn: parent
                          text: islandControl.big ? (islandCardZone.playing ? "\u{F03E4}" : "\u{F040A}") : islandControl.modelData.glyph
                          font.family: root.fontFamily
                          font.pixelSize: islandControl.big ? 18 : 16
                          color: islandControl.big ? Tone.bar.background : root.barForeground
                        }
                        MouseArea {
                          id: controlArea
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: islandControl.act()
                          pressAndHoldInterval: root.ccHoldMs
                          onPressAndHold: function(m) { root.ccHold(controlArea, m) }
                          onPositionChanged: function(m) { root.ccMove(controlArea, m) }
                          onReleased: root.ccRelease()
                          onCanceled: root.ccRelease()
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: islandControl.big ? (islandCardZone.playing ? "Pause" : "Play") : islandControl.modelData.label
                        Accessible.onPressAction: islandControl.act()
                      }
                    }
                  }
              }
            }

            Component {
              id: ccTiles
              CcBlock {
                // Hold a tile and take it anywhere; the rest make room as it goes.
                Item {
                  id: tileGrid
                  Layout.fillWidth: true
                  readonly property int cols: width >= 440 ? 3 : 2
                  readonly property real gap: Style.space(8)
                  readonly property real tileW: (width - gap * (cols - 1)) / cols
                  readonly property real tileH: 54
                  readonly property int count: root.ccTileOrder.length
                  implicitHeight: Math.ceil(count / cols) * (tileH + gap) - gap
                  property int carried: -1
                  property int carryTo: -1
                  property real carryX: 0
                  property real carryY: 0
                  property real grabX: 0
                  property real grabY: 0
                  function slotX(i) { return (i % cols) * (tileW + gap) }
                  function slotY(i) { return Math.floor(i / cols) * (tileH + gap) }
                  Repeater {
                    model: root.ccTileOrder
                    delegate: CcTile {
                      id: gridTile
                      required property string modelData
                      required property int index
                      readonly property bool isCarried: tileGrid.carried === index
                      readonly property int place: {
                        var c = tileGrid.carried, t = tileGrid.carryTo
                        if (c < 0 || isCarried) return index
                        if (c < t && index > c && index <= t) return index - 1
                        if (c > t && index >= t && index < c) return index + 1
                        return index
                      }
                      width: tileGrid.tileW
                      height: tileGrid.tileH
                      x: isCarried ? tileGrid.carryX : tileGrid.slotX(place)
                      y: isCarried ? tileGrid.carryY : tileGrid.slotY(place)
                      z: isCarried ? 5 : 0
                      Behavior on x { enabled: !gridTile.isCarried; NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
                      Behavior on y { enabled: !gridTile.isCarried; NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
                      border.width: isCarried ? 1.5 : 0
                      border.color: Util.alpha(Tone.accent, 0.85)
                      carry: true
                      glyph: modelData === "wifi" ? (root.ccWifiOn ? "\u{F05A9}" : "\u{F05AA}")
                        : modelData === "bluetooth" ? (root.ccBtOn ? "\u{F00AF}" : "\u{F00B2}")
                        : modelData === "dnd" ? "\u{F009B}"
                        : modelData === "nightlight" ? "\u{F0594}" : "\u{F0176}"
                      label: ({ wifi: "Wi-Fi", bluetooth: "Bluetooth", dnd: "Quiet",
                                nightlight: "Night light", awake: "Stay awake" })[modelData] || ""
                      on: modelData === "wifi" ? root.ccWifiOn
                        : modelData === "bluetooth" ? root.ccBtOn
                        : root.islandSwitchOn(modelData)
                      status: modelData === "wifi" ? (!root.ccWifiOn ? "Off" : (root.ccWifiName || "Not connected"))
                        : modelData === "bluetooth" ? (!root.ccBtAdapter ? "No adapter" : !root.ccBtOn ? "Off"
                            : (root.ccBtConnected.length > 0 ? root.ccBtConnected.join(", ") : "On"))
                        : (on ? "On" : "Off")
                      more: modelData === "wifi" || modelData === "bluetooth"
                      onActivated: {
                        if (modelData === "wifi") root.ccToggleWifi()
                        else if (modelData === "bluetooth") root.ccToggleBluetooth()
                        else root.islandSwitch(modelData)
                      }
                      onMoreActivated: root.islandSwitch(modelData)
                      onCarryStart: function(px, py) {
                        tileGrid.grabX = px
                        tileGrid.grabY = py
                        tileGrid.carryX = x
                        tileGrid.carryY = y
                        tileGrid.carryTo = index
                        tileGrid.carried = index
                        root.ccCarrying = true
                      }
                      onCarryMove: function(px, py) {
                        var p = mapToItem(tileGrid, px, py)
                        tileGrid.carryX = Math.max(0, Math.min(tileGrid.width - width, p.x - tileGrid.grabX))
                        tileGrid.carryY = Math.max(0, Math.min(tileGrid.height - height, p.y - tileGrid.grabY))
                        var col = Math.max(0, Math.min(tileGrid.cols - 1, Math.round(tileGrid.carryX / (tileGrid.tileW + tileGrid.gap))))
                        var row = Math.max(0, Math.round(tileGrid.carryY / (tileGrid.tileH + tileGrid.gap)))
                        tileGrid.carryTo = Math.min(tileGrid.count - 1, row * tileGrid.cols + col)
                      }
                      onCarryEnd: {
                        var from = tileGrid.carried, to = tileGrid.carryTo
                        tileGrid.carried = -1
                        root.ccCarrying = false
                        if (from >= 0 && to >= 0 && to !== from)
                          root.ccSetTiles(root.ccMoved(root.ccTileOrder, from, to))
                      }
                    }
                  }
                }
              }
            }

            Component {
              id: ccVolume
              CcBlock {
                shown: !!root.islandSink
                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(8)
                  // A thick pill: the fill is the level, the speaker sits in
                  // it (and mutes), the number at its end.
                  Item {
                    id: volPill
                    Layout.fillWidth: true
                    implicitHeight: 40
                    readonly property real level: Math.max(0, Math.min(1, root.islandVolume))
                    Rectangle {
                      anchors.fill: parent
                      radius: height / 2
                      color: Util.alpha(root.barForeground, 0.10)
                    }
                    Rectangle {
                      width: Math.max(parent.height, parent.width * volPill.level)
                      height: parent.height
                      radius: height / 2
                      color: root.islandSinkMuted ? Util.alpha(root.barForeground, 0.35) : Tone.accent
                      Behavior on width { enabled: !volArea.pressed; NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      x: (parent.height - width) / 2
                      text: root.islandSinkMuted || root.islandVolume <= 0 ? "\u{F075F}" : (root.islandVolume < 0.5 ? "\u{F057F}" : "\u{F057E}")
                      font.family: root.fontFamily
                      font.pixelSize: 17
                      color: root.islandSinkMuted ? root.barForeground : Tone.bar.background
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(14)
                      text: Math.round(root.islandVolume * 100) + "%"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.weight: Font.DemiBold
                      color: volPill.level > 0.9 && !root.islandSinkMuted ? Tone.bar.background : Util.alpha(root.barForeground, 0.8)
                    }
                    MouseArea {
                      id: volArea
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      property bool onIcon: false
                      function setFrom(mx) {
                        if (root.islandSink && root.islandSink.audio)
                          root.islandSink.audio.volume = Math.max(0, Math.min(1, mx / width))
                      }
                      onPressed: function(m) {
                        onIcon = m.x < volPill.height
                        if (!onIcon) setFrom(m.x)
                      }
                      onPositionChanged: function(m) { if (pressed && (!onIcon || m.x > volPill.height)) { onIcon = false; setFrom(m.x) } }
                      onClicked: function(m) {
                        if (onIcon && root.islandSink && root.islandSink.audio)
                          root.islandSink.audio.muted = !root.islandSink.audio.muted
                      }
                      onWheel: function(w) {
                        if (root.islandSink && root.islandSink.audio)
                          root.islandSink.audio.volume = Math.max(0, Math.min(1, root.islandVolume + (w.angleDelta.y > 0 ? 0.05 : -0.05)))
                      }
                    }
                    Accessible.role: Accessible.Slider
                    Accessible.name: "Volume"
                  }
                  CcRound {
                    glyph: "\u{F0493}"
                    label: "Audio settings"
                    onActivated: root.islandOpen_("omarchy.audio")
                  }
                }
              }
            }

            Component {
              id: ccActionsBlock
              CcBlock {
                holdable: !root.ccEditActions
                onSecondaryClicked: root.ccEditActions = !root.ccEditActions

                // Your buttons: hold one and slide it along to move it. The
                // faint + at the end edits which ones there are.
                Item {
                  id: actionRow
                  visible: !root.ccEditActions
                  Layout.fillWidth: true
                  implicitHeight: 44
                  readonly property int count: root.ccActions.length
                  readonly property real slotW: width / (count + 1)
                  property int carried: -1
                  property int carryTo: -1
                  property real carryX: 0
                  property real grabX: 0
                  Repeater {
                    model: root.ccActions
                    delegate: Item {
                      id: actionSlot
                      required property string modelData
                      required property int index
                      readonly property var act: root.ccAction(modelData)
                      readonly property bool isCarried: actionRow.carried === index
                      readonly property int place: {
                        var c = actionRow.carried, t = actionRow.carryTo
                        if (c < 0 || isCarried) return index
                        if (c < t && index > c && index <= t) return index - 1
                        if (c > t && index >= t && index < c) return index + 1
                        return index
                      }
                      width: actionRow.slotW
                      height: actionRow.height
                      x: isCarried ? actionRow.carryX : place * actionRow.slotW
                      z: isCarried ? 5 : 0
                      Behavior on x { enabled: !actionSlot.isCarried; NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
                      CcRound {
                        anchors.centerIn: parent
                        carry: true
                        scale: actionSlot.isCarried ? 1.12 : 1
                        border.width: actionSlot.isCarried ? 1.5 : 0
                        border.color: Util.alpha(Tone.accent, 0.85)
                        glyph: actionSlot.act ? actionSlot.act.glyph : ""
                        label: actionSlot.act ? actionSlot.act.label : ""
                        onActivated: root.ccRunAction(actionSlot.modelData)
                        onCarryStart: function(px, py) {
                          actionRow.grabX = mapToItem(actionSlot, px, py).x
                          actionRow.carryX = actionSlot.x
                          actionRow.carryTo = actionSlot.index
                          actionRow.carried = actionSlot.index
                          root.ccCarrying = true
                        }
                        onCarryMove: function(px, py) {
                          var p = mapToItem(actionRow, px, py)
                          actionRow.carryX = Math.max(0, Math.min(actionRow.width - actionRow.slotW * 2, p.x - actionRow.grabX))
                          actionRow.carryTo = Math.max(0, Math.min(actionRow.count - 1, Math.round(actionRow.carryX / actionRow.slotW)))
                        }
                        onCarryEnd: {
                          var from = actionRow.carried, to = actionRow.carryTo
                          actionRow.carried = -1
                          root.ccCarrying = false
                          if (from >= 0 && to >= 0 && to !== from)
                            root.ccSetActions(root.ccMoved(root.ccActions, from, to))
                        }
                      }
                    }
                  }
                  Item {
                    x: actionRow.count * actionRow.slotW
                    width: actionRow.slotW
                    height: actionRow.height
                    CcRound {
                      anchors.centerIn: parent
                      faint: true
                      glyph: "\u{F0415}"
                      label: "Edit buttons"
                      onActivated: root.ccEditActions = true
                    }
                  }
                }

                // Editing: yours on top (tap to take one off, hold and slide
                // to move it), what else there is below (tap to add).
                ColumnLayout {
                  visible: root.ccEditActions
                  Layout.fillWidth: true
                  spacing: Style.space(8)
                  RowLayout {
                    Layout.fillWidth: true
                    Text {
                      Layout.fillWidth: true
                      text: root.ccActions.length + " of " + root.ccActionMax + " buttons"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.weight: Font.DemiBold
                      color: Util.alpha(root.barForeground, 0.7)
                    }
                    Rectangle {
                      implicitWidth: doneLabel.implicitWidth + Style.space(20)
                      implicitHeight: 28
                      radius: 14
                      color: doneArea.containsMouse ? Util.alpha(Tone.accent, 0.85) : Tone.accent
                      Text {
                        id: doneLabel
                        anchors.centerIn: parent
                        text: "Done"
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.weight: Font.DemiBold
                        color: Tone.bar.background
                      }
                      MouseArea {
                        id: doneArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.ccEditActions = false
                      }
                    }
                  }

                  // Yours, in order. Hold one and slide it along to move it.
                  Item {
                    id: mineRow
                    Layout.fillWidth: true
                    implicitHeight: 52
                    readonly property int n: Math.max(1, root.ccActions.length)
                    readonly property real slotW: width / root.ccActionMax
                    property int carried: -1
                    property real carryX: 0
                    property int carryTo: -1
                    Repeater {
                      model: root.ccActions
                      delegate: Item {
                        id: mine
                        required property string modelData
                        required property int index
                        readonly property var act: root.ccAction(modelData)
                        readonly property bool isCarried: mineRow.carried === index
                        readonly property int place: {
                          var c = mineRow.carried, t = mineRow.carryTo
                          if (c < 0 || isCarried) return index
                          if (c < t && index > c && index <= t) return index - 1
                          if (c > t && index >= t && index < c) return index + 1
                          return index
                        }
                        width: mineRow.slotW
                        height: mineRow.height
                        x: isCarried ? mineRow.carryX : place * mineRow.slotW
                        z: isCarried ? 5 : 0
                        Behavior on x { enabled: !mine.isCarried; NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
                        CcRound {
                          anchors.centerIn: parent
                          holdable: false
                          badge: "\u2212"
                          glyph: mine.act ? mine.act.glyph : ""
                          label: mine.act ? mine.act.label : ""
                          scale: mine.isCarried ? 1.12 : 1
                          onActivated: {
                            var keys = root.ccActions.slice()
                            keys.splice(mine.index, 1)
                            root.ccSetActions(keys)
                          }
                        }
                        // Holding takes it up; sliding moves it; a tap still takes it off.
                        MouseArea {
                          anchors.fill: parent
                          pressAndHoldInterval: root.ccHoldMs
                          cursorShape: mine.isCarried ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                          property real grabX: 0
                          onClicked: {
                            var keys = root.ccActions.slice()
                            keys.splice(mine.index, 1)
                            root.ccSetActions(keys)
                          }
                          onPressAndHold: function(m) {
                            grabX = m.x
                            mineRow.carryX = mine.x
                            mineRow.carryTo = mine.index
                            mineRow.carried = mine.index
                          }
                          onPositionChanged: function(m) {
                            if (!mine.isCarried) return
                            var p = mapToItem(mineRow, m.x, m.y)
                            mineRow.carryX = Math.max(0, Math.min(mineRow.width - mine.width, p.x - grabX))
                            mineRow.carryTo = Math.max(0, Math.min(root.ccActions.length - 1,
                              Math.round(mineRow.carryX / mineRow.slotW)))
                          }
                          onReleased: {
                            if (!mine.isCarried) return
                            var from = mineRow.carried, to = mineRow.carryTo
                            mineRow.carried = -1
                            if (to !== from && to >= 0) {
                              var keys = root.ccActions.slice()
                              var k = keys.splice(from, 1)[0]
                              keys.splice(to, 0, k)
                              root.ccSetActions(keys)
                            }
                          }
                          onCanceled: mineRow.carried = -1
                        }
                      }
                    }
                  }

                  Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Util.alpha(root.barForeground, 0.1)
                  }

                  // The rest of the tray.
                  GridLayout {
                    Layout.fillWidth: true
                    columns: root.ccActionMax
                    rowSpacing: Style.space(6)
                    columnSpacing: 0
                    Repeater {
                      model: root.ccActionsSpare
                      delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 52
                        opacity: root.ccActions.length >= root.ccActionMax ? 0.4 : 1
                        CcRound {
                          anchors.centerIn: parent
                          holdable: false
                          badge: "+"
                          glyph: parent.modelData.glyph
                          label: parent.modelData.label
                          onActivated: {
                            if (root.ccActions.length >= root.ccActionMax) return
                            root.ccSetActions(root.ccActions.concat([parent.modelData.key]))
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // The time, the weather and the month, dropping out of the island
      // when its clock is clicked (or pointed at, where clocks open so).
      Item {
        id: islandTimeZone
        readonly property int size: root.islandTimeSize
        visible: root.islandShowing === "time" && barWindow.islandT > 0.01
        opacity: Math.max(0, barWindow.islandT * 2 - 1)
        enabled: barWindow.islandT > 0.8
        x: !root.vertical ? 0 : (root.position === "left" ? root.barSize : parent.width - root.barSize - size)
        y: root.vertical ? 0 : (root.position === "top" ? root.barSize : parent.height - root.barSize - size)
        width: root.vertical ? size : parent.width
        height: root.vertical ? parent.height : size
        readonly property var w: root.islandWeather
        readonly property var sky: w && w.current ? root.islandSky(w.current.weather_code, w.current.is_day === 1) : null

        Item {
          id: islandTimeFace
          anchors.centerIn: parent
          width: root.vertical ? parent.height : parent.width
          height: root.vertical ? parent.width : parent.height
          rotation: !root.vertical ? 0 : (root.position === "left" ? -90 : 90)

          Rectangle {
            color: Util.alpha(root.barForeground, 0.1)
            x: Style.space(14)
            y: root.position === "bottom" ? parent.height - 1 : 0
            width: parent.width - Style.space(28)
            height: 1
          }

          // As wide as the island: it grows with it, and on a narrow
          // island the month goes under the time instead of beside it.
          GridLayout {
            id: islandTimeBody
            readonly property real avail: Math.max(160, islandTimeFace.width - Style.space(14) * 2)
            readonly property bool stacked: avail < 440
            // One day of the month, in pixels.
            readonly property int cell: Math.round(Math.max(24, Math.min(48,
              stacked ? (avail - Style.space(8)) / 7 : avail * 0.42 / 7)))
            readonly property int clockSize: Math.round(Math.max(34, Math.min(72, avail * (stacked ? 0.14 : 0.08))))
            width: avail
            anchors.centerIn: parent
            columns: stacked ? 1 : 2
            columnSpacing: Style.space(18)
            rowSpacing: Style.space(12)

            // The time, the day, and the weather under them.
            ColumnLayout {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignTop
              spacing: Style.space(2)
              Text {
                text: root.islandNow.toLocaleTimeString(Qt.locale(), "HH:mm")
                font.family: root.fontFamily
                font.pixelSize: islandTimeBody.clockSize
                font.weight: Font.DemiBold
                color: root.barForeground
              }
              Text {
                text: root.islandNow.toLocaleDateString(Qt.locale(), "dddd d MMMM")
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                color: Util.alpha(root.barForeground, 0.72)
              }
              Item { implicitHeight: Style.space(8) }
              RowLayout {
                visible: !!islandTimeZone.sky
                spacing: Style.space(8)
                Text {
                  text: islandTimeZone.sky ? islandTimeZone.sky.glyph : ""
                  font.family: root.fontFamily
                  font.pixelSize: 28
                  color: Tone.accent
                }
                ColumnLayout {
                  spacing: 0
                  Text {
                    text: islandTimeZone.w ? Math.round(islandTimeZone.w.current.temperature_2m) + "°  " + islandTimeZone.sky.label : ""
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.weight: Font.DemiBold
                    color: root.barForeground
                  }
                  Text {
                    text: islandTimeZone.w
                      ? ((root.islandPlace && root.islandPlace.name ? root.islandPlace.name + " · " : "")
                        + "feels " + Math.round(islandTimeZone.w.current.apparent_temperature) + "°")
                      : ""
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    color: Util.alpha(root.barForeground, 0.6)
                  }
                }
              }
              Text {
                visible: !islandTimeZone.sky
                text: root.islandPlace ? "Fetching the weather…" : "Set a place in the weather panel for the weather here"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                color: Util.alpha(root.barForeground, 0.6)
              }
              // The next three days.
              RowLayout {
                visible: !!(islandTimeZone.w && islandTimeZone.w.daily)
                Layout.topMargin: Style.space(6)
                spacing: Style.space(14)
                Repeater {
                  model: islandTimeZone.w && islandTimeZone.w.daily ? [1, 2, 3] : []
                  delegate: ColumnLayout {
                    required property int modelData
                    readonly property var daily: islandTimeZone.w.daily
                    spacing: 0
                    Text {
                      Layout.alignment: Qt.AlignHCenter
                      text: new Date(String(parent.daily.time[parent.modelData]) + "T12:00").toLocaleDateString(Qt.locale(), "ddd")
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      color: Util.alpha(root.barForeground, 0.6)
                    }
                    Text {
                      Layout.alignment: Qt.AlignHCenter
                      text: root.islandSky(parent.daily.weather_code[parent.modelData], true).glyph
                      font.family: root.fontFamily
                      font.pixelSize: 16
                      color: root.barForeground
                    }
                    Text {
                      Layout.alignment: Qt.AlignHCenter
                      text: Math.round(parent.daily.temperature_2m_max[parent.modelData]) + "° " + Math.round(parent.daily.temperature_2m_min[parent.modelData]) + "°"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      color: Util.alpha(root.barForeground, 0.8)
                    }
                  }
                }
              }
            }

            // The month.
            ColumnLayout {
              Layout.alignment: islandTimeBody.stacked ? (Qt.AlignTop | Qt.AlignHCenter) : (Qt.AlignTop | Qt.AlignRight)
              Layout.fillWidth: false
              Layout.preferredWidth: islandTimeBody.cell * 7
              spacing: Style.space(4)
              RowLayout {
                Layout.fillWidth: true
                IslandIconButton {
                  glyph: "\u{F0141}"
                  label: "Previous month"
                  implicitWidth: 22
                  implicitHeight: 22
                  onActivated: root.islandCalendarMonth -= 1
                }
                Text {
                  Layout.fillWidth: true
                  horizontalAlignment: Text.AlignHCenter
                  text: root.islandMonth.title
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.weight: Font.DemiBold
                  color: root.barForeground
                  MouseArea {
                    anchors.fill: parent
                    enabled: root.islandCalendarMonth !== 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.islandCalendarMonth = 0
                  }
                }
                IslandIconButton {
                  glyph: "\u{F0142}"
                  label: "Next month"
                  implicitWidth: 22
                  implicitHeight: 22
                  onActivated: root.islandCalendarMonth += 1
                }
              }
              Grid {
                columns: 7
                Repeater {
                  model: ["M", "T", "W", "T", "F", "S", "S"]
                  delegate: Text {
                    required property string modelData
                    width: islandTimeBody.cell
                    height: Math.round(islandTimeBody.cell * 0.6)
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    color: Util.alpha(root.barForeground, 0.5)
                  }
                }
                Repeater {
                  model: root.islandMonth.cells
                  delegate: Item {
                    required property int modelData
                    required property int index
                    width: islandTimeBody.cell
                    height: Math.round(islandTimeBody.cell * 0.92)
                    readonly property bool today: modelData === root.islandMonth.today
                    Rectangle {
                      anchors.centerIn: parent
                      width: Math.round(islandTimeBody.cell * 0.85)
                      height: width
                      radius: width / 2
                      visible: parent.today
                      color: Tone.accent
                    }
                    Text {
                      anchors.centerIn: parent
                      text: parent.modelData > 0 ? String(parent.modelData) : ""
                      font.family: root.fontFamily
                      font.pixelSize: Math.max(Style.font.caption, Math.round(islandTimeBody.cell * 0.42))
                      font.weight: parent.today ? Font.DemiBold : Font.Normal
                      color: parent.today ? Tone.bar.background
                        : (parent.index % 7 >= 5 ? Util.alpha(root.barForeground, 0.55) : root.barForeground)
                    }
                  }
                }
              }
            }
          }
        }
      }

      // A notification, dropping out of the island at the island's own
      // width. Click it to open what it is about; its buttons and the close
      // mark act on it in the notification daemon, which still owns it.
      Item {
        id: islandNoteZone
        readonly property int size: root.islandNoteSize
        readonly property var note: root.islandNote
        // Held through the fold back, so it never blanks while closing.
        property var shownNote: null
        onNoteChanged: if (note) shownNote = note
        readonly property var n: note || shownNote
        visible: root.islandShowing === "note" && !!n && barWindow.islandT > 0.01
        opacity: Math.max(0, barWindow.islandT * 2 - 1)
        enabled: barWindow.islandT > 0.8 && !!note
        x: !root.vertical ? 0 : (root.position === "left" ? root.barSize : parent.width - root.barSize - size)
        y: root.vertical ? 0 : (root.position === "top" ? root.barSize : parent.height - root.barSize - size)
        width: root.vertical ? size : parent.width
        height: root.vertical ? parent.height : size
        readonly property string key: n ? String(n.key || "") : ""

        // Drawn as on a top edge, then turned so its top faces the edge:
        // on a side edge it runs along the island, sideways.
        Item {
          id: islandNoteFace
          anchors.centerIn: parent
          width: root.vertical ? parent.height : parent.width
          height: root.vertical ? parent.width : parent.height
          rotation: !root.vertical ? 0 : (root.position === "left" ? -90 : 90)

          Rectangle {
            color: Util.alpha(root.barForeground, 0.1)
            x: Style.space(14)
            y: root.position === "bottom" ? parent.height - 1 : 0
            width: parent.width - Style.space(28)
            height: 1
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: if (islandNoteZone.key) root.islandNoteCall("islandActivate", [islandNoteZone.key])
          }

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(10)
            anchors.topMargin: Style.space(10)
            anchors.bottomMargin: Style.space(10)
            spacing: Style.space(12)

            // The picture it came with, else its app's icon, else its glyph.
            ClippingRectangle {
              id: noteIcon
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: 44
              implicitHeight: 44
              radius: 10
              color: islandNoteZone.n && islandNoteZone.n.urgent ? Util.alpha(Tone.urgent, 0.28) : Util.alpha(root.barForeground, 0.12)
              readonly property string picture: {
                var n = islandNoteZone.n
                if (!n) return ""
                var img = String(n.image || "")
                if (img) return img.indexOf("/") === 0 ? "file://" + img : img
                var icon = String(n.appIcon || "")
                if (!icon) return ""
                if (icon.indexOf("/") === 0) return "file://" + icon
                return icon.indexOf("://") > 0 ? icon : "image://icon/" + icon
              }
              Image {
                id: noteImage
                anchors.fill: parent
                anchors.margins: String(islandNoteZone.n && islandNoteZone.n.image || "") ? 0 : 6
                source: noteIcon.picture
                visible: status === Image.Ready
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 88
                sourceSize.height: 88
                asynchronous: true
              }
              Text {
                anchors.centerIn: parent
                visible: noteImage.status !== Image.Ready
                text: islandNoteZone.n && islandNoteZone.n.glyph ? String(islandNoteZone.n.glyph) : "\u{F009A}"
                font.family: root.fontFamily
                font.pixelSize: 20
                color: root.barForeground
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              spacing: 1
              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(6)
                Text {
                  Layout.fillWidth: true
                  text: islandNoteZone.n ? String(islandNoteZone.n.app || "") : ""
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: Util.alpha(root.barForeground, 0.62)
                }
                // More waiting behind this one.
                Text {
                  visible: root.islandNotes.length > 1
                  text: "+" + (root.islandNotes.length - 1)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  color: Tone.accent
                }
              }
              Text {
                Layout.fillWidth: true
                text: islandNoteZone.n ? String(islandNoteZone.n.summary || "") : ""
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
                color: root.barForeground
              }
              Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: islandNoteZone.n ? String(islandNoteZone.n.body || "") : ""
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                color: Util.alpha(root.barForeground, 0.78)
              }
            }

            // Its own buttons (two at most), then the close mark.
            Repeater {
              model: islandNoteZone.n && Array.isArray(islandNoteZone.n.deeds) ? islandNoteZone.n.deeds : []
              delegate: Rectangle {
                id: deedChip
                required property var modelData
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Math.min(120, deedText.implicitWidth + Style.space(18))
                implicitHeight: 28
                radius: 14
                color: deedArea.containsMouse ? Util.alpha(Tone.accent, 0.32) : Util.alpha(Tone.accent, 0.18)
                Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
                Text {
                  id: deedText
                  anchors.centerIn: parent
                  width: Math.min(implicitWidth, 120 - Style.space(18))
                  text: String(deedChip.modelData.label || "")
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  color: root.barForeground
                }
                MouseArea {
                  id: deedArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.islandNoteCall("islandDeed", [islandNoteZone.key, String(deedChip.modelData.n)])
                }
                Accessible.role: Accessible.Button
                Accessible.name: deedText.text
                Accessible.onPressAction: root.islandNoteCall("islandDeed", [islandNoteZone.key, String(deedChip.modelData.n)])
              }
            }
            Item {
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: 26
              implicitHeight: 26
              Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: closeArea.containsMouse ? Util.alpha(root.barForeground, Ix.selected * 0.6) : "transparent"
                Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
              }
              Text {
                anchors.centerIn: parent
                text: "\u{F0156}"
                font.family: root.fontFamily
                font.pixelSize: 14
                color: Util.alpha(root.barForeground, 0.72)
              }
              MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.islandNoteCall("islandDismiss", [islandNoteZone.key])
              }
              Accessible.role: Accessible.Button
              Accessible.name: "Dismiss"
              Accessible.onPressAction: root.islandNoteCall("islandDismiss", [islandNoteZone.key])
            }
          }
        }
      }

      // Drop insertion indicator shown on the bar while dragging a button.
      Rectangle {
        id: dropIndicator
        z: 30
        readonly property var ind: root.dragSource && root.dragTarget && root.dragTarget.indicator
          ? root.dragTarget.indicator : null
        property bool animatePos: false
        property real indX: 0
        property real indY: 0
        property real indW: 2
        property bool hasShown: false
        property real indH: 2

        onIndChanged: {
          if (!ind) {
            animatePos = false
            hasShown = false
            return
          }
          var wasHidden = !hasShown
          hasShown = true
          if (wasHidden) animatePos = false
          indX = Math.round(ind.x)
          indY = Math.round(ind.y)
          indW = Math.max(2, Math.round(ind.w))
          indH = Math.max(2, Math.round(ind.h))
          if (wasHidden) Qt.callLater(function() { if (dropIndicator.ind) dropIndicator.animatePos = true })
        }

        visible: !!ind && !root.dragRemoveArmed
        x: indX
        y: indY
        width: indW
        height: indH
        radius: 1
        color: Tone.accent

        Behavior on x { enabled: dropIndicator.animatePos; NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: dropIndicator.animatePos; NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
      }
    }

    // The island's shoulders: concave fillets either side where it meets its
    // edge, so it reads as hanging from the frame like a notch.
    Repeater {
      model: root.island ? ["start", "end"] : []
      delegate: Canvas {
        id: shoulder
        required property string modelData
        readonly property int s: barWindow.shoulder
        readonly property string edge: barWindow.surfaceEdge
        readonly property bool atStart: modelData === "start"
        readonly property color fill: root.surfaceColor
        width: s
        height: s
        opacity: barSurface.opacity
        visible: !root.transparent && barSurface.visible
        x: {
          if (edge === "top" || edge === "bottom") return atStart ? barSurface.x - s : barSurface.x + barSurface.width
          return edge === "left" ? barSurface.x : barSurface.x + barSurface.width - s
        }
        y: {
          if (edge === "left" || edge === "right") return atStart ? barSurface.y - s : barSurface.y + barSurface.height
          return edge === "top" ? barSurface.y : barSurface.y + barSurface.height - s
        }
        // The corner that touches both the edge and the island.
        readonly property real cx: edge === "top" || edge === "bottom" ? (atStart ? s : 0) : (edge === "left" ? 0 : s)
        readonly property real cy: edge === "left" || edge === "right" ? (atStart ? s : 0) : (edge === "top" ? 0 : s)
        onFillChanged: requestPaint()
        onCxChanged: requestPaint()
        onCyChanged: requestPaint()
        onSChanged: requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          ctx.fillStyle = fill
          ctx.beginPath()
          ctx.moveTo(cx, cy)
          // Along the edge, then the concave curve back to the island's side.
          var ex = cx === 0 ? s : 0, ey = cy === 0 ? s : 0
          var alongX = edge === "top" || edge === "bottom"
          var p1x = alongX ? ex : cx, p1y = alongX ? cy : ey
          var p2x = alongX ? cx : ex, p2y = alongX ? ey : cy
          var a0 = Math.atan2(p1y - ey, p1x - ex), a1 = Math.atan2(p2y - ey, p2x - ex)
          var d = a1 - a0
          while (d > Math.PI) d -= 2 * Math.PI
          while (d <= -Math.PI) d += 2 * Math.PI
          ctx.lineTo(p1x, p1y)
          ctx.arc(ex, ey, s, a0, a1, d < 0)
          ctx.closePath()
          ctx.fill()
        }
      }
    }

    // Hover tooltip popup anchored to the hovered widget on this bar.
    PopupWindow {
      id: tooltipWindow
      visible: root.tooltipShown && root.tooltipTarget !== null && root.tooltipText !== ""
        && root.targetBelongsToWindow(root.tooltipTarget, barWindow)
      color: "transparent"
      mask: Region {}
      implicitWidth: Math.ceil(tipBox.implicitWidth)
      implicitHeight: Math.ceil(tipBox.implicitHeight)

      anchor.window: barWindow
      anchor.item: root.tooltipTarget
      anchor.edges: root.position === "top" ? Edges.Bottom
        : root.position === "bottom" ? Edges.Top
        : root.position === "left" ? Edges.Right : Edges.Left
      // qmllint disable unresolved-type
      anchor.gravity: anchor.edges
      // qmllint enable unresolved-type
      anchor.adjustment: PopupAdjustment.Slide
      anchor.margins.top: root.position === "top" ? Style.space(4) : 0
      anchor.margins.bottom: root.position === "bottom" ? Style.space(4) : 0
      anchor.margins.left: root.position === "left" ? Style.space(4) : 0
      anchor.margins.right: root.position === "right" ? Style.space(4) : 0

      Rectangle {
        id: tipBox
        implicitWidth: tipLabel.implicitWidth + Style.space(14)
        implicitHeight: tipLabel.implicitHeight + Style.space(8)
        radius: Math.min(Style.space(4), Style.cornerRadius)
        color: Tone.tooltip ? Tone.tooltip.background : Tone.popups.background
        border.width: 1
        border.color: Tone.tooltip ? Tone.tooltip.border : Tone.popups.border

        Text {
          id: tipLabel
          anchors.centerIn: parent
          text: root.tooltipText
          textFormat: Text.PlainText
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: Tone.tooltip ? Tone.tooltip.text : Tone.popups.text
        }
      }
    }
  }

  // Visual-only floating drag ghost that follows the pointer on this display.
  PanelWindow {
    id: dragGhostWindow
    screen: root.targetScreen
    visible: !!root.targetScreen && (!!root.dragSource || root.barDragActive)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omagami-bar-drag-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Empty input mask so the ghost never steals the active pointer grab.
    mask: Region {}

    // Where the bar lands when the whole bar is being dragged.
    Rectangle {
      id: edgePreview
      visible: root.barDragActive && root.barDragEdge !== ""
      readonly property bool vert: root.barDragEdge === "left" || root.barDragEdge === "right"
      readonly property int thick: root.barSize
      readonly property int inset: root.island ? 0 : Style.space(6)
      // The Island lands as a notch where it is let go along the edge.
      readonly property real islandLen: barWindow.fullLength
      readonly property real islandAt: {
        var len = vert ? parent.height : parent.width
        var p = vert ? root.barDragScreenY : root.barDragScreenX
        if (Math.abs(p / Math.max(1, len) - 0.5) < 0.04) p = len / 2
        return Math.max(islandLen / 2, Math.min(len - islandLen / 2, p))
      }
      x: root.barDragEdge === "right" ? parent.width - thick - inset
        : (root.island && !vert ? islandAt - islandLen / 2 : inset)
      y: root.barDragEdge === "bottom" ? parent.height - thick - inset
        : (root.island && vert ? islandAt - islandLen / 2 : inset)
      width: vert ? thick : (root.island ? islandLen : parent.width - inset * 2)
      height: vert ? (root.island ? islandLen : parent.height - inset * 2) : thick
      radius: root.island ? thick / 2 : Math.min(Style.space(8), Style.cornerRadius)
      color: Util.alpha(Tone.accent, 0.16)
      border.width: 2
      border.color: Util.alpha(Tone.accent, 0.8)
      Behavior on x { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      Behavior on y { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      Behavior on width { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
    }

    Item {
      visible: !!root.dragSource
      x: Math.round(root.dragScreenX - root.dragOffsetX)
      y: Math.round(root.dragScreenY - root.dragOffsetY)
      width: Math.max(Style.space(18), root.dragGhostWidth)
      height: Math.max(Style.space(18), root.dragGhostHeight)
      scale: root.dragRemoveArmed ? 0.82 : 1.0
      opacity: root.dragRemoveArmed ? 0.52 : 0.94

      Behavior on scale { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      Behavior on opacity { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }

      Rectangle {
        anchors.fill: parent
        radius: Math.min(Style.space(6), Style.cornerRadius)
        color: Util.alpha(Tone.bar.background, root.transparent ? 0.55 : 0.88)
        border.width: 1
        border.color: root.dragRemoveArmed
          ? Util.alpha(Tone.urgent, 0.8)
          : Util.alpha(Tone.accent, 0.72)
      }

      Image {
        anchors.fill: parent
        source: root.dragImageUrl
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.9
      }
    }
  }
}
