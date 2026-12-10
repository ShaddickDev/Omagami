import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SpotlightModel.js" as Model
import "MenuModel.js" as MenuModel

// Omagami Spotlight: one field that finds apps and Omarchy menu actions, and,
// behind a prefix the user picks, files, sums and unit conversions, and emoji.
// On the Island it drops out of the island like the Omarchy menu; on any
// other bar it floats on its own and leaves the bar alone.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  readonly property var appLibrary: root.shell ? root.shell.appLibrary : null
  readonly property string home: Quickshell.env("HOME")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (root.home + "/.config")

  property bool opened: false
  property string query: ""
  property int selectedIndex: 0
  property var results: []

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- settings: ~/.config/omagami/spotlight.json { "prefixes": {...} } ----
  property var prefixes: Model.prefixesFrom({})
  FileView {
    path: root.configHome + "/omagami/spotlight.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var parsed = ({})
      try { parsed = JSON.parse(text() || "{}") } catch (e) { parsed = ({}) }
      root.prefixes = Model.prefixesFrom(parsed && parsed.prefixes)
      if (root.opened) root.rebuild()
    }
    onLoadFailed: root.prefixes = Model.prefixesFrom({})
    onFileChanged: reload()
  }

  // ---- looks: the menu's surface, so themes that style the menu style this ----
  readonly property color background: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color selectedBackground: Commons.Color.menu.selectedBackground
  readonly property color selectedText: Commons.Color.menu.selectedText
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
  readonly property string fontFamily: Style.font.menuFamily
  readonly property int contentMargin: Style.spacing.panelPadding
  readonly property int fieldHeight: Math.max(Style.space(44), Style.font.heading + Style.spacing.controlPaddingY * 2)
  readonly property int rowHeight: Math.max(Style.space(40), Style.font.body * 2 + Style.space(10))
  readonly property int maxRows: 8
  readonly property int listHeight: Math.min(root.results.length, root.maxRows) * root.rowHeight
  readonly property int ownWidth: Math.min(Style.space(640), panel.width - Style.gapsOut * 2)
  readonly property int ownHeight: root.contentMargin * 2 + root.fieldHeight
    + (root.results.length > 0 ? Style.spacing.md + root.listHeight : 0)

  // ---- open and close ----
  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    root.opened = true
    var q = typeof payload.query === "string" ? payload.query : ""
    root.fileQuery = ""
    root.setQuery(q)
    field.text = q
    if (Date.now() - root.guardsAt > 60000) root.evaluateGuards()
    Qt.callLater(function() { field.forceActiveFocus(); field.cursorPosition = field.text.length })
  }
  function close() { root.opened = false; root.islandRelease() }
  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omagami.spotlight")
  }
  function toggle() { if (root.opened) root.dismiss(); else root.open("{}") }

  // ---- the Omarchy menu, read the way the menu reads it ----
  readonly property string languagePath: Quickshell.env("OMARCHY_LANGUAGE_FILE") || (root.configHome + "/omarchy/language")
  property string language: "en"
  property var menuCatalog: ({})
  property var defaultMenuItems: []
  property var userMenuItems: []
  property var items: ({})
  property var itemOrder: []
  property var whenResults: ({})
  property var checkedResults: ({})
  property var disabledResults: ({})
  property real guardsAt: 0

  function rebuildMenu() {
    var translated = MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)
    var rootCatalog = root.menuCatalog.root
    var merged = MenuModel.mergeMenuSources(translated, root.userMenuItems, rootCatalog && rootCatalog.label)
    root.items = merged.items
    root.itemOrder = merged.itemOrder
    if (root.opened) root.rebuild()
  }
  FileView {
    path: root.omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: { root.defaultMenuItems = MenuModel.keepMenuRows(root.defaultMenuItems, text(), true); root.rebuildMenu(); root.evaluateGuards() }
    onFileChanged: reload()
  }
  FileView {
    path: root.configHome + "/omarchy/extensions/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: { root.userMenuItems = MenuModel.keepMenuRows(root.userMenuItems, text(), false); root.rebuildMenu(); root.evaluateGuards() }
    onLoadFailed: { root.userMenuItems = []; root.rebuildMenu() }
    onFileChanged: reload()
  }
  FileView {
    path: root.languagePath
    watchChanges: true
    printErrors: false
    onLoaded: {
      var code = String(text() || "").trim()
      root.language = /^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code) ? code : "en"
    }
    onLoadFailed: root.language = "en"
    onFileChanged: reload()
  }
  FileView {
    path: root.omarchyPath + "/default/i18n/" + root.language + "/menu.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      try { root.menuCatalog = JSON.parse(text() || "{}") || ({}) } catch (e) { root.menuCatalog = ({}) }
      root.rebuildMenu()
    }
    onLoadFailed: { root.menuCatalog = ({}); root.rebuildMenu() }
    onFileChanged: reload()
  }

  // `when:`, `checked:` and `disabled:` guards, in one bash run, like the menu.
  function evaluateGuards() {
    if (guardProc.running) return
    var script = MenuModel.guardScript(root.items)
    if (!script) return
    guardProc.collected = ""
    guardProc.command = ["bash", "-lc", script]
    guardProc.running = true
  }
  Process {
    id: guardProc
    property string collected: ""
    stdout: SplitParser { onRead: function(data) { guardProc.collected += data + "\n" } }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0) return
      var w = ({}), c = ({}), d = ({})
      var lines = guardProc.collected.split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        var colon = line.lastIndexOf(":")
        if (colon < 0) continue
        var value = line.substring(colon + 1) === "1"
        var rest = line.substring(0, colon)
        var tagAt = rest.lastIndexOf(":")
        if (tagAt < 0) continue
        var id = rest.substring(0, tagAt), tag = rest.substring(tagAt + 1)
        if (tag === "w") w[id] = value
        else if (tag === "c") c[id] = value
        else if (tag === "d") d[id] = value
      }
      root.whenResults = w
      root.checkedResults = c
      root.disabledResults = d
      root.guardsAt = Date.now()
      if (root.opened) root.rebuild()
    }
  }

  // ---- emoji ----
  property var emojis: []
  FileView {
    path: root.omarchyPath + "/shell/plugins/emojis/emojis.json"
    printErrors: false
    onLoaded: {
      try { var data = JSON.parse(text() || "[]"); root.emojis = Array.isArray(data) ? data : [] } catch (e) { root.emojis = [] }
    }
  }

  // ---- files: fd over the home folder, after a short pause in typing ----
  property var fileRows: []
  property string fileQuery: ""
  property bool filesSearching: false
  Timer {
    id: fileDelay
    interval: 140
    onTriggered: root.startFileSearch()
  }
  function startFileSearch() {
    var q = root.fileQuery
    if (!q) { root.fileRows = []; root.filesSearching = false; root.rebuild(); return }
    if (fileProc.running) { fileProc.running = false; fileDelay.restart(); return }
    fileProc.collected = []
    fileProc.searched = q
    fileProc.command = ["fd", "--ignore-case", "--fixed-strings", "--absolute-path",
      "--max-results", "300", "--exclude", ".git", "--exclude", "node_modules", "--", q, root.home]
    root.filesSearching = true
    fileProc.running = true
  }
  Process {
    id: fileProc
    property var collected: []
    property string searched: ""
    stdout: SplitParser {
      onRead: function(data) { if (fileProc.collected.length < 300) fileProc.collected.push(data) }
    }
    onExited: {
      if (fileProc.searched !== root.fileQuery) return
      root.fileRows = Model.rankFiles(fileProc.collected, fileProc.searched, root.home, 40)
      root.filesSearching = false
      root.rebuild()
    }
  }

  // ---- results ----
  function setQuery(text) {
    root.query = text
    root.selectedIndex = 0
    var parsed = Model.parseQuery(text, root.prefixes)
    if (parsed.source === "files" && parsed.text !== root.fileQuery) {
      root.fileQuery = parsed.text
      root.fileRows = []
      root.filesSearching = !!parsed.text
      fileDelay.restart()
    }
    root.rebuild()
  }

  function menuRows(needle, limit) {
    var out = []
    if (!needle) return out
    for (var i = 0; i < root.itemOrder.length; i++) {
      var entry = root.items[root.itemOrder[i]]
      if (!entry || entry.id === "root" || entry.id === "apps" || String(entry.parent || "").indexOf("apps") === 0) continue
      var visible = MenuModel.isVisible(root.items, root.itemOrder, root.whenResults, entry, 0)
      if (!MenuModel.matchesQuery(entry, needle, visible)) continue
      if (MenuModel.isDisabled(root.disabledResults, entry)) continue
      out.push({
        kind: entry.kind === "action" ? "command" : "menu",
        score: MenuModel.searchScore(root.items, entry, needle),
        glyph: entry.icon || "\u{F0349}",
        label: MenuModel.labelFor(entry, root.checkedResults, root.disabledResults),
        detail: MenuModel.parentPathFor(root.items, entry.id) || strings.t("detail.omarchy"),
        itemId: entry.kind === "link" ? entry.target : entry.id,
        action: entry.action || ""
      })
    }
    return out
  }

  function appRows(needle) {
    var out = []
    if (!needle || !root.appLibrary) return out
    var rows = root.appLibrary.sortedEntries("")
    for (var i = 0; i < rows.length; i++) {
      var e = rows[i].entry
      var appId = String(e.id || "")
      if (!appId) continue
      var subtext = root.appLibrary.entrySubtext(e)
      var aliases = subtext ? [subtext] : []
      try { if (e.keywords && typeof e.keywords.join === "function") aliases = aliases.concat(e.keywords) } catch (x) {}
      var entry = { id: "apps." + appId, parent: "apps", kind: "app", label: root.appLibrary.entryName(e),
        description: subtext, aliases: aliases, searchTerms: [], important: false, order: i }
      if (!MenuModel.matchesQuery(entry, needle, true)) continue
      out.push({
        kind: "app",
        score: MenuModel.searchScore(root.items, entry, needle),
        appIcon: String(e.icon || ""),
        glyph: "\u{F003B}",
        label: entry.label,
        detail: subtext || strings.t("detail.app"),
        appId: appId
      })
    }
    return out
  }

  function hintRows() {
    var out = []
    var sources = ["commands", "files", "calc", "emoji"]
    var glyphs = { commands: "\u{F018D}", files: "\u{F0214}", calc: "\u{F00EC}", emoji: "\u{F0785}" }
    for (var i = 0; i < sources.length; i++) {
      var p = root.prefixes[sources[i]]
      if (!p) continue
      out.push({ kind: "hint", glyph: glyphs[sources[i]], badge: p,
        label: strings.t("hint." + sources[i] + ".title"), detail: strings.t("hint." + sources[i] + ".detail"), prefix: p })
    }
    return out
  }

  function rebuild() {
    var parsed = Model.parseQuery(root.query, root.prefixes)
    var text = parsed.text
    var out = []
    if (parsed.source === "") {
      if (!text) out = root.hintRows()
      else {
        var answer = Model.inlineAnswer(text)
        if (answer) out.push({ kind: "calc", glyph: "\u{F00EC}", label: answer.result, detail: strings.t("detail.copy"), value: answer.value })
        var found = root.appRows(text).concat(root.menuRows(text))
        found.sort(function(a, b) { return a.score - b.score })
        out = out.concat(found.slice(0, 30))
      }
    } else if (parsed.source === "apps") {
      out = root.appRows(text).sort(function(a, b) { return a.score - b.score }).slice(0, 30)
    } else if (parsed.source === "commands") {
      out = root.menuRows(text).sort(function(a, b) { return a.score - b.score }).slice(0, 30)
    } else if (parsed.source === "calc") {
      var result = text ? Model.calculate(text) : null
      if (result) out.push({ kind: "calc", glyph: "\u{F00EC}", label: result.result, detail: strings.t("detail.copy"), value: result.value })
      else out.push({ kind: "info", glyph: "\u{F00EC}", label: text ? strings.t("calc.unknown") : strings.t("calc.empty"), detail: strings.t("calc.examples") })
    } else if (parsed.source === "files") {
      for (var i = 0; i < root.fileRows.length; i++) {
        var f = root.fileRows[i]
        out.push({ kind: "file", glyph: f.dir ? "\u{F024B}" : "\u{F0214}", label: f.name, detail: f.parent, path: f.path, dir: f.dir })
      }
      if (out.length === 0)
        out.push({ kind: "info", glyph: "\u{F0214}", label: !text ? strings.t("files.empty") : root.filesSearching ? strings.t("files.searching") : strings.t("files.none").arg(text), detail: "" })
    } else if (parsed.source === "emoji") {
      var picked = Model.filterEmojis(root.emojis, text, 40)
      for (var j = 0; j < picked.length; j++)
        out.push({ kind: "emoji", emoji: picked[j].e, label: Model.emojiName(picked[j]), detail: strings.t("detail.emoji"), glyph: "" })
      if (out.length === 0) out.push({ kind: "info", glyph: "\u{F0785}", label: strings.t("emoji.none"), detail: "" })
    }
    if (parsed.source === "" && text && out.length === 0)
      out.push({ kind: "info", glyph: "\u{F0349}", label: strings.t("search.none").arg(text), detail: root.prefixes.files ? strings.t("search.tryFiles").arg(root.prefixes.files) : "" })
    root.results = out
    if (root.selectedIndex >= out.length) root.selectedIndex = Math.max(0, out.length - 1)
    if (!root.selectable(root.selectedIndex)) root.selectedIndex = root.nextSelectable(-1, 1)
    if (list.count > 0) list.positionViewAtIndex(Math.max(0, root.selectedIndex), ListView.Contain)
  }

  function selectable(index) {
    var row = root.results[index]
    return !!row && row.kind !== "info"
  }
  function nextSelectable(from, step) {
    var n = root.results.length
    for (var k = 1; k <= n; k++) {
      var i = ((from + step * k) % n + n) % n
      if (root.selectable(i)) return i
    }
    return -1
  }
  function move(step) {
    var next = root.nextSelectable(root.selectedIndex, step)
    if (next < 0) return
    root.selectedIndex = next
    list.positionViewAtIndex(next, ListView.Contain)
  }

  // ---- doing it ----
  function activate(index, alternate) {
    var row = root.results[index]
    // Enter always finishes: nothing to run just closes, unless files are still coming.
    if (!row || row.kind === "info") { if (!root.filesSearching) root.dismiss(); return }
    if (row.kind === "hint") {
      field.text = row.prefix
      field.cursorPosition = field.text.length
      return
    }
    root.dismiss()
    if (row.kind === "app") {
      if (root.appLibrary) root.appLibrary.launch(row.appId, row.label)
    } else if (row.kind === "menu") {
      // A plugin may only summon itself, so the Omarchy menu is asked over IPC.
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.menu", JSON.stringify({ menu: row.itemId })])
    } else if (row.kind === "command") {
      Util.execDetached(row.action)
    } else if (row.kind === "file") {
      var target = alternate && !row.dir ? row.path.substring(0, row.path.lastIndexOf("/")) || "/" : row.path
      Util.execArgv(["xdg-open", target])
    } else if (row.kind === "calc") {
      Util.execArgv(["wl-copy", "--", String(row.value)])
    } else if (row.kind === "emoji") {
      Util.execArgv([root.omarchyPath + "/bin/omarchy-menu-emoji-insert", row.emoji])
    }
  }

  // ---- on the Island: held by it, at its width ----
  readonly property var islandHandler: {
    var rev = Commons.IpcRegistry.revision
    return Commons.IpcRegistry.handlerFor("omagami.island")
  }
  readonly property string islandScreen: panel.targetScreen ? String(panel.targetScreen.name || "") : ""
  property var islandSlot: null
  property string islandHeldOn: ""
  property string islandAnswer: ""
  function islandSync() {
    var h = root.islandHandler
    if (!panel.shown || !h || !root.islandScreen) { root.islandRelease(); return }
    if (root.islandHeldOn && root.islandHeldOn !== root.islandScreen) root.islandRelease()
    var answer = ""
    try { answer = h.host(root.islandScreen, root.ownWidth, root.ownHeight) } catch (e) {}
    if (answer && answer === root.islandAnswer && root.islandSlot) return
    var slot = null
    try { slot = answer ? JSON.parse(answer) : null } catch (e) {}
    root.islandAnswer = slot ? answer : ""
    root.islandHeldOn = slot ? root.islandScreen : ""
    root.islandSlot = slot
  }
  function islandRelease() {
    var on = root.islandHeldOn
    root.islandSlot = null
    root.islandAnswer = ""
    root.islandHeldOn = ""
    if (!on) return
    try { if (root.islandHandler) root.islandHandler.unhost(on) } catch (e) {}
  }
  // Deferred by a Timer rather than Qt.callLater, so nothing runs after the
  // overlay is unloaded.
  Timer { id: islandSyncLater; interval: 0; onTriggered: root.islandSync() }
  onOwnHeightChanged: islandSyncLater.restart()
  onIslandScreenChanged: islandSyncLater.restart()
  onIslandHandlerChanged: islandSyncLater.restart()
  // The island may change length while it holds the card: follow it.
  Timer {
    interval: 400
    repeat: true
    running: !!root.islandSlot && panel.shown
    onTriggered: root.islandSync()
  }
  Component.onDestruction: root.islandRelease()

  readonly property bool onIsland: !!root.islandSlot
  readonly property bool sideways: root.onIsland && (root.islandSlot.edge === "left" || root.islandSlot.edge === "right")

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omagami-spotlight"
    onShownChanged: root.islandSync()

    // No dimming: Spotlight floats over what you were doing (and the
    // glass layer rule blurs only the card).
    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    PointerMoveGate { id: pointerGate; referenceItem: card }

    BorderSurface {
      id: card
      width: root.onIsland ? root.islandSlot.w : root.ownWidth
      height: root.onIsland ? root.islandSlot.h : root.ownHeight
      x: root.onIsland ? root.islandSlot.x : Math.round((parent.width - width) / 2)
      y: root.onIsland ? root.islandSlot.y : Math.round(parent.height * 0.22)
      radius: root.onIsland ? root.islandSlot.radius : Style.cornerRadius
      color: root.onIsland ? "transparent" : root.background
      borderSpec: root.onIsland ? Border.none() : root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: field.forceActiveFocus() }

      Column {
        id: body
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: Style.spacing.md

        // The field: a magnifier, what was typed, and the source a prefix picked.
        Item {
          width: parent.width
          height: root.fieldHeight

          Text {
            id: lens
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0349}"
            color: root.foreground
            opacity: 0.7
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
          }

          TextInput {
            id: field
            anchors.left: lens.right
            anchors.leftMargin: Style.space(12)
            anchors.right: sourceTag.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            color: root.foreground
            selectionColor: root.selectedBackground
            selectedTextColor: root.selectedText
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            clip: true
            focus: true
            onTextChanged: if (text !== root.query) root.setQuery(text)

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText
              visible: !field.text
              text: strings.t("placeholder")
              color: root.foreground
              opacity: 0.45
              font: field.font
              elide: Text.ElideRight
            }

            Keys.priority: Keys.BeforeItem
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                if (field.text) field.text = ""
                else root.dismiss()
                event.accepted = true
              } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))
                  || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                root.move(1); event.accepted = true
              } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab
                  || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                root.move(-1); event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activate(root.selectedIndex, !!(event.modifiers & Qt.ShiftModifier)); event.accepted = true
              }
            }
          }

          // Which source the prefix chose.
          Rectangle {
            id: sourceTag
            readonly property string source: Model.parseQuery(root.query, root.prefixes).source
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: source !== ""
            width: visible ? tagText.implicitWidth + Style.space(16) : 0
            height: tagText.implicitHeight + Style.space(6)
            radius: height / 2
            color: Util.alpha(root.foreground, 0.1)
            Text {
              id: tagText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: sourceTag.source ? strings.t("source." + sourceTag.source) : ""
              color: root.foreground
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        ListView {
          id: list
          width: parent.width
          height: root.listHeight
          visible: root.results.length > 0
          model: root.results
          clip: true
          interactive: root.results.length > root.maxRows
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property int index
            required property var modelData
            readonly property bool current: index === root.selectedIndex && modelData.kind !== "info"
            width: ListView.view.width
            height: root.rowHeight
            radius: Style.cornerRadius
            color: current ? root.selectedBackground : "transparent"
            readonly property color ink: current ? root.selectedText : root.foreground

            Item {
              id: iconBox
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.font.iconLarge || Style.space(24)
              height: width

              Image {
                id: appImage
                anchors.fill: parent
                visible: row.modelData.kind === "app" && status === Image.Ready
                source: row.modelData.kind === "app" && root.appLibrary ? root.appLibrary.iconSource(row.modelData.appIcon) : ""
                sourceSize.width: width * 2
                sourceSize.height: height * 2
                asynchronous: true
                fillMode: Image.PreserveAspectFit
              }
              Text {
                anchors.centerIn: parent
                visible: !appImage.visible && !row.modelData.badge
                textFormat: Text.PlainText
                text: row.modelData.kind === "emoji" ? row.modelData.emoji : (row.modelData.glyph || "")
                color: row.ink
                opacity: row.modelData.kind === "emoji" ? 1 : 0.85
                font.family: root.fontFamily
                font.pixelSize: row.modelData.kind === "emoji" ? Style.font.title : Style.font.body + 2
              }
              // A hint row shows the prefix that picks its source.
              Rectangle {
                anchors.centerIn: parent
                visible: !!row.modelData.badge
                width: Math.max(parent.width, badgeText.implicitWidth + Style.space(8))
                height: parent.height
                radius: Style.cornerRadius
                color: Util.alpha(row.ink, 0.12)
                Text {
                  id: badgeText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: row.modelData.badge || ""
                  color: row.ink
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.weight: Font.DemiBold
                }
              }
            }

            Column {
              anchors.left: iconBox.right
              anchors.leftMargin: Style.space(12)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: 0
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: row.modelData.label || ""
                color: row.ink
                opacity: row.modelData.kind === "info" ? 0.7 : 1
                font.family: root.fontFamily
                font.pixelSize: row.modelData.kind === "calc" ? Style.font.title : Style.font.body
                font.weight: row.modelData.kind === "calc" ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
              }
              Text {
                width: parent.width
                visible: !!row.modelData.detail
                textFormat: Text.PlainText
                text: row.modelData.detail || ""
                color: row.ink
                opacity: 0.6
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideMiddle
              }
            }

            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: row.modelData.kind === "info" ? Qt.ArrowCursor : Qt.PointingHandCursor
              onPositionChanged: function(mouse) {
                if (!pointerGate.moved(rowMouse, mouse) || !root.selectable(row.index)) return
                root.selectedIndex = row.index
              }
              onClicked: function(mouse) {
                if (!root.selectable(row.index)) return
                root.selectedIndex = row.index
                root.activate(row.index, !!(mouse.modifiers & Qt.ShiftModifier))
                field.forceActiveFocus()
              }
            }
          }
        }
      }
    }
  }
}
