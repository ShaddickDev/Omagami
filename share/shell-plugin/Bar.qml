import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons as Commons

// Omagami's full-bar plugin entry for omarchy-shell.
// Hosts one isolated MonitorBar per connected display with independent
// per-monitor settings from ~/.config/omarchy/shell.json (bar.monitors),
// while remaining cleanly interoperable with Station's non-clashing features.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})
  property bool barConfigInjected: false
  property var shell: null
  property var manifest: null
  property var instances: []

  onBarConfigChanged: barConfigInjected = true

  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  readonly property string barOffPath: stateHome + "/omarchy/toggles/bar-off"
  property bool barHidden: false
  property bool pendingSyncHidden: false

  // A width being dragged on Omagami's Width slider: followed live, like a
  // drag on the bar's own edge, until the saved size comes back.
  property var widthPreview: ({ percent: -1, monitors: [] })
  FileView {
    id: widthPreviewFile
    path: root.stateHome + "/omagami/bar-preview.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var p = JSON.parse(text())
        if (p && typeof p === "object") root.widthPreview = p
      } catch (e) {}
    }
  }
  function previewFor(name) {
    var p = widthPreview
    if (!p || !(Number(p.percent) >= 0) || !p.monitors || p.monitors.indexOf(String(name || "")) === -1) return -1
    return Number(p.percent)
  }

  // Wallpaper colours: while they're on, a new wallpaper gets a new palette.
  // A wallpaper change has no hook, so the link is checked every few seconds,
  // and only while the setting is on.
  property bool wallColorsOn: false
  FileView {
    path: root.stateHome + "/omagami"
    watchChanges: true
    printErrors: false
    onFileChanged: wallColorsMode.reload()
  }
  FileView {
    id: wallColorsMode
    path: root.stateHome + "/omagami/wallpaper-colors.mode"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.wallColorsOn = text().trim() === "omagami" || text().trim() === "system"
    onLoadFailed: root.wallColorsOn = false
  }
  Timer {
    interval: 3000
    repeat: true
    running: root.wallColorsOn
    onTriggered: if (!wallColorsSync.running) wallColorsSync.running = true
  }
  Process {
    id: wallColorsSync
    command: ["sh", "-c", "s=\"$1/omagami/wallpaper-colors\"; w=$(readlink -f \"$1/omarchy/current/background\"); "
      + "[ \"$w\" = \"$(cat \"$s/source\" 2>/dev/null)\" ] || exec \"$HOME/.local/share/omagami/omagami-wallpaper-colors\" sync",
      "--", root.stateHome]
  }

  FileView {
    id: togglesDirWatch
    path: root.stateHome + "/omarchy/toggles"
    watchChanges: true
    printErrors: false
    onFileChanged: root.syncHidden()
  }

  Process {
    id: barHiddenProbe
    command: ["sh", "-c", "test -f \"$1\" && printf yes || printf no", "--", root.barOffPath]
    stdout: StdioCollector {
      onStreamFinished: {
        var res = text.trim()
        if (res === "yes" || res === "no")
          root.barHidden = (res === "yes")
      }
    }
    onExited: {
      if (root.pendingSyncHidden) {
        root.pendingSyncHidden = false
        barHiddenProbe.running = true
      }
    }
  }

  function syncHidden() {
    if (barHiddenProbe.running) {
      pendingSyncHidden = true
      return
    }
    barHiddenProbe.running = true
  }

  // Centralized Hyprland IPC refresh across all monitors (avoids N-monitor duplicate refreshes).
  property int fullscreenRefreshSerial: 0
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var n = event ? String(event.name || "") : ""
      if (n === "fullscreen" || n === "workspacev2" || n === "activewindowv2"
          || n === "moveworkspacev2" || n === "closewindow" || n === "openwindow"
          || n === "activespecial") {
        Hyprland.refreshToplevels()
        root.fullscreenRefreshSerial++
      }
      if (n === "workspacev2" || n === "moveworkspacev2" || n === "changeworkspaceid"
          || n === "focusedmonv2") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  readonly property string focusedScreenName: Hyprland.focusedMonitor
    ? String(Hyprland.focusedMonitor.name || "") : ""
  readonly property string position: validPosition(monitorEntry(focusedScreenName).position || defaultPosition())
  readonly property bool vertical: position === "left" || position === "right"
  readonly property int barSize: preferredInstance()
    ? preferredInstance().barSize : (vertical ? Commons.Style.bar.sizeVertical : Commons.Style.bar.sizeHorizontal)
  readonly property string fontFamily: Commons.Style.font.family

  // Compile BarWidget.qml directly when the host registry leaves unplaced widgets uncompiled.
  property var omagamiWidgetComponent: null
  property bool omagamiWidgetReady: false
  property bool registryRefreshTriggered: false
  readonly property bool hostReady: root.barConfigInjected
    && !!root.barWidgetRegistry && !!root.shell && root.omagamiWidgetReady

  // Workaround for omarchy-shell's PluginBarWidgetRegistryApi createObject()
  // snapshot (which drops QQmlComponent* pointers when re-created after switching
  // back from omarchy.bar). A lightweight rescanPlugins() triggers syncPluginApis()
  // direct JS assignment and restores all widget components in place.
  function ensureWidgetComponentsFresh() {
    if (registryRefreshTriggered || !barWidgetRegistry || !barWidgetRegistry.widgets) return
    var widgets = barWidgetRegistry.widgets
    var keys = Object.keys(widgets)
    if (keys.length === 0) return
    for (var i = 0; i < keys.length; i++) {
      if (widgets[keys[i]] && widgets[keys[i]].component) return
    }
    registryRefreshTriggered = true
    Quickshell.execDetached(["omarchy-shell", "shell", "rescanPlugins"])
  }

  onBarWidgetRegistryChanged: ensureWidgetComponentsFresh()
  onHostReadyChanged: if (hostReady) ensureWidgetComponentsFresh()

  function compileOmagamiWidget() {
    if (omagamiWidgetComponent || omagamiWidgetReady) return
    var comp = Qt.createComponent(Qt.resolvedUrl("BarWidget.qml"))
    if (comp.status === Component.Ready) {
      omagamiWidgetComponent = comp
      omagamiWidgetReady = true
    } else if (comp.status === Component.Loading) {
      comp.statusChanged.connect(function() {
        if (comp.status === Component.Ready) {
          root.omagamiWidgetComponent = comp
          root.omagamiWidgetReady = true
        } else if (comp.status === Component.Error) {
          console.warn("Omagami BarWidget error: " + comp.errorString())
          root.omagamiWidgetReady = true
        }
      })
    } else {
      console.warn("Omagami BarWidget error: " + comp.errorString())
      omagamiWidgetReady = true
    }
  }

  // Installs the Omagami app from this plugin's own checkout, or updates it
  // after the plugin is updated (bin/install-app does nothing when it is
  // current). Waits a little so it never competes with the shell starting.
  readonly property string appInstaller: {
    var u = String(Qt.resolvedUrl("../../bin/install-app"))
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.slice(7)) : ""
  }
  Timer {
    interval: 8000
    running: true
    onTriggered: if (parent.appInstaller)
      Quickshell.execDetached(["sh", "-c", '[ -x "$1" ] && exec "$1" --auto', "sh", parent.appInstaller])
  }

  Component.onCompleted: {
    compileOmagamiWidget()
    syncHidden()
  }

  Component.onDestruction: {
    if (omagamiWidgetComponent) {
      omagamiWidgetComponent.destroy()
      omagamiWidgetComponent = null
    }
  }

  function validPosition(value) {
    var s = String(value || "")
    return ["top", "bottom", "left", "right"].indexOf(s) !== -1 ? s : "top"
  }

  function defaultPosition() {
    return validPosition(barConfig && barConfig.position)
  }

  function defaultBackground() {
    var bg = String(barConfig && barConfig.background || "opaque")
    if (bg === "clear" || bg === "none" || bg === "transparent") return "transparent"
    if (bg === "glassy" || bg === "blur") return "blur"
    return "solid"
  }

  function monitorEntry(name) {
    var rows = barConfig && barConfig.monitors
    var row = rows && typeof rows === "object" ? rows[String(name || "")] : null
    return row && typeof row === "object" ? row : ({})
  }

  function configuredEnabledCount() {
    var count = 0
    for (var i = 0; i < Quickshell.screens.length; i++) {
      if (monitorEntry(Quickshell.screens[i].name).enabled !== false) count++
    }
    return count
  }

  function enabledFor(screen) {
    if (!screen) return false
    if (configuredEnabledCount() > 0) return monitorEntry(screen.name).enabled !== false
    return Quickshell.screens.length > 0 && screen === Quickshell.screens[0]
  }

  function configFor(screen) {
    var copy = JSON.parse(JSON.stringify(barConfig || {}))
    var entry = monitorEntry(screen ? screen.name : "")
    copy.position = validPosition(entry.position || copy.position)
    copy.widthPercent = Number(entry.width) >= 15 ? Math.min(100, Math.round(Number(entry.width) * 10) / 10) : 100
    copy.height = Number(entry.height) > 0 ? Math.round(Number(entry.height)) : 0
    copy.background = ["solid", "blur", "transparent"].indexOf(entry.background) !== -1
      ? entry.background : defaultBackground()
    // Pill is the only shape besides the Island now.
    copy.style = "pill"
    var iw = Number(entry.islandWidth)
    copy.islandWidth = isFinite(iw) ? Math.max(0, Math.min(100, iw)) : 0
    var off = Number(entry.islandOffset)
    copy.islandOffset = isFinite(off) ? Math.max(0, Math.min(1, off)) : 0.5
    return copy
  }

  function hostBackground(bg) {
    if (bg === "transparent") return "none"
    if (bg === "blur") return "glassy"
    return "opaque"
  }

  function allMonitorsShareBarSettings() {
    if (Quickshell.screens.length <= 1) return true
    var ref = configFor(Quickshell.screens[0])
    var refEnabled = monitorEntry(Quickshell.screens[0].name).enabled !== false
    for (var i = 1; i < Quickshell.screens.length; i++) {
      var cur = configFor(Quickshell.screens[i])
      var curEnabled = monitorEntry(Quickshell.screens[i].name).enabled !== false
      if (curEnabled !== refEnabled || cur.position !== ref.position
          || cur.widthPercent !== ref.widthPercent || cur.height !== ref.height
          || cur.background !== ref.background || cur.islandWidth !== ref.islandWidth)
        return false
    }
    return true
  }

  function cycleMonitorBackground(screenName) {
    if (!screenName || !root.shell || typeof root.shell.mutateShellConfig !== "function") return
    var order = ["solid", "blur", "transparent"]
    var current = monitorEntry(screenName).background || defaultBackground()
    var next = order[(order.indexOf(current) + 1) % order.length]
    var syncAll = allMonitorsShareBarSettings()
    root.shell.mutateShellConfig(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      config.bar.id = "omagami.bar"
      if (!config.bar.monitors || typeof config.bar.monitors !== "object") config.bar.monitors = {}
      var targets = []
      if (syncAll) {
        for (var i = 0; i < Quickshell.screens.length; i++) {
          if (Quickshell.screens[i] && Quickshell.screens[i].name)
            targets.push(String(Quickshell.screens[i].name))
        }
      }
      if (targets.length === 0) targets = [screenName]
      for (var j = 0; j < targets.length; j++) {
        var name = targets[j]
        var row = config.bar.monitors[name]
        if (!row || typeof row !== "object") row = {
          enabled: true,
          position: validPosition(config.bar.position),
          width: 100,
          height: 0,
          background: next,
          style: "default",
          contentSize: 0
        }
        row.background = next
        config.bar.monitors[name] = row
      }
      if (syncAll) config.bar.background = hostBackground(next)
    })
  }

  function registerInstance(instance) {
    if (!instance || instances.indexOf(instance) !== -1) return
    instances = instances.concat([instance])
  }

  function unregisterInstance(instance) {
    instances = instances.filter(function(item) { return item && item !== instance })
  }

  function closePeerPopouts(source) {
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i] !== source) instances[i].closeActivePopout()
    }
  }

  function moduleWidgets(pluginId) {
    var out = []
    for (var i = 0; i < instances.length; i++) {
      if (instances[i]) out = out.concat(instances[i].ownWidgets(pluginId))
    }
    return out
  }

  function preferredInstance() {
    var focused = focusedScreenName
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i].targetScreenName === focused) return instances[i]
    }
    for (var j = 0; j < instances.length; j++) {
      if (instances[j] && instances[j].targetScreen) return instances[j]
    }
    return null
  }

  readonly property var activePopout: {
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i].activePopout) return instances[i].activePopout
    }
    return null
  }

  function drawn() {
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i].targetScreen) return true
    }
    return false
  }

  function summonBarWidget(pluginId) {
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i].isBarWidgetOpen(pluginId))
        return instances[i].summonBarWidget(pluginId)
    }
    var inst = preferredInstance()
    return inst ? inst.summonBarWidget(pluginId) : false
  }

  function panelWidgetIdAt(region, index) {
    var inst = preferredInstance()
    return inst ? inst.panelWidgetIdAt(region, index) : ""
  }

  function cycleBackground() {
    var inst = preferredInstance()
    if (inst && inst.targetScreenName) cycleMonitorBackground(inst.targetScreenName)
  }

  function debugBarGeometry() {
    var out = []
    for (var i = 0; i < instances.length; i++) {
      if (instances[i]) out = out.concat(instances[i].debugBarGeometry())
    }
    return out
  }

  readonly property var screenBarSizes: {
    var sizes = ({})
    for (var s = 0; s < Quickshell.screens.length; s++) {
      var scr = Quickshell.screens[s]
      if (scr && scr.name) sizes[String(scr.name)] = 0
    }
    for (var i = 0; i < instances.length; i++) {
      if (instances[i]) Object.assign(sizes, instances[i].screenBarSizes)
    }
    return sizes
  }

  readonly property var screenBarRects: {
    var rects = ({})
    for (var i = 0; i < instances.length; i++) {
      var inst = instances[i]
      if (inst && inst.targetScreenName) rects[inst.targetScreenName] = inst.barRect
    }
    return rects
  }

  function barRectFor(screenName) {
    return screenBarRects[String(screenName || "")] || null
  }

  function positionFor(screenName) {
    return validPosition(monitorEntry(screenName).position || defaultPosition())
  }

  function barSizeFor(screenName) {
    if (screenName && screenBarSizes[screenName] !== undefined)
      return screenBarSizes[screenName]
    return barSize
  }

  function hideBarWidget(pluginId) {
    var hidden = false
    for (var i = 0; i < instances.length; i++) {
      if (instances[i]) hidden = instances[i].hideBarWidget(pluginId) || hidden
    }
    return hidden
  }

  function isBarWidgetOpen(pluginId) {
    for (var i = 0; i < instances.length; i++) {
      if (instances[i] && instances[i].isBarWidgetOpen(pluginId)) return true
    }
    return false
  }

  // Other plugins' cards held inside the Island: the Omarchy menu asks where
  // to draw itself (the shell's own windows can't hang from the bar), and
  // the Island grows around it. Found in-process via IpcRegistry.handlerFor.
  function islandHost(screenName, width, height) {
    for (var i = 0; i < instances.length; i++) {
      var inst = instances[i]
      if (inst && inst.targetScreenName === screenName) return inst.islandHost(width, height)
    }
    return ""
  }
  function islandUnhost(screenName) {
    for (var i = 0; i < instances.length; i++) {
      var inst = instances[i]
      if (inst && (!screenName || inst.targetScreenName === screenName)) inst.islandUnhost()
    }
  }
  Commons.ShellIpc {
    target: "omagami.island"
    function host(screen: string, width: int, height: int): string { return root.islandHost(screen, width, height) }
    function unhost(screen: string): void { root.islandUnhost(screen) }
  }

  Commons.ShellIpc {
    target: "omarchy.bar"
    function syncHidden(): void {
      root.syncHidden()
    }
  }

  readonly property var enabledScreens: {
    if (!root.hostReady) return []
    var out = []
    for (var i = 0; i < Quickshell.screens.length; i++) {
      var scr = Quickshell.screens[i]
      if (scr && root.enabledFor(scr)) out.push(scr)
    }
    return out
  }

  Variants {
    model: root.enabledScreens

    delegate: Component {
      MonitorBar {
        id: monBar
        required property var modelData
        targetScreen: modelData
        omarchyPath: root.omarchyPath
        barWidgetRegistry: root.barWidgetRegistry
        pluginRegistry: root.pluginRegistry
        omagamiWidgetComponent: root.omagamiWidgetComponent
        shell: root.shell
        manifest: root.manifest
        barConfig: root.configFor(modelData)
        previewPercent: root.previewFor(modelData.name)
        barHidden: root.barHidden
        fullscreenRefreshSerial: root.fullscreenRefreshSerial
        joinedWidgets: function(pluginId) { return root.moduleWidgets(pluginId) }
        onPopoutRequested: root.closePeerPopouts(monBar)
        onBackgroundCycleRequested: root.cycleMonitorBackground(monBar.targetScreenName)
        Component.onCompleted: root.registerInstance(monBar)
        Component.onDestruction: root.unregisterInstance(monBar)
      }
    }
  }
}
