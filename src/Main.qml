import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "Interaction.js" as Ix

ApplicationWindow {
    id: window
    property bool titlebarPopup: false
    property bool initialCycling: false
    property bool appIconsEnabled: false
    property bool motionEnabled: true
    function motion(ms) { return motionEnabled && backend.animations ? ms : 0 }

    readonly property bool isCompact: backend.windowSize === "compact"
    readonly property bool isSpacious: backend.windowSize === "spacious"
    readonly property int outerMargin: isCompact ? 12 : isSpacious ? 24 : 18
    readonly property int sectionSpacing: isCompact ? 8 : isSpacious ? 16 : 12
    readonly property int cardPadding: isCompact ? 8 : isSpacious ? 16 : 12
    readonly property int cardSpacing: isCompact ? 6 : isSpacious ? 13 : 9
    readonly property int listSpacing: isCompact ? 3 : isSpacious ? 8 : 5
    readonly property int searchHeight: isCompact ? 36 : isSpacious ? 48 : 42
    readonly property int resultRowHeight: backend.showAppSubtitle
        ? (isCompact ? 44 : isSpacious ? 62 : 54)
        : (isCompact ? 36 : isSpacious ? 48 : 42)

    readonly property int preferredWidth: isCompact ? 700 : isSpacious ? 840 : 760
    readonly property int preferredHeight: isCompact ? 620 : isSpacious ? 740 : 680
    readonly property bool hudMode: !titlebarPopup && cycling && pages.currentIndex === 0
    readonly property int screenW: Screen.width > 0 ? Screen.width : 1920
    readonly property int screenH: Screen.height > 0 ? Screen.height : 1080
    readonly property int hudWidth: Math.min(Math.max(460, Math.min(6, Math.max(3, visibleResults.length)) * 144 + 44), screenW * 0.80)
    readonly property int hudHeight: 214

    width: titlebarPopup ? 386 : hudMode ? hudWidth : Math.min(preferredWidth, screenW * 0.90)
    height: titlebarPopup ? 224 : hudMode ? hudHeight : Math.min(preferredHeight, screenH * 0.88)
    // Set by `omagami --background`: loaded and ready, but not shown yet.
    property bool startHidden: false
    visible: !titlebarPopup && !startHidden
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: "Omagami"
    color: "transparent"

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property int controlRadius: Math.min(8, theme.radius)
    readonly property int uiRadius: Math.max(7, Math.min(10, theme.radius))
    readonly property int cardRadius: Math.min(12, theme.radius)
    readonly property int chipRadius: Math.min(6, theme.radius)
    readonly property color cardFill: Qt.alpha(theme.foreground, theme.light ? 0.045 : 0.055)
    readonly property color cardHoverFill: Qt.alpha(theme.foreground, theme.light ? 0.08 : 0.09)
    readonly property color cardBorder: Qt.alpha(theme.foreground, theme.light ? 0.14 : 0.13)
    readonly property color hairline: Qt.alpha(theme.foreground, theme.light ? 0.12 : 0.11)
    readonly property color subtleForeground: Qt.alpha(theme.foreground, 0.74)
    readonly property color dangerColor: theme.colors.red || "#f7768e"
    readonly property color successColor: theme.colors.green || "#9ece6a"

    property int selectedWorkspaceId: 0
    property int selectedSpaceFilter: 0
    property string selectedMonitorName: ""
    property var draftMonitors: []
    property bool draftDirty: false
    property string draftDisplayMode: "extend"
    property bool applyBarToAll: true
    property int settingsTab: 0
    property int themesTab: 0
    property string themeFilter: "all"
    property string themeQuery: ""
    property string discoverQuery: ""
    property string discoverTone: "all"
    property string discoverSort: "stars"
    // Wallpapers · wallhaven.cc: what the search asks for, and how downloads sort
    property string wallhavenView: "browse"
    property string wallhavenQuery: ""
    property string wallhavenSorting: "toplist"
    property string wallhavenOrder: "desc"
    property string wallhavenRange: "1M"
    property string wallhavenCategories: "111"
    property string wallhavenAtleast: ""
    property string wallhavenRatio: ""
    property string wallhavenColor: ""
    property string wallhavenLibrarySort: "newest"
    property bool wallhavenSearched: false
    property string pendingDeletePath: ""
    // One undo offer at a time: the toast shows undoText, Undo runs undoRevert,
    // and the timeout (or the next offer, or closing) runs undoCommit.
    property string undoText: ""
    property var undoCommit: null
    property var undoRevert: null
    readonly property color focusRingColor: Ix.ringColor(theme.accentText, theme.foreground, theme.background)

    function offerUndo(text, commit, revert) {
        finishUndo(true)
        undoCommit = commit
        undoRevert = revert
        undoText = text
        undoTimer.restart()
    }
    function finishUndo(commit) {
        undoTimer.stop()
        const done = commit ? undoCommit : undoRevert
        undoText = ""
        undoCommit = null
        undoRevert = null
        if (done)
            done()
    }
    function deleteWallpaperWithUndo(path) {
        finishUndo(true)
        pendingDeletePath = path
        offerUndo(qsTr("Wallpaper deleted"),
                  () => { backend.deleteWallhaven(path); if (pendingDeletePath === path) pendingDeletePath = "" },
                  () => { if (pendingDeletePath === path) pendingDeletePath = "" })
    }
    property bool showInstallThemeRow: false
    property string confirmRemoveThemeSlug: ""
    property bool confirmResetSettings: false
    property bool confirmRemoveOmagami: false
    property string activeRecorder: ""
    readonly property bool recordingShortcut: activeRecorder.length > 0
    property string snapAddress: ""
    readonly property var snapTarget: backend.results.find(entry => entry.address === snapAddress)
    readonly property int snapCompanionCount: snapTarget && backend.autoArrangeCompanions
        ? backend.results.filter(entry => entry.address.length > 0
                                 && entry.address !== snapAddress
                                 && entry.workspace === snapTarget.workspace
                                 && entry.floating
                                 && !entry.hidden
                                 && !entry.pinned
                                 && (entry.fullscreen ?? 0) <= 1).length
        : 0
    property bool popupTargetSeen: false
    onSnapTargetChanged: {
        if (titlebarPopup && snapTarget)
            popupTargetSeen = true
        else if (titlebarPopup && popupTargetSeen)
            close()
    }
    readonly property var workspaceSettings: backend.workspaces.find(ws => ws.id === selectedWorkspaceId)
        || backend.workspaces.find(ws => ws.id === backend.activeWorkspace)
        || (backend.workspaces.length ? backend.workspaces[0] : null)
    readonly property var organizedWorkspaces: {
        const list = backend.workspaces.map(ws => {
            const byStation = backend.stationActive && backend.stationMode === "station" && (ws.station ?? 0) > 0
            const group = byStation
                ? qsTr("Station %1").arg(ws.station)
                : (ws.monitor && ws.monitor.length > 0 ? ws.monitor : qsTr("Spaces"))
            return Object.assign({}, ws, {
                groupLabel: group,
                groupOrder: byStation ? ws.station : 0,
                groupedByStation: byStation
            })
        })
        list.sort((a, b) => {
            if (a.groupOrder !== b.groupOrder)
                return a.groupOrder - b.groupOrder
            if (a.groupLabel !== b.groupLabel)
                return a.groupLabel.localeCompare(b.groupLabel)
            return a.id - b.id
        })
        return list
    }
    property bool cycling: initialCycling
    property int cycleWorkspace: 0
    property int cycleOrigin: 0
    property string cycleFrom: ""
    property int pendingCycleSteps: 0
    readonly property var cycleWorkspaceDetails: backend.workspaces.find(ws => ws.id === cycleWorkspace)
    readonly property var visibleResults: cycling
        ? backend.results.filter(entry => entry.address.length > 0 && entry.workspace === cycleWorkspace)
        : searchField.text.trim().length > 0
            ? backend.results
            : selectedSpaceFilter > 0
                ? backend.results.filter(entry => entry.address.length > 0 && entry.workspace === selectedSpaceFilter)
                : backend.results.filter(entry => entry.address.length > 0)
    property int iconRevision: 0
    Connections {
        target: theme
        function onPaletteChanged() { window.iconRevision++ }
    }
    readonly property int totalOpenFrames: backend.totalFrameCount
    function isScratchTerminal(entry) {
        if (!entry)
            return false
        const ws = String(entry.workspaceName || "")
        if (ws === "special:qconsole")
            return true
        if (ws === "special:scratchpad") {
            const app = String(entry.app || "").toLowerCase()
            return app.indexOf("org.omarchy.agent") === 0
                || app.indexOf("terminal") !== -1
                || app === "foot" || app === "alacritty" || app === "kitty"
                || app === "com.mitchellh.ghostty" || app === "ghostty" || app === "wezterm"
        }
        return false
    }

    function appIconUrl(appClass, title) {
        if (!appIconsEnabled)
            return ""
        const app = String(appClass || "")
        const lower = app.toLowerCase()
        let key = app
        if (!app || lower.indexOf("org.omarchy.") === 0) {
            const match = /[A-Za-z][A-Za-z0-9_-]{2,}/.exec(String(title || ""))
            if (match)
                key = app + "|" + match[0].toLowerCase()
        }
        if (!key)
            return ""
        return "image://appicon/" + encodeURIComponent(key) + "?r=" + iconRevision
    }
    readonly property int visibleFrameCount: {
        let count = 0
        for (let i = 0; i < visibleResults.length; ++i)
            if (visibleResults[i].address.length > 0) ++count
        return count
    }
    readonly property int visibleWorkspaceCount: visibleResults.length - visibleFrameCount
    readonly property var floatingWorkspaceIds: {
        const map = ({})
        for (let i = 0; i < backend.workspaces.length; ++i) {
            const ws = backend.workspaces[i]
            if (ws && ws.mode === "floating") map[ws.id] = true
        }
        return map
    }
    readonly property var selectedWindow: visibleResults[results.currentIndex]
    readonly property bool selectedIsSpecial: !!selectedWindow
        && ((selectedWindow.workspace ?? 0) <= 0 || String(selectedWindow.workspaceName || "").indexOf("special:") === 0)
    readonly property bool canSnap: !!selectedWindow
        && selectedWindow.address.length > 0
        && !selectedIsSpecial
        && (selectedWindow.floating || !!floatingWorkspaceIds[selectedWindow.workspace])
    readonly property var layouts: [
        { name: qsTr("Halves"), columns: 2, rows: 1, slots: [[0, 0, 1], [1, 0, 1]] },
        { name: qsTr("Wide left"), columns: 3, rows: 1, slots: [[0, 0, 2], [2, 0, 1]] },
        { name: qsTr("Wide right"), columns: 3, rows: 1, slots: [[0, 0, 1], [1, 0, 2]] },
        { name: qsTr("Thirds"), columns: 3, rows: 1, slots: [[0, 0, 1], [1, 0, 1], [2, 0, 1]] },
        { name: qsTr("Quarters"), columns: 2, rows: 2, slots: [[0, 0, 1], [1, 0, 1], [0, 1, 1], [1, 1, 1]] },
        { name: qsTr("Tile frame"), tile: true, columns: 1, rows: 1, slots: [[0, 0, 1]] }
    ]

    onClosing: function(event) {
        event.accepted = !backend.busy
        if (event.accepted)
            finishUndo(true)
    }
    Timer { id: undoTimer; interval: Ix.undoMs; onTriggered: window.finishUndo(true) }
    Shortcut { sequences: [StandardKey.Undo]; enabled: window.undoText.length > 0 && !window.recordingShortcut; onActivated: window.finishUndo(false) }

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    function stopRecording() {
        activeRecorder = ""
    }

    function showSettings() {
        showSettingsTab(0)
    }

    function showSettingsTab(tabIndex) {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        settingsTab = (tabIndex >= 0 && tabIndex <= 3) ? tabIndex : 0
        mainShortcutEditor.syncFromBackend()
        searchShortcutEditor.syncFromBackend()
        pages.currentIndex = 1
        if (settingsTab === 0)
            mainShortcutEditor.focusInput()
    }

    function workspaceLabel(workspace) {
        if (workspace.station > 0)
            return qsTr("Station %1 · %2 (#%3)").arg(workspace.station).arg(workspace.monitor).arg(workspace.id)
        if ((workspace.displayNumber ?? 0) > 0 && workspace.displayNumber !== workspace.id)
            return qsTr("Space %1 · %2 (#%3)").arg(workspace.displayNumber).arg(workspace.monitor).arg(workspace.id)
        return qsTr("Space %1 · %2").arg(workspace.name).arg(workspace.monitor)
    }

    function workspaceShortBadge(workspace) {
        if (workspace.station > 0)
            return "S" + workspace.station
        return "#" + ((workspace.displayNumber ?? 0) > 0 ? workspace.displayNumber : workspace.id)
    }

    function modeLabel(mode) {
        if (mode === "floating")
            return qsTr("Floating")
        if (mode === "scrolling")
            return qsTr("Scrolling")
        return qsTr("Tiling")
    }

    function windowCountLabel(count) {
        if (count <= 0)
            return qsTr("Empty")
        if (count === 1)
            return qsTr("1 frame")
        return qsTr("%1 frames").arg(count)
    }

    function showWorkspaces() {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        if (selectedWorkspaceId <= 0 || !backend.workspaces.some(ws => ws.id === selectedWorkspaceId))
            selectedWorkspaceId = backend.activeWorkspace || (organizedWorkspaces[0]?.id ?? 0)
        selectedSpaceFilter = selectedWorkspaceId
        pages.currentIndex = 0
        workspacePicker.forceActiveFocus()
    }

    function syncDraftMonitors(force) {
        if (!force && (draftDirty || arrangementCanvas.dragActive))
            return
        const list = backend.monitors.map(m => Object.assign({}, m))
        draftMonitors = list
        draftDisplayMode = backend.displayMode || "extend"
        draftDirty = false
        if (force)
            applyBarToAll = backend.barsSynced
        if (list.length > 0) {
            const exists = list.some(m => m.name === selectedMonitorName)
            if (!exists) {
                const focused = list.find(m => m.focused)
                selectedMonitorName = focused ? focused.name : list[0].name
            }
        } else {
            selectedMonitorName = ""
        }
    }

    function selectedDraftMonitor() {
        return draftMonitors.find(m => m.name === selectedMonitorName) || (draftMonitors.length ? draftMonitors[0] : null)
    }

    function selectedLiveMonitor() {
        return backend.monitors.find(m => m.name === selectedMonitorName) || (backend.monitors.length ? backend.monitors[0] : null)
    }

    function updateDraftMonitor(name, patch) {
        const next = draftMonitors.map(m => {
            if (m.name !== name)
                return m
            const updated = Object.assign({}, m, patch)
            const modeMatch = /^(\d+)x(\d+)/.exec(updated.currentMode || "")
            const w = modeMatch ? parseInt(modeMatch[1], 10) : (updated.width || 1920)
            const h = modeMatch ? parseInt(modeMatch[2], 10) : (updated.height || 1080)
            const sc = updated.scale || 1.0
            let lw = Math.max(1, Math.round(w / sc))
            let lh = Math.max(1, Math.round(h / sc))
            if ((updated.transform || 0) % 2 === 1) {
                const tmp = lw
                lw = lh
                lh = tmp
            }
            updated.width = w
            updated.height = h
            updated.logicalWidth = lw
            updated.logicalHeight = lh
            return updated
        })
        draftMonitors = backend.normalizeMonitorLayout(next, name)
        draftDirty = true
    }

    function setDraftDisplayMode(mode) {
        if (draftMonitors.length === 0)
            return
        const target = selectedMonitorName || draftMonitors[0].name
        const next = draftMonitors.map(m => {
            const copy = Object.assign({}, m)
            if (mode === "extend") {
                copy.disabled = false
                copy.mirrorOf = ""
            } else if (mode === "mirror") {
                copy.disabled = false
                copy.mirrorOf = (copy.name === target) ? "" : target
            } else if (mode === "single") {
                copy.disabled = (copy.name !== target)
                copy.mirrorOf = ""
            }
            return copy
        })
        draftDisplayMode = mode
        draftMonitors = backend.normalizeMonitorLayout(next, target)
        draftDirty = true
    }

    function showDisplays() {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        syncDraftMonitors(false)
        pages.currentIndex = 3
        displaysPage.forceActiveFocus()
    }

    function showThemes() {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        confirmRemoveThemeSlug = ""
        syncDraftMonitors(false)
        backend.refreshThemes()
        if (themesTab === 2)
            backend.fetchThemeCatalog(false)
        pages.currentIndex = 4
        if (themesTab === 0)
            themesPage.forceActiveFocus()
        else if (themesTab === 1)
            themeSearchField.forceActiveFocus()
        else if (themesTab === 2)
            discoverSearchField.forceActiveFocus()
        else
            openWallhaven()
    }

    function openThemeBar() {
        themesTab = 0
        backend.clearError()
        syncDraftMonitors(false)
        themesPage.forceActiveFocus()
    }

    function openInstalledThemes() {
        themesTab = 1
        backend.clearError()
        themeSearchField.forceActiveFocus()
    }

    function openDiscoverThemes() {
        themesTab = 2
        backend.clearError()
        backend.fetchThemeCatalog(false)
        discoverSearchField.forceActiveFocus()
    }

    function openWallhaven() {
        themesTab = 3
        backend.clearError()
        backend.refreshWallhavenLibrary()
        if (!wallhavenSearched)
            searchWallhaven(1)
        wallhavenSearchField.forceActiveFocus()
    }

    function wallhavenFilters() {
        return {
            query: wallhavenQuery,
            sorting: wallhavenSorting,
            order: wallhavenOrder,
            topRange: wallhavenRange,
            categories: wallhavenCategories,
            atleast: wallhavenAtleast,
            ratios: wallhavenRatio,
            color: wallhavenColor
        }
    }

    function searchWallhaven(page) {
        wallhavenDebounce.stop()
        wallhavenSearched = true
        backend.searchWallhaven(wallhavenFilters(), page)
    }

    // Each filter change searches again, once the user stops changing them:
    // Wallhaven allows about 45 searches a minute.
    function queueWallhavenSearch() {
        if (themesTab === 3)
            wallhavenDebounce.restart()
    }

    function toggleWallhavenCategory(index) {
        const flags = wallhavenCategories.split("")
        flags[index] = flags[index] === "1" ? "0" : "1"
        const next = flags.join("")
        if (next === "000")
            return
        wallhavenCategories = next
        queueWallhavenSearch()
    }

    function wallhavenCount(n) {
        if (n >= 1000000)
            return qsTr("%1M").arg(Number(n / 1000000).toLocaleString(Qt.locale(), "f", 1))
        if (n >= 1000)
            return qsTr("%1k").arg(Number(n / 1000).toLocaleString(Qt.locale(), "f", 1))
        return Number(n).toLocaleString(Qt.locale(), "f", 0)
    }

    function wallhavenBytes(n) {
        if (n >= 1048576)
            return qsTr("%1 MB").arg(Number(n / 1048576).toLocaleString(Qt.locale(), "f", 1))
        return qsTr("%1 KB").arg(Number(Math.max(1, Math.round(n / 1024))).toLocaleString(Qt.locale(), "f", 0))
    }

    readonly property var sortedWallhavenLibrary: {
        const list = backend.wallhavenLibrary.filter(w => w.path !== pendingDeletePath)
        if (wallhavenLibrarySort === "oldest")
            return list.sort((a, b) => a.modified - b.modified)
        if (wallhavenLibrarySort === "resolution")
            return list.sort((a, b) => (b.pixels - a.pixels) || (b.modified - a.modified))
        if (wallhavenLibrarySort === "size")
            return list.sort((a, b) => (b.fileSize - a.fileSize) || (b.modified - a.modified))
        if (wallhavenLibrarySort === "name")
            return list.sort((a, b) => a.id.localeCompare(b.id))
        return list.sort((a, b) => b.modified - a.modified)
    }

    Timer {
        id: wallhavenDebounce
        interval: 450
        onTriggered: window.searchWallhaven(1)
    }

    readonly property var filteredDiscoverThemes: {
        const q = discoverQuery.trim().toLowerCase()
        const list = backend.catalogThemes.filter(t => {
            if (discoverTone === "dark" && t.light)
                return false
            if (discoverTone === "light" && !t.light)
                return false
            if (discoverTone === "oled" && !t.oled)
                return false
            if (q.length > 0) {
                const hay = (t.name + " " + t.slug + " " + t.author + " " + t.hue + " " + t.description).toLowerCase()
                if (hay.indexOf(q) === -1)
                    return false
            }
            return true
        })
        if (discoverSort === "name") {
            return list.slice().sort((a, b) => a.name.localeCompare(b.name))
        }
        if (discoverSort === "newest") {
            return list.slice().sort((a, b) => (b.updatedAt || "").localeCompare(a.updatedAt || ""))
        }
        return list
    }

    function themeAnimationDescription(mode) {
        if (mode === "boot-only")
            return qsTr("Keep the boot intro animation and pause continuous theme loops")
        if (mode === "off")
            return qsTr("Pause all theme animations and keep still wallpapers")
        return qsTr("Play boot intro and continuous ambient theme loops")
    }

    readonly property var filteredThemes: {
        const q = themeQuery.trim().toLowerCase()
        return backend.themes.filter(t => {
            if (themeFilter === "dark" && t.light)
                return false
            if (themeFilter === "light" && !t.light)
                return false
            if (themeFilter === "animated" && !t.hasIntro && !t.hasLoop)
                return false
            if (themeFilter === "custom" && t.source === "stock")
                return false
            if (q.length > 0) {
                const hay = (t.name + " " + t.slug + " " + t.source).toLowerCase()
                if (hay.indexOf(q) === -1)
                    return false
            }
            return true
        })
    }

    function showSnap(index) {
        if (index < 0 || index >= visibleResults.length)
            return
        showSnapForAddress(visibleResults[index].address)
    }

    function activateResult(index) {
        const entry = visibleResults[index]
        if (!entry)
            return
        backend.activate(backend.results.findIndex(candidate => candidate.address === entry.address
                                                  && candidate.workspace === entry.workspace))
    }

    function applyPendingCycle() {
        if (!cycling || !pendingCycleSteps || !visibleResults.length)
            return
        const start = visibleResults.findIndex(entry => entry.address === cycleFrom)
        const steps = pendingCycleSteps
        pendingCycleSteps = 0
        results.currentIndex = (start + steps) % visibleResults.length
        results.positionViewAtIndex(results.currentIndex, ListView.Contain)
    }

    function cycleWindows(workspace, address) {
        stopRecording()
        if (help.opened)
            help.close()
        if (cycling && workspace === cycleOrigin && pages.currentIndex === 0 && visibleResults.length && !pendingCycleSteps) {
            moveSelection(1)
            return
        }
        if (!cycling || workspace !== cycleOrigin || pages.currentIndex !== 0) {
            cycleOrigin = workspace
            cycleWorkspace = workspace
            cycleFrom = address
            pendingCycleSteps = 0
            searchField.clear()
            cycling = true
        }
        pages.currentIndex = 0
        hudStrip.forceActiveFocus()
        pendingCycleSteps++
        Qt.callLater(applyPendingCycle)
    }

    function openSearch() {
        stopRecording()
        if (help.opened)
            help.close()
        cycling = false
        pendingCycleSteps = 0
        selectedSpaceFilter = 0
        backend.clearError()
        pages.currentIndex = 0
        searchField.forceActiveFocus()
        searchField.selectAll()
    }

    function stepCycleWorkspace(direction) {
        const ids = backend.workspaces.map(workspace => workspace.id)
        if (cycleWorkspace !== 0 && !ids.includes(cycleWorkspace))
            ids.push(cycleWorkspace)
        ids.sort((left, right) => left - right)
        if (ids.length === 0)
            return
        const index = ids.indexOf(cycleWorkspace)
        cycleWorkspace = ids[(index + direction + ids.length) % ids.length]
        pendingCycleSteps = 0
        results.currentIndex = visibleResults.length ? 0 : -1
        results.positionViewAtBeginning()
        hudStrip.positionViewAtBeginning()
    }

    function showSnapForAddress(address) {
        stopRecording()
        if (help.opened)
            help.close()
        cycling = false
        pendingCycleSteps = 0
        searchField.clear()
        if (titlebarPopup && snapAddress !== address)
            popupTargetSeen = false
        snapAddress = address
        if (titlebarPopup) {
            popupChoices.forceActiveFocus()
            dropdownReveal.restart()
        } else {
            pages.currentIndex = 2
            snapPage.forceActiveFocus()
        }
    }

    function showSearch() {
        stopRecording()
        backend.clearError()
        pages.currentIndex = 0
        if (cycling)
            hudStrip.forceActiveFocus()
        else
            searchField.forceActiveFocus()
    }

    function moveSelection(step) {
        if (results.count === 0)
            return
        results.currentIndex = (results.currentIndex + step + results.count) % results.count
        results.positionViewAtIndex(results.currentIndex, ListView.Contain)
        if (hudMode)
            hudStrip.positionViewAtIndex(results.currentIndex, ListView.Contain)
    }

    function triggerPageUnfold(fromSlot, toSlot) {
        if (origamiEmblem)
            origamiEmblem.flap()
        if (window.motion(1) <= 0)
            return
        const dir = toSlot >= fromSlot ? 1 : -1
        pages.foldStartAngle = (window.rightToLeft ? -dir : dir) * 6.5
        pageUnfoldAnim.restart()
        creaseSheenAnim.restart()
    }

    function navSlotForPage(pageIndex) {
        if (pageIndex === 0) return 0
        if (pageIndex === 3) return 1
        if (pageIndex === 4) return 2
        if (pageIndex === 1) return 3
        return 4
    }

    Component.onCompleted: {
        if (!titlebarPopup) {
            showSearch()
            if (window.motion(1) > 0) {
                shellUnfoldAnim.restart()
                creaseSheenAnim.restart()
            }
        }
    }
    Connections {
        target: backend
        function onSwitched() { window.close() }
        function onOverlayOpened() { if (window.titlebarPopup) window.close() }
        function onResultsChanged() {
            if (results.currentIndex < 0 || results.currentIndex >= results.count)
                results.currentIndex = results.count ? 0 : -1
            if (window.pendingCycleSteps)
                Qt.callLater(window.applyPendingCycle)
        }
        function onWorkspacesChanged() {
            if (window.selectedWorkspaceId <= 0 && backend.workspaces.length)
                window.selectedWorkspaceId = backend.activeWorkspace > 0 ? backend.activeWorkspace : backend.workspaces[0].id
            if (window.selectedSpaceFilter > 0 && !backend.workspaces.some(ws => ws.id === window.selectedSpaceFilter))
                window.selectedSpaceFilter = 0
        }
        function onMonitorsChanged() {
            window.syncDraftMonitors(false)
        }
        function onPreviewChanged() {
            if (!backend.previewActive && window.draftDirty)
                window.syncDraftMonitors(true)
        }
        function onShortcutChanged() { mainShortcutEditor.syncFromBackend() }
        function onSearchShortcutChanged() { searchShortcutEditor.syncFromBackend() }
    }

    function switchSubTab(index) {
        stopRecording()
        backend.clearError()
        window.confirmResetSettings = false
        window.confirmRemoveOmagami = false
        if (pages.currentIndex === 1 && index >= 0 && index <= 3) {
            window.settingsTab = index
            if (index === 0) mainShortcutEditor.focusInput()
        } else if (pages.currentIndex === 4 && index >= 0 && index <= 3) {
            window.themesTab = index
            if (index === 0) {
                window.syncDraftMonitors(false)
                themesPage.forceActiveFocus()
            } else if (index === 1) {
                themeSearchField.forceActiveFocus()
            } else if (index === 2) {
                backend.fetchThemeCatalog(false)
                discoverSearchField.forceActiveFocus()
            } else {
                window.openWallhaven()
            }
        }
    }

    Shortcut { sequence: "F1"; enabled: !window.titlebarPopup && !window.recordingShortcut; onActivated: { if (help.opened) { help.close(); return } if (window.hudMode) window.openSearch(); help.open() } }
    Shortcut {
        sequence: "F2"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 1 ? window.showSearch() : window.showSettings()
    }
    Shortcut {
        sequence: "Escape"
        enabled: !help.opened && !window.recordingShortcut
        onActivated: {
            if (backend.previewActive) {
                backend.revertMonitorLayout()
                window.syncDraftMonitors(true)
            } else if (window.titlebarPopup || window.hudMode) {
                window.close()
            } else if (pages.currentIndex === 0 && window.selectedSpaceFilter > 0) {
                window.selectedSpaceFilter = 0
                searchField.forceActiveFocus()
            } else if (pages.currentIndex === 0 && workspacePicker.activeFocus) {
                searchField.forceActiveFocus()
            } else if (pages.currentIndex === 0) {
                window.close()
            } else {
                window.showSearch()
            }
        }
    }
    Shortcut {
        sequence: "F3"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 0 && workspacePicker.activeFocus ? window.showSearch() : window.showWorkspaces()
    }
    Shortcut {
        sequence: "F4"
        enabled: !window.titlebarPopup && !help.opened && pages.currentIndex === 0 && window.canSnap && !window.recordingShortcut
        onActivated: window.showSnap(results.currentIndex)
    }
    Shortcut {
        sequence: "F5"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 3 ? window.showSearch() : window.showDisplays()
    }
    Shortcut {
        sequence: "F6"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 4 ? window.showSearch() : window.showThemes()
    }
    Shortcut { sequence: "Ctrl+Q"; enabled: !window.recordingShortcut; onActivated: window.close() }
    Shortcut { sequence: "Ctrl+W"; enabled: !window.recordingShortcut; onActivated: window.close() }
    Shortcut { sequence: "Ctrl+1"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(1) }
    Shortcut { sequence: "Ctrl+3"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(2) }
    Shortcut { sequence: "Ctrl+4"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(3) }
    Shortcut {
        sequence: "Up"
        enabled: !window.titlebarPopup && pages.currentIndex === 0 && !help.opened && !workspacePicker.activeFocus
        onActivated: window.moveSelection(-1)
    }
    Shortcut {
        sequence: "Down"
        enabled: !window.titlebarPopup && pages.currentIndex === 0 && !help.opened && !workspacePicker.activeFocus
        onActivated: window.moveSelection(1)
    }
    Shortcut {
        sequence: "Left"
        enabled: !window.titlebarPopup && window.cycling && pages.currentIndex === 0 && !help.opened
        onActivated: window.stepCycleWorkspace(-1)
    }
    Shortcut {
        sequence: "Right"
        enabled: !window.titlebarPopup && window.cycling && pages.currentIndex === 0 && !help.opened
        onActivated: window.stepCycleWorkspace(1)
    }
    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: !window.titlebarPopup && window.cycling && pages.currentIndex === 0 && !help.opened
        onActivated: {
            if (window.visibleResults.length > 0 && results.currentIndex >= 0)
                window.activateResult(results.currentIndex)
            else if (window.cycleWorkspace > 0)
                backend.focusWorkspace(window.cycleWorkspace)
        }
    }

    component RelayLabel: Label {
        textFormat: Text.PlainText
        color: theme.foreground
        elide: Text.ElideRight
    }

    // Keyboard focus ring: 2 px, 2 px outside its control, so it is never
    // confused with a border or hover. Put it inside a control's background.
    component FocusRing: Rectangle {
        property real controlRadius: 0
        property bool shown: false
        anchors.fill: parent
        anchors.margins: -(Ix.ringWidth + Ix.ringOffset)
        radius: controlRadius > 0 ? controlRadius + Ix.ringWidth + Ix.ringOffset : 0
        color: "transparent"
        border.width: Ix.ringWidth
        border.color: window.focusRingColor
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
    }

    component Keycap: Rectangle {
        id: cap
        property string label: ""
        property bool accented: false
        property bool compact: false
        implicitWidth: Math.max(compact ? 20 : 24, capText.implicitWidth + (compact ? 10 : 14))
        implicitHeight: compact ? 20 : 24
        radius: Math.min(5, theme.radius)
        color: accented
            ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
            : Qt.alpha(theme.foreground, theme.light ? 0.08 : 0.11)
        border.color: accented
            ? Qt.alpha(theme.accent, 0.55)
            : Qt.alpha(theme.foreground, theme.light ? 0.20 : 0.22)
        border.width: 1

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 1
            anchors.rightMargin: 1
            height: 2
            radius: Math.min(4, theme.radius)
            color: Qt.alpha(cap.accented ? theme.accent : theme.foreground, 0.16)
        }

        RelayLabel {
            id: capText
            anchors.centerIn: parent
            text: cap.label
            font.pixelSize: cap.compact ? 10 : 11
            font.weight: Font.DemiBold
            color: cap.accented ? theme.accentText : theme.foreground
        }
    }

    component ChordPreview: Row {
        id: chord
        property var parts: []
        property bool accented: false
        property bool compact: false
        property bool joinWithPlus: true
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true
        spacing: 4

        Repeater {
            model: chord.parts
            delegate: Row {
                required property string modelData
                required property int index
                spacing: 4

                RelayLabel {
                    visible: index > 0 && chord.joinWithPlus
                    text: "+"
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: chord.compact ? 10 : 11
                    color: window.subtleForeground
                }
                Keycap {
                    label: modelData
                    accented: chord.accented
                    compact: chord.compact
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    component ActionButton: AbstractButton {
        id: btn
        property bool primary: false
        property bool active: false
        property bool danger: false
        property bool ghost: false
        property string hint: ""
        property bool dot: false
        property color dotColor: theme.accent
        property int buttonHeight: 32
        padding: 0
        leftPadding: 12
        rightPadding: 12
        topPadding: 0
        bottomPadding: 0
        implicitWidth: Math.max(btnRow.implicitWidth + leftPadding + rightPadding, 56)
        implicitHeight: buttonHeight
        hoverEnabled: true
        focusPolicy: Qt.TabFocus

        // State layer over the variant's base fill (Ix.hover / Ix.pressed).
        readonly property real stateLayer: !enabled ? 0 : down ? Ix.pressed : hovered ? Ix.hover : 0
        Accessible.role: Accessible.Button
        Accessible.name: ToolTip.text.length > 0 ? ToolTip.text : text
        Accessible.description: hint

        background: Rectangle {
            radius: window.uiRadius
            color: !btn.enabled
                ? Qt.alpha(theme.foreground, btn.ghost ? 0.0 : Ix.disabledFill)
                : btn.primary
                    ? (btn.down ? Qt.darker(theme.accent, 1.15)
                       : btn.hovered ? Qt.lighter(theme.accent, theme.light ? 0.94 : 1.08)
                       : theme.accent)
                    : btn.danger
                        ? Qt.alpha(window.dangerColor, 0.09 + btn.stateLayer)
                        : btn.active
                            ? Qt.alpha(theme.accent, Ix.selected + btn.stateLayer)
                            : btn.ghost
                                ? Qt.alpha(theme.foreground, btn.stateLayer * 1.5)
                                : Qt.alpha(theme.foreground, 0.07 + btn.stateLayer)
            border.width: btn.primary || btn.ghost ? 0 : 1
            border.color: !btn.enabled
                ? Qt.alpha(theme.foreground, 0.06)
                : btn.danger
                    ? Qt.alpha(window.dangerColor, btn.hovered ? 0.72 : 0.34)
                    : btn.active
                        ? Qt.alpha(theme.accentText, 0.60)
                        : Qt.alpha(theme.foreground, btn.hovered ? 0.18 : 0.11)
            scale: btn.down ? Ix.pressScale : 1

            FocusRing { controlRadius: window.uiRadius; shown: btn.visualFocus }
            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
        }

        contentItem: Item {
            implicitWidth: btnRow.implicitWidth
            implicitHeight: btnRow.implicitHeight

            RowLayout {
                id: btnRow
                anchors.centerIn: parent
                spacing: 6

                Rectangle {
                    visible: btn.dot
                    implicitWidth: 7
                    implicitHeight: 7
                    radius: 3.5
                    color: btn.dotColor
                    Layout.alignment: Qt.AlignVCenter
                }
                RelayLabel {
                    text: btn.text
                    font.pixelSize: 12
                    font.weight: btn.primary || btn.active ? Font.DemiBold : Font.Medium
                    color: !btn.enabled
                        ? Qt.alpha(theme.foreground, Ix.disabledContent)
                        : btn.primary ? theme.accentForeground
                        : btn.danger ? window.dangerColor
                        : btn.active ? theme.accentText
                        : theme.foreground
                    Layout.alignment: Qt.AlignVCenter
                }
                Keycap {
                    visible: btn.hint.length > 0
                    label: btn.hint
                    compact: true
                    accented: btn.active
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }
        HoverHandler { cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }

    component SegmentedBar: Rectangle {
        id: seg
        property var items: []
        property string currentId: ""
        property bool compact: false
        // Unified navigation & control variants:
        //  "nav"       : elevated header pill-dock with sliding accent-tinted thumb
        //  "tabs"      : full-width section tabs on a hairline with soft active wash & sliding bar
        //  "segmented" : recessed option track with sliding accent-tinted thumb
        //  "pills"     : crisp standalone filter chips matching toolbar control geometry
        property string variant: "segmented"
        signal picked(string value)

        readonly property bool isNav: variant === "nav"
        readonly property bool isTabs: variant === "tabs"
        readonly property bool isPills: variant === "pills"
        readonly property bool isSegmented: !isNav && !isTabs && !isPills
        readonly property bool hasTrack: isNav || isSegmented
        readonly property int activeIndex: {
            for (let i = 0; i < items.length; ++i)
                if (items[i] && items[i].key === currentId)
                    return i
            return -1
        }
        readonly property Item activeButton: activeIndex >= 0 && activeIndex < segRepeater.count
            ? segRepeater.itemAt(activeIndex) : null

        implicitWidth: isSegmented
            ? Math.max(120, segRow.implicitWidth + 6)
            : isNav
                ? segRow.implicitWidth + 6
                : segRow.implicitWidth
        implicitHeight: isTabs ? 36 : isNav ? 34 : isPills ? 30 : (compact ? 30 : 34)
        radius: isNav ? window.uiRadius + 3 : isSegmented ? window.uiRadius + 2 : 0
        opacity: enabled ? 1.0 : 0.45
        color: hasTrack
            ? Qt.alpha(theme.foreground, theme.light ? 0.048 : 0.058)
            : "transparent"
        border.color: hasTrack ? Qt.alpha(theme.foreground, theme.light ? 0.11 : 0.11) : "transparent"
        border.width: hasTrack ? 1 : 0

        // Full-width bottom hairline for section tabs
        Rectangle {
            visible: seg.isTabs
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: window.hairline
        }

        // Sliding accent-tinted thumb for primary "nav" dock and "segmented" selectors
        Rectangle {
            visible: seg.hasTrack && !!seg.activeButton && seg.activeButton.width > 0
            x: seg.activeButton ? segRow.x + seg.activeButton.x : 3
            y: 3
            width: seg.activeButton ? seg.activeButton.width : 0
            height: Math.max(0, seg.height - 6)
            radius: seg.isNav ? window.uiRadius : Math.max(5, window.uiRadius - 1)
            color: seg.isNav
                ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
                : Qt.alpha(theme.accent, theme.light ? 0.15 : 0.20)
            border.width: 1
            border.color: seg.isNav
                ? Qt.alpha(theme.accentText, theme.light ? 0.42 : 0.50)
                : Qt.alpha(theme.accentText, theme.light ? 0.36 : 0.44)
            Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
            Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }

            // Subtle top specular sheen on the active thumb
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                anchors.topMargin: 1
                height: 1
                color: Qt.alpha(theme.light ? "#ffffff" : theme.accentText, theme.light ? 0.45 : 0.20)
            }
        }

        // Subtle sliding active wash for section "tabs"
        Rectangle {
            visible: seg.isTabs && !!seg.activeButton && seg.activeButton.width > 0
            x: seg.activeButton ? segRow.x + seg.activeButton.x : 0
            y: 2
            width: seg.activeButton ? seg.activeButton.width : 0
            height: Math.max(0, seg.height - 8)
            radius: window.uiRadius
            color: Qt.alpha(theme.accent, theme.light ? 0.08 : 0.10)
            Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
            Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        }

        // Sliding crisp accent indicator flush on the hairline for "tabs"
        Rectangle {
            visible: seg.isTabs && !!seg.activeButton && seg.activeButton.width > 0
            readonly property real inset: 8
            x: seg.activeButton ? segRow.x + seg.activeButton.x + inset : 0
            y: seg.height - 2.5
            width: seg.activeButton ? Math.max(14, seg.activeButton.width - inset * 2) : 0
            height: 2.5
            radius: 1.25
            color: theme.accent
            Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
            Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        }

        RowLayout {
            id: segRow
            anchors.left: parent.left
            anchors.right: seg.isSegmented ? parent.right : undefined
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.margins: seg.hasTrack ? 3 : 0
            anchors.bottomMargin: seg.isTabs ? 3 : (seg.hasTrack ? 3 : 0)
            spacing: seg.isPills ? 6 : seg.isTabs ? 4 : 2

            Repeater {
                id: segRepeater
                model: seg.items
                delegate: AbstractButton {
                    id: segItem
                    required property var modelData
                    readonly property bool selected: seg.currentId === modelData.key
                    objectName: modelData.objectName || ""
                    Layout.fillWidth: seg.isSegmented
                    Layout.fillHeight: true
                    Layout.preferredWidth: seg.isSegmented ? 1 : -1
                    implicitWidth: segLabel.implicitWidth + (seg.isPills ? 22 : seg.isTabs ? 24 : seg.isNav ? 24 : 18)
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    onClicked: seg.picked(modelData.key)
                    Accessible.role: seg.isNav || seg.isTabs ? Accessible.PageTab : Accessible.RadioButton
                    Accessible.name: modelData.label
                    Accessible.checkable: true
                    Accessible.checked: selected

                    background: Item {
                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: seg.isTabs ? 2 : 0
                            anchors.bottomMargin: seg.isTabs ? 3 : 0
                            radius: seg.isPills
                                ? window.uiRadius
                                : seg.isSegmented
                                    ? Math.max(5, window.uiRadius - 1)
                                    : window.uiRadius
                            color: seg.isPills
                                ? (segItem.selected
                                    ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.24)
                                    : segItem.hovered
                                        ? Qt.alpha(theme.foreground, theme.light ? 0.10 : 0.11)
                                        : Qt.alpha(theme.foreground, theme.light ? 0.048 : 0.058))
                                : seg.hasTrack
                                    ? (segItem.hovered && !segItem.selected ? Qt.alpha(theme.foreground, Ix.hover) : "transparent")
                                    : (segItem.hovered && !segItem.selected ? Qt.alpha(theme.foreground, Ix.hover) : "transparent")
                            border.width: seg.isPills ? 1 : 0
                            border.color: seg.isPills
                                    ? (segItem.selected
                                        ? Qt.alpha(theme.accentText, theme.light ? 0.48 : 0.54)
                                        : segItem.hovered
                                            ? Qt.alpha(theme.foreground, 0.20)
                                            : Qt.alpha(theme.foreground, theme.light ? 0.11 : 0.11))
                                    : "transparent"
                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                            FocusRing {
                                controlRadius: parent.radius
                                shown: segItem.visualFocus
                            }
                        }
                    }

                    contentItem: RelayLabel {
                        id: segLabel
                        text: segItem.modelData.label
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: seg.isNav ? 12 : (seg.compact ? 11 : 12)
                        font.weight: segItem.selected ? Font.DemiBold : Font.Medium
                        color: segItem.selected
                            ? (seg.isTabs ? theme.foreground : theme.accentText)
                            : (segItem.hovered ? theme.foreground : Qt.alpha(theme.foreground, 0.68))
                        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                    }
                    HoverHandler { cursorShape: seg.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                }
            }
        }
    }

    component TogglePill: Switch {
        id: sw
        property bool danger: false
        readonly property color activeColor: danger ? window.dangerColor : theme.accent
        implicitWidth: 42
        implicitHeight: 24
        padding: 0
        hoverEnabled: true
        opacity: enabled ? 1.0 : 0.45

        indicator: Rectangle {
            implicitWidth: 42
            implicitHeight: 24
            x: 0
            y: (sw.height - height) / 2
            radius: 12
            color: sw.checked
                ? sw.activeColor
                : Qt.alpha(theme.foreground, theme.light ? 0.16 : 0.18)
            border.width: 1
            border.color: sw.checked
                ? Qt.alpha(sw.activeColor, 0.9)
                : Qt.alpha(theme.foreground, sw.hovered ? 0.34 : 0.24)
            Behavior on color { ColorAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }

            FocusRing { controlRadius: parent.radius; shown: sw.visualFocus }

            Rectangle {
                x: sw.checked ? parent.width - width - 3 : 3
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: sw.checked ? (sw.danger ? "#ffffff" : theme.accentForeground) : theme.foreground
                Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
            }
        }
        contentItem: Item { implicitWidth: 0; implicitHeight: 0 }
        HoverHandler { cursorShape: sw.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }

    component SettingToggleRow: RowLayout {
        id: toggleRow
        property string title: ""
        property string subtitle: ""
        property bool checked: false
        signal toggled(bool value)

        Layout.fillWidth: true
        spacing: 12
        opacity: enabled ? 1.0 : 0.45

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            // The label is part of the target (Fitts): clicking it toggles too.
            TapHandler { onTapped: toggleRow.toggled(!toggleRow.checked) }
            HoverHandler { cursorShape: toggleRow.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
            RelayLabel {
                Layout.fillWidth: true
                text: toggleRow.title
                font.pixelSize: 13
                font.weight: Font.Medium
            }
            RelayLabel {
                Layout.fillWidth: true
                visible: toggleRow.subtitle.length > 0
                text: toggleRow.subtitle
                font.pixelSize: 11
                color: window.subtleForeground
                wrapMode: Text.WordWrap
            }
        }
        TogglePill {
            id: rowSwitch
            Accessible.name: toggleRow.title
            Accessible.description: toggleRow.subtitle
            onToggled: toggleRow.toggled(checked)
            Binding on checked {
                value: toggleRow.checked
            }
        }
    }

    component SettingSliderRow: ColumnLayout {
        id: sliderRow
        property string title: ""
        property string valueText: ""
        property real from: 0
        property real to: 100
        property real stepSize: 1
        property real value: 0
        property bool sliderEnabled: true
        property bool resettable: false
        // True while the value comes from the theme rather than the user.
        property bool followsTheme: false
        property string resetLabel: qsTr("Use theme")
        readonly property bool effectiveEnabled: enabled && sliderEnabled
        signal moved(real newValue)
        signal resetRequested()

        Layout.fillWidth: true
        spacing: 4
        opacity: effectiveEnabled ? 1.0 : 0.45

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            RelayLabel {
                Layout.fillWidth: true
                text: sliderRow.title
                font.pixelSize: 13
                font.weight: Font.Medium
            }
            Rectangle {
                visible: sliderRow.resettable
                radius: window.chipRadius
                color: resetHover.hovered ? Qt.alpha(theme.foreground, 0.14) : Qt.alpha(theme.foreground, 0.07)
                border.width: 1
                border.color: Qt.alpha(theme.foreground, 0.18)
                implicitWidth: resetChipLabel.implicitWidth + 12
                implicitHeight: 20
                RelayLabel {
                    id: resetChipLabel
                    anchors.centerIn: parent
                    text: "↺ " + sliderRow.resetLabel
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    color: resetHover.hovered ? theme.foreground : window.subtleForeground
                }
                HoverHandler { id: resetHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: sliderRow.resetRequested() }
            }
            Rectangle {
                radius: window.chipRadius
                color: sliderRow.followsTheme ? Qt.alpha(theme.foreground, 0.06) : Qt.alpha(theme.accent, 0.14)
                border.color: sliderRow.followsTheme ? Qt.alpha(theme.foreground, 0.14) : Qt.alpha(theme.accent, 0.35)
                implicitWidth: sliderBadge.implicitWidth + 12
                implicitHeight: 20
                RelayLabel {
                    id: sliderBadge
                    anchors.centerIn: parent
                    text: sliderRow.valueText
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: sliderRow.followsTheme ? window.subtleForeground : theme.accentText
                }
            }
        }
        Slider {
            id: customSlider
            Layout.fillWidth: true
            implicitHeight: 24
            enabled: sliderRow.effectiveEnabled
            from: sliderRow.from
            to: sliderRow.to
            stepSize: sliderRow.stepSize
            onMoved: sliderRow.moved(value)
            Binding on value {
                when: !customSlider.pressed
                value: sliderRow.value
            }
            HoverHandler { cursorShape: customSlider.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

            background: Rectangle {
                x: customSlider.leftPadding
                y: customSlider.topPadding + customSlider.availableHeight / 2 - height / 2
                width: customSlider.availableWidth
                height: 5
                radius: 2.5
                color: Qt.alpha(theme.foreground, 0.16)

                Rectangle {
                    width: customSlider.visualPosition * parent.width
                    height: parent.height
                    radius: 2.5
                    color: theme.accent
                }
            }
            handle: Rectangle {
                x: customSlider.leftPadding + customSlider.visualPosition * (customSlider.availableWidth - width)
                y: customSlider.topPadding + customSlider.availableHeight / 2 - height / 2
                width: 15
                height: 15
                radius: 7.5
                color: theme.accent
                border.width: 2
                border.color: theme.background
                scale: customSlider.pressed ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            }
        }
    }

    component SettingsCard: Rectangle {
        default property alias content: cardCol.data
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + window.cardPadding * 2
        radius: window.cardRadius
        color: window.cardFill
        border.color: window.cardBorder
        border.width: 1

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: window.cardPadding
            spacing: window.cardSpacing
        }
    }

    component ShortcutEditorCard: Rectangle {
        id: editor
        property string recorderId: ""
        property string title: ""
        property string subtitle: ""
        property string currentValue: ""
        property string defaultValue: ""
        property string placeholder: ""
        property bool allowClear: false
        property string fieldObjectName: ""
        property string recordButtonObjectName: ""
        property string recorderObjectName: ""
        signal applyRequested(string text)

        readonly property bool isRecording: window.activeRecorder === recorderId
        property var heldModifiers: []
        property bool justCaptured: false
        readonly property string draftTrimmed: inputField.text.trim()
        readonly property string draftNormalized: draftTrimmed.length > 0 ? backend.normalizeShortcut(draftTrimmed) : ""
        readonly property bool draftValid: draftTrimmed.length === 0 ? allowClear : draftNormalized.length > 0
        readonly property bool canApply: !backend.busy && draftValid
            && (draftTrimmed.length === 0 ? currentValue.length > 0 : draftNormalized !== currentValue)

        function syncFromBackend() {
            inputField.text = currentValue
            justCaptured = false
            heldModifiers = []
        }

        function focusInput() {
            inputField.forceActiveFocus()
            inputField.selectAll()
        }

        function startRecording() {
            justCaptured = false
            heldModifiers = []
            backend.clearError()
            window.activeRecorder = recorderId
            recorderBox.forceActiveFocus()
        }

        function cancelRecording() {
            if (isRecording)
                window.activeRecorder = ""
            heldModifiers = []
            inputField.forceActiveFocus()
        }

        Layout.fillWidth: true
        implicitHeight: editorColumn.implicitHeight + 24
        radius: window.cardRadius
        color: window.cardFill
        border.width: 1
        border.color: isRecording ? Qt.alpha(theme.accent, 0.85) : window.cardBorder
        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: editorColumn
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    RelayLabel {
                        Layout.fillWidth: true
                        text: editor.title
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        text: editor.subtitle
                        font.pixelSize: 11
                        color: window.subtleForeground
                    }
                }

                ChordPreview {
                    visible: editor.currentValue.length > 0
                    parts: backend.shortcutParts(editor.currentValue)
                    accented: true
                }
                Rectangle {
                    visible: editor.currentValue.length === 0
                    radius: window.chipRadius
                    color: Qt.alpha(theme.foreground, 0.08)
                    implicitWidth: unsetLabel.implicitWidth + 12
                    implicitHeight: 22
                    RelayLabel {
                        id: unsetLabel
                        anchors.centerIn: parent
                        text: qsTr("Not set")
                        font.pixelSize: 11
                        color: window.subtleForeground
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                // Typing mode input field (always present in tree so tests can inspect/type directly).
                TextField {
                    id: inputField
                    objectName: editor.fieldObjectName
                    visible: !editor.isRecording
                    Layout.fillWidth: true
                    implicitHeight: 34
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 0
                    bottomPadding: 0
                    verticalAlignment: TextInput.AlignVCenter
                    font.pixelSize: 13
                    color: theme.foreground
                    selectByMouse: true
                    maximumLength: 40
                    enabled: !backend.busy
                    onTextEdited: editor.justCaptured = false
                    onAccepted: if (editor.canApply) editor.applyRequested(inputField.text)

                    RelayLabel {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        visible: inputField.text.length === 0 && inputField.preeditText.length === 0
                        text: editor.placeholder
                        font.pixelSize: 13
                        color: window.subtleForeground
                    }

                    background: Rectangle {
                        radius: window.controlRadius
                        color: Qt.alpha(theme.background, theme.light ? 0.65 : 0.45)
                        border.width: 1
                        border.color: inputField.activeFocus
                            ? theme.accent
                            : (editor.draftTrimmed.length > 0 && !editor.draftValid)
                                ? window.dangerColor
                                : window.cardBorder
                        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                    }
                }

                // Live recording capture box.
                Rectangle {
                    id: recorderBox
                    objectName: editor.recorderObjectName
                    visible: editor.isRecording
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: window.controlRadius
                    color: Qt.alpha(theme.accent, theme.light ? 0.10 : 0.14)
                    border.width: 1.5
                    border.color: theme.accent
                    focus: editor.isRecording
                    onActiveFocusChanged: if (!activeFocus && editor.isRecording) editor.cancelRecording()

                    Keys.onPressed: function(event) {
                        if (!editor.isRecording)
                            return
                        event.accepted = true
                        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) {
                            editor.cancelRecording()
                            return
                        }
                        editor.heldModifiers = backend.modifiersFromMask(event.modifiers)
                        const captured = backend.shortcutFromKeyEvent(event.key, event.modifiers)
                        if (captured.length > 0) {
                            inputField.text = captured
                            editor.justCaptured = true
                            editor.heldModifiers = []
                            window.activeRecorder = ""
                            inputField.forceActiveFocus()
                        }
                    }

                    Keys.onReleased: function(event) {
                        if (!editor.isRecording)
                            return
                        event.accepted = true
                        editor.heldModifiers = backend.modifiersFromMask(event.modifiers)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8

                        Rectangle {
                            id: recPulse
                            implicitWidth: 8
                            implicitHeight: 8
                            radius: 4
                            color: window.dangerColor
                            SequentialAnimation on opacity {
                                running: editor.isRecording && window.motion(1) > 0
                                loops: Animation.Infinite
                                onRunningChanged: if (!running) recPulse.opacity = 1.0
                                NumberAnimation { from: 1.0; to: 0.25; duration: 550; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 0.25; to: 1.0; duration: 550; easing.type: Easing.InOutSine }
                            }
                        }

                        ChordPreview {
                            visible: editor.heldModifiers.length > 0
                            parts: editor.heldModifiers
                            accented: true
                            compact: true
                        }

                        RelayLabel {
                            Layout.fillWidth: true
                            text: editor.heldModifiers.length > 0
                                ? qsTr("+ press a key…")
                                : qsTr("Press shortcut keys…")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: theme.accentText
                        }

                        Keycap {
                            label: "Esc"
                            compact: true
                        }
                    }
                }

                ActionButton {
                    objectName: editor.recordButtonObjectName
                    focusPolicy: Qt.NoFocus
                    text: editor.isRecording ? qsTr("Cancel") : qsTr("Record")
                    dot: !editor.isRecording
                    dotColor: window.dangerColor
                    active: editor.isRecording
                    buttonHeight: 34
                    enabled: !backend.busy
                    onClicked: editor.isRecording ? editor.cancelRecording() : editor.startRecording()
                }

                ActionButton {
                    text: qsTr("Apply")
                    primary: editor.canApply
                    buttonHeight: 34
                    enabled: editor.canApply && !editor.isRecording
                    onClicked: editor.applyRequested(inputField.text)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RelayLabel {
                    Layout.fillWidth: true
                    font.pixelSize: 11
                    color: editor.justCaptured ? window.successColor
                         : (editor.draftTrimmed.length > 0 && !editor.draftValid) ? window.dangerColor
                         : window.subtleForeground
                    text: editor.isRecording
                        ? qsTr("Hold a modifier (Super, Ctrl, Alt, Shift) and press a key. Esc cancels.")
                        : editor.justCaptured
                            ? qsTr("Captured %1 — click Apply or press Enter to save.").arg(editor.draftNormalized)
                        : (editor.draftTrimmed.length > 0 && !editor.draftValid)
                            ? qsTr("Use a modifier and key, e.g. Super+Tab or Alt+Grave.")
                            : qsTr("Type a shortcut or click Record to capture it from your keyboard.")
                }

                ActionButton {
                    visible: editor.defaultValue.length > 0
                    text: qsTr("Restore Super+Tab")
                    buttonHeight: 26
                    enabled: !backend.busy && editor.currentValue !== editor.defaultValue
                    onClicked: editor.applyRequested(editor.defaultValue)
                }
                ActionButton {
                    visible: editor.allowClear && editor.currentValue.length > 0
                    text: qsTr("Clear")
                    danger: true
                    buttonHeight: 26
                    enabled: !backend.busy
                    onClicked: editor.applyRequested("")
                }
            }
        }
    }

    component SnapLayouts: ColumnLayout {
        id: snapChoices
        spacing: window.titlebarPopup ? 4 : 10

        RowLayout {
            Layout.fillWidth: true
            visible: !window.titlebarPopup
            spacing: 8

            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                radius: window.chipRadius
                color: Qt.alpha(theme.accent, 0.16)
                border.color: Qt.alpha(theme.accent, 0.4)
                RelayLabel {
                    anchors.centerIn: parent
                    text: "▣"
                    color: theme.accentText
                    font.pixelSize: 14
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                RelayLabel {
                    Layout.fillWidth: true
                    text: window.snapTarget?.title || window.snapTarget?.app || ""
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                RelayLabel {
                    Layout.fillWidth: true
                    visible: (window.snapTarget?.app || "").length > 0
                    text: window.snapTarget?.app || ""
                    font.pixelSize: 11
                    color: window.subtleForeground
                }
            }
            Rectangle {
                visible: window.snapCompanionCount > 0
                radius: window.chipRadius
                color: Qt.alpha(theme.accent, 0.14)
                border.color: Qt.alpha(theme.accent, 0.35)
                implicitWidth: companionLabel.implicitWidth + 12
                implicitHeight: 22
                RelayLabel {
                    id: companionLabel
                    anchors.centerIn: parent
                    text: qsTr("+%1 auto-placed").arg(window.snapCompanionCount)
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: theme.accentText
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: !window.titlebarPopup || width >= 280 ? 3 : width >= 155 ? 2 : 1
            columnSpacing: window.titlebarPopup ? 8 : 10
            rowSpacing: window.titlebarPopup ? 5 : 10

            Repeater {
                model: window.layouts
                delegate: ColumnLayout {
                    id: preset
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 1
                    spacing: window.titlebarPopup ? 3 : 5

                    Item {
                        id: diagram
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        readonly property int activeSlot: {
                            let found = -1
                            for (let i = 0; i < zones.count; ++i) {
                                const candidate = zones.itemAt(i) as Button
                                const active = !!candidate && (candidate.hovered || candidate.activeFocus)
                                if (active && found < 0)
                                    found = i
                            }
                            return found
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -2
                            radius: Math.min(10, theme.radius)
                            color: Qt.alpha(theme.background, 0.32)
                            border.color: Qt.alpha(theme.foreground, 0.12)
                        }
                        Repeater {
                            id: zones
                            model: preset.modelData.slots
                            delegate: Button {
                                id: zone
                                required property var modelData
                                required property int index
                                readonly property bool companionPreview: !preset.modelData.tile
                                    && diagram.activeSlot >= 0
                                    && index !== diagram.activeSlot
                                    && (index < diagram.activeSlot ? index : index - 1) < window.snapCompanionCount
                                x: diagram.width * modelData[0] / preset.modelData.columns
                                y: diagram.height * modelData[1] / preset.modelData.rows
                                width: Math.max(0, diagram.width * modelData[2] / preset.modelData.columns - 3)
                                height: Math.max(0, diagram.height / preset.modelData.rows - 3)
                                enabled: !backend.busy && !!window.snapTarget
                                background: Rectangle {
                                    radius: Math.min(7, theme.radius)
                                    color: Qt.alpha(theme.accent, zone.down ? 0.55
                                        : zone.hovered || zone.activeFocus ? 0.36
                                        : zone.companionPreview ? 0.22 : 0.115)
                                    border.color: Qt.alpha(theme.accent, zone.hovered || zone.activeFocus ? 0.94
                                        : zone.companionPreview ? 0.60 : 0.34)
                                    scale: zone.down ? 0.96 : (zone.hovered || zone.activeFocus ? 1.02 : 1.0)
                                    clip: true
                                    transform: Rotation {
                                        origin.x: width / 2
                                        origin.y: height
                                        axis { x: 1; y: 0; z: 0 }
                                        angle: zone.down ? 6 : (zone.hovered || zone.activeFocus ? -5 : 0)
                                        Behavior on angle {
                                            NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                                        }
                                    }
                                    // Crisp origami corner-fold crease on the hovered/active snap zone
                                    Canvas {
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        width: 11
                                        height: 11
                                        opacity: zone.hovered || zone.activeFocus ? 0.95 : 0.0
                                        Behavior on opacity {
                                            NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                        }
                                        readonly property color foldColor: theme.accent
                                        onFoldColorChanged: requestPaint()
                                        onOpacityChanged: if (opacity > 0) requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.beginPath()
                                            ctx.moveTo(0, 0)
                                            ctx.lineTo(width, 0)
                                            ctx.lineTo(width, height)
                                            ctx.closePath()
                                            ctx.fillStyle = Qt.alpha(foldColor, 0.72)
                                            ctx.fill()
                                        }
                                    }
                                    Behavior on color {
                                        ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                    }
                                    Behavior on border.color {
                                        ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                    }
                                    Behavior on scale {
                                        NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                    }
                                }
                                objectName: preset.modelData.tile ? "tileAction"
                                    : preset.index === 0 && index === 0 ? "firstSnapAction" : ""
                                Accessible.name: preset.modelData.tile ? preset.modelData.name
                                    : qsTr("%1, zone %2").arg(preset.modelData.name).arg(index + 1)
                                contentItem: Text {
                                    text: preset.modelData.tile ? "▦" : ""
                                    color: theme.accentText
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    font.pixelSize: 20
                                }
                                padding: 0
                                onClicked: {
                                    if (preset.modelData.tile)
                                        backend.tileWindow(window.snapAddress)
                                    else
                                        backend.snapWindow(window.snapAddress, preset.modelData.columns,
                                                           preset.modelData.rows, preset.modelData.slots, index)
                                }
                            }
                        }
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        text: preset.modelData.name
                        font.pixelSize: window.titlebarPopup ? 11 : 12
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    Rectangle {
        id: shell
        anchors.fill: parent
        // Hyprland clips the window to `rounding` with an anti-aliased edge that
        // eats the outermost pixel at each corner. Curving our edge line one
        // pixel tighter keeps it inside that clip so the corners stay unbroken.
        radius: theme.radius > 0 ? theme.radius + 1 : 0
        color: theme.background
        gradient: backend.glass ? frost : null
        border.color: theme.borderSize > 0
            ? Qt.alpha(theme.accentText, theme.light ? 0.42 : 0.48)
            : Qt.alpha(theme.foreground, window.titlebarPopup ? 0.24 : (theme.light ? 0.18 : 0.24))
        border.width: theme.borderSize > 0 ? theme.borderSize : 1
        clip: true
        transformOrigin: Item.Top
        transform: Rotation {
            id: shellFoldRot
            origin.x: shell.width / 2
            origin.y: 0
            axis { x: 1; y: 0; z: 0 }
            angle: 0
        }

        ParallelAnimation {
            id: shellUnfoldAnim
            NumberAnimation {
                target: shellFoldRot
                property: "angle"
                from: window.motion(1) > 0 ? -5.5 : 0
                to: 0
                duration: window.motion(Ix.short)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: shell
                property: "scale"
                from: window.motion(1) > 0 ? 0.976 : 1.0
                to: 1.0
                duration: window.motion(Ix.short)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: shell
                property: "opacity"
                from: window.motion(1) > 0 ? 0.0 : 1.0
                to: 1.0
                duration: window.motion(Ix.short)
                easing.type: Easing.OutCubic
            }
        }

        readonly property real baseAlpha: Math.max(0.15, Math.min(1.0, backend.glassOpacity / 100.0))
        readonly property real tintStrength: Math.max(0.0, Math.min(0.50, backend.accentTint / 100.0))
        readonly property color tintedSurface: Qt.tint(theme.background, Qt.alpha(theme.accent, shell.tintStrength))

        Gradient {
            id: frost
            GradientStop {
                position: 0
                color: Qt.alpha(shell.tintedSurface,
                                window.titlebarPopup ? Math.min(0.98, shell.baseAlpha + 0.04)
                                                     : Math.max(0.12, shell.baseAlpha - 0.04))
            }
            GradientStop {
                position: 1
                color: Qt.alpha(shell.tintedSurface,
                                window.titlebarPopup ? Math.min(1.0, shell.baseAlpha + 0.08)
                                                     : Math.min(1.0, shell.baseAlpha + 0.04))
            }
        }

        // Subtle specular top glass rim when frosted glass is enabled.
        Rectangle {
            visible: backend.glass
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 1
            anchors.rightMargin: 1
            anchors.topMargin: 1
            height: 1
            color: Qt.alpha(theme.light ? "#ffffff" : theme.foreground, theme.light ? 0.45 : 0.16)
        }

        // Diagonal origami paper-crease light sheen swept smoothly on open & page folds.
        Rectangle {
            id: creaseSheen
            visible: !window.titlebarPopup && opacity > 0.002
            width: Math.max(96, shell.width * 0.22)
            height: shell.height * 1.5
            x: -width
            y: -shell.height * 0.25
            rotation: 20
            opacity: 0
            z: 20
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.alpha(theme.light ? "#ffffff" : theme.accent, theme.light ? 0.30 : 0.14) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        ParallelAnimation {
            id: creaseSheenAnim
            NumberAnimation {
                target: creaseSheen
                property: "x"
                from: -creaseSheen.width
                to: shell.width + creaseSheen.width * 0.3
                duration: window.motion(Ix.medium)
                easing.type: Easing.OutCubic
            }
            SequentialAnimation {
                NumberAnimation {
                    target: creaseSheen
                    property: "opacity"
                    from: 0.0
                    to: window.motion(1) > 0 ? 1.0 : 0.0
                    duration: window.motion(Ix.micro)
                    easing.type: Easing.OutQuad
                }
                NumberAnimation {
                    target: creaseSheen
                    property: "opacity"
                    to: 0.0
                    duration: window.motion(Ix.short)
                    easing.type: Easing.OutCubic
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: window.hudMode ? 14 : window.outerMargin
            visible: !window.titlebarPopup
            spacing: window.hudMode ? 10 : window.sectionSpacing
            LayoutMirroring.enabled: window.rightToLeft
            LayoutMirroring.childrenInherit: true

            // Header bar (hidden in compact Super+Tab desktop switcher HUD)
            RowLayout {
                Layout.fillWidth: true
                visible: !window.hudMode
                spacing: 10

                // Omagami continuously rotating iridescent origami prism diamond emblem (side view).
                // Uses rigid 3D front-hemisphere projection + VSync momentum integration for zero-pop motion.
                Item {
                    id: origamiEmblem
                    objectName: "origamiEmblem"
                    implicitWidth: 34
                    implicitHeight: 34
                    property real rotPhase: 0.32
                    property real colorPhase: 0.08
                    property real sheenPhase: 0.22
                    property real spinBoost: 0.0
                    property real flashBoost: 0.0

                    function flap() {
                        if (window.motion(1) <= 0)
                            return
                        spinBoost = Math.min(4.8, spinBoost + 3.0)
                        flashBoost = Math.min(1.0, flashBoost + 0.85)
                    }

                    FrameAnimation {
                        id: prismFrameAnim
                        running: window.visible && !window.hudMode && !window.titlebarPopup && window.motion(1) > 0
                        onTriggered: {
                            const dt = Math.min(frameTime, 0.05)
                            const baseSpeed = 0.54 // smooth continuous rotation (~1 facet every ~1.9s)
                            const omega = baseSpeed + origamiEmblem.spinBoost
                            origamiEmblem.rotPhase = (origamiEmblem.rotPhase + omega * dt) % (Math.PI * 2.0)
                            origamiEmblem.colorPhase = (origamiEmblem.colorPhase + (0.13 + origamiEmblem.spinBoost * 0.06) * dt) % 1.0
                            origamiEmblem.sheenPhase = (origamiEmblem.sheenPhase + (0.26 + origamiEmblem.spinBoost * 0.12) * dt) % 1.0
                            if (origamiEmblem.spinBoost > 0.001)
                                origamiEmblem.spinBoost *= Math.exp(-dt * 3.6)
                            else
                                origamiEmblem.spinBoost = 0.0
                            if (origamiEmblem.flashBoost > 0.001)
                                origamiEmblem.flashBoost *= Math.exp(-dt * 4.2)
                            else
                                origamiEmblem.flashBoost = 0.0
                            emblemCanvas.requestPaint()
                        }
                    }

                    readonly property color accentCol: theme.accent
                    readonly property color fgCol: theme.foreground
                    readonly property color bgCol: theme.background
                    onAccentColChanged: emblemCanvas.requestPaint()
                    onFgColChanged: emblemCanvas.requestPaint()
                    onBgColChanged: emblemCanvas.requestPaint()

                    Canvas {
                        id: emblemCanvas
                        anchors.fill: parent
                        Component.onCompleted: requestPaint()
                        onVisibleChanged: if (visible) requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const s = Math.min(width, height) / 32.0
                            const step = Math.PI / 3.0 // 6-sided origami prism diamond
                            const rot = ((origamiEmblem.rotPhase % step) + step) % step
                            const tShift = origamiEmblem.colorPhase
                            const sheen = origamiEmblem.sheenPhase
                            const flash = origamiEmblem.flashBoost
                            const liftScale = 1.0 + flash * 0.055
                            const floatY = Math.sin(origamiEmblem.rotPhase * 2.0) * 0.35

                            // Seamless pearlescent iridescent opal palette
                            const iridStops = [
                                [174, 0.86, 0.72], // mint aqua
                                [198, 0.90, 0.70], // ice cyan
                                [228, 0.86, 0.68], // periwinkle sapphire
                                [268, 0.84, 0.70], // opal violet
                                [318, 0.86, 0.72], // iridescent rose
                                [350, 0.84, 0.76], // pearl blush
                                [38,  0.86, 0.74], // champagne gold
                                [174, 0.86, 0.72]  // exact wrap
                            ]
                            function iridColor(tVal, satScale, lightShift, alpha) {
                                const t = ((tVal % 1.0) + 1.0) % 1.0
                                const pos = t * (iridStops.length - 1)
                                const idx = Math.floor(pos)
                                const frac = pos - idx
                                const a = iridStops[idx]
                                const b = iridStops[idx + 1]
                                let dh = b[0] - a[0]
                                if (dh > 180) dh -= 360
                                if (dh < -180) dh += 360
                                const h = (((a[0] + dh * frac) % 360.0) + 360.0) % 360.0
                                const sat = Math.max(0.25, Math.min(0.98, (a[1] + (b[1] - a[1]) * frac) * satScale))
                                const baseL = a[2] + (b[2] - a[2]) * frac + lightShift - (theme.light ? 0.08 : 0.0)
                                const light = Math.max(0.26, Math.min(0.94, baseL))
                                return Qt.hsla(h / 360.0, sat, light, alpha)
                            }

                            function fillTri(x0, y0, x1, y1, x2, y2, tA, tB, lit, depth) {
                                const grad = ctx.createLinearGradient(x0, y0, x2, y2)
                                const shiftTop = (lit - 0.45) * 0.26 - depth * 0.16 + 0.06 + flash * 0.05
                                const shiftBot = (lit - 0.45) * 0.22 - depth * 0.22 - 0.04
                                grad.addColorStop(0.0, iridColor(tA, 0.96, shiftTop, 0.97))
                                grad.addColorStop(1.0, iridColor(tB, 1.0, shiftBot, 0.97))
                                ctx.beginPath()
                                ctx.moveTo(x0, y0)
                                ctx.lineTo(x1, y1)
                                ctx.lineTo(x2, y2)
                                ctx.closePath()
                                ctx.fillStyle = grad
                                ctx.fill()
                            }

                            ctx.save()
                            ctx.translate(width * 0.5, height * 0.5 + floatY * s)
                            ctx.scale(s * liftScale, s * liftScale)
                            ctx.translate(-16.0, -16.0)
                            ctx.lineJoin = "round"
                            ctx.lineCap = "round"

                            const cx = 16.0
                            const crownY = 4.2
                            const midCrownY = 8.4
                            const girdleY = 12.6
                            const midPavY = 19.8
                            const culetY = 28.8
                            const crownHalfW = 8.6
                            const midCrownHalfW = 11.4
                            const girdleHalfW = 13.8
                            const midPavHalfW = 7.6

                            // Soft continuous pearlescent aura glow
                            const glow = ctx.createRadialGradient(cx, 15.5, 2.0, cx, 15.5, 14.8)
                            glow.addColorStop(0.0, iridColor(0.14 + tShift, 1.0, 0.05, 0.24 + flash * 0.16))
                            glow.addColorStop(0.55, iridColor(0.56 + tShift, 0.95, -0.04, 0.10))
                            glow.addColorStop(1.0, "transparent")
                            ctx.fillStyle = glow
                            ctx.fillRect(0, 0, 32, 32)

                            // Clip all folded 3D origami facets to the exact outer diamond silhouette
                            // so facets enter/exit the silhouette edges with zero pop or gap
                            ctx.save()
                            ctx.beginPath()
                            ctx.moveTo(cx - crownHalfW, crownY)
                            ctx.lineTo(cx + crownHalfW, crownY)
                            ctx.lineTo(cx + girdleHalfW, girdleY)
                            ctx.lineTo(cx, culetY)
                            ctx.lineTo(cx - girdleHalfW, girdleY)
                            ctx.closePath()
                            ctx.clip()

                            const creaseSegs = []
                            const ridgeAngles = []

                            // Render all front-facing rigid 3D facets across (-pi/2, +pi/2)
                            // Every facet keeps its permanent star-crown & kite-pavilion geometry (zero flip-flopping!)
                            for (let k = -2; k <= 2; ++k) {
                                const rawA0 = -Math.PI * 0.5 + rot + k * step
                                const rawA1 = rawA0 + step
                                if (rawA1 <= -Math.PI * 0.5 + 0.001 || rawA0 >= Math.PI * 0.5 - 0.001)
                                    continue

                                const a0 = Math.max(-Math.PI * 0.5, rawA0)
                                const a1 = Math.min(Math.PI * 0.5, rawA1)
                                const midA = (rawA0 + rawA1) * 0.5
                                const clampedMidA = Math.max(-Math.PI * 0.5, Math.min(Math.PI * 0.5, midA))

                                const u0 = Math.sin(a0)
                                const u1 = Math.sin(a1)
                                const uMid = Math.sin(clampedMidA)

                                if (rawA0 > -Math.PI * 0.5 && rawA0 < Math.PI * 0.5)
                                    ridgeAngles.push(rawA0)

                                const tx0 = cx + u0 * crownHalfW
                                const tx1 = cx + u1 * crownHalfW
                                const gx0 = cx + u0 * girdleHalfW
                                const gx1 = cx + u1 * girdleHalfW
                                const cmx = cx + uMid * midCrownHalfW
                                const pmx = cx + uMid * midPavHalfW

                                // Continuous cosine shading & smooth iridescent dispersion per 3D face
                                const lit = Math.max(0.0, Math.cos(clampedMidA + 0.36))
                                const litL = Math.max(0.0, Math.cos(clampedMidA + 0.62))
                                const litR = Math.max(0.0, Math.cos(clampedMidA + 0.08))
                                const baseT = (uMid + 1.0) * 0.32 + tShift

                                // Permanent 4-triangle origami star crown (zero mid-turn switching!)
                                fillTri(tx0, crownY, tx1, crownY, cmx, midCrownY,
                                        baseT - 0.06, baseT + 0.08, Math.min(1.0, lit + 0.30), 0.0)
                                fillTri(tx0, crownY, cmx, midCrownY, gx0, girdleY,
                                        baseT + 0.08, baseT + 0.24, Math.min(1.0, litL + 0.14), 0.10)
                                fillTri(tx1, crownY, gx1, girdleY, cmx, midCrownY,
                                        baseT + 0.20, baseT + 0.36, Math.max(0.14, litR), 0.16)
                                fillTri(gx0, girdleY, cmx, midCrownY, gx1, girdleY,
                                        baseT + 0.30, baseT + 0.46, Math.min(1.0, lit + 0.08), 0.12)

                                // Permanent 3-triangle origami kite pavilion
                                fillTri(gx0, girdleY, gx1, girdleY, pmx, midPavY,
                                        baseT + 0.12, baseT + 0.30, Math.min(1.0, lit + 0.12), 0.16)
                                fillTri(gx0, girdleY, pmx, midPavY, cx, culetY,
                                        baseT + 0.34, baseT + 0.52, Math.max(0.08, litL * 0.72), 0.44)
                                fillTri(pmx, midPavY, gx1, girdleY, cx, culetY,
                                        baseT - 0.10, baseT + 0.14, Math.max(0.12, litR * 0.84), 0.30)

                                // Record internal origami fold creases (fade gracefully at silhouette edge)
                                const vis = Math.max(0.0, Math.cos(clampedMidA))
                                if (vis > 0.08) {
                                    creaseSegs.push([tx0, crownY, cmx, midCrownY, vis])
                                    creaseSegs.push([tx1, crownY, cmx, midCrownY, vis])
                                    creaseSegs.push([gx0, girdleY, cmx, midCrownY, vis])
                                    creaseSegs.push([gx1, girdleY, cmx, midCrownY, vis])
                                    creaseSegs.push([gx0, girdleY, pmx, midPavY, vis])
                                    creaseSegs.push([gx1, girdleY, pmx, midPavY, vis])
                                    creaseSegs.push([pmx, midPavY, cx, culetY, vis])
                                }
                            }

                            // Primary glossy sweeping mirror reflection band (continuous, never jumps)
                            const sweepX1 = -12.0 + sheen * 56.0
                            const refl1 = ctx.createLinearGradient(sweepX1 - 8.5, 2.0, sweepX1 + 8.5, 24.0)
                            refl1.addColorStop(0.0, "transparent")
                            refl1.addColorStop(0.30, iridColor(0.12 + tShift, 1.0, 0.16, 0.24 + flash * 0.18))
                            refl1.addColorStop(0.50, Qt.rgba(1, 1, 1, 0.64 + flash * 0.24))
                            refl1.addColorStop(0.70, iridColor(0.64 + tShift, 1.0, 0.16, 0.22 + flash * 0.16))
                            refl1.addColorStop(1.0, "transparent")
                            ctx.fillStyle = refl1
                            ctx.fillRect(0, 0, 32, 32)

                            // Secondary crisp caustic reflection streak trailing smoothly behind
                            const sheen2 = (sheen + 0.48) % 1.0
                            const sweepX2 = -10.0 + sheen2 * 52.0
                            const refl2 = ctx.createLinearGradient(sweepX2 - 3.6, 3.0, sweepX2 + 3.6, 22.0)
                            refl2.addColorStop(0.0, "transparent")
                            refl2.addColorStop(0.50, Qt.rgba(1, 1, 1, 0.34 + flash * 0.18))
                            refl2.addColorStop(1.0, "transparent")
                            ctx.fillStyle = refl2
                            ctx.fillRect(0, 0, 32, 32)

                            // Luminous origami fold creases (smoothly fading near edges)
                            ctx.lineWidth = 0.68
                            ctx.strokeStyle = Qt.rgba(1, 1, 1, theme.light ? 0.58 : 0.52)
                            ctx.beginPath()
                            ctx.moveTo(cx - girdleHalfW, girdleY)
                            ctx.lineTo(cx + girdleHalfW, girdleY)
                            for (let r = 0; r < ridgeAngles.length; ++r) {
                                const u = Math.sin(ridgeAngles[r])
                                ctx.moveTo(cx + u * crownHalfW, crownY)
                                ctx.lineTo(cx + u * girdleHalfW, girdleY)
                                ctx.lineTo(cx, culetY)
                            }
                            for (let c = 0; c < creaseSegs.length; ++c) {
                                const seg = creaseSegs[c]
                                ctx.moveTo(seg[0], seg[1])
                                ctx.lineTo(seg[2], seg[3])
                            }
                            ctx.stroke()

                            ctx.restore() // end diamond clip

                            // Crisp outer side-view diamond contour
                            ctx.lineWidth = 1.25
                            ctx.strokeStyle = Qt.alpha(theme.foreground, theme.light ? 0.72 : 0.86)
                            ctx.beginPath()
                            ctx.moveTo(cx - crownHalfW, crownY)
                            ctx.lineTo(cx + crownHalfW, crownY)
                            ctx.lineTo(cx + girdleHalfW, girdleY)
                            ctx.lineTo(cx, culetY)
                            ctx.lineTo(cx - girdleHalfW, girdleY)
                            ctx.closePath()
                            ctx.stroke()

                            // Continuously blooming 4-point star sparkles on EVERY ridge passing the light sweet spot
                            // (smoothly fades in/out via cos^10 — zero teleporting!)
                            for (let r = 0; r < ridgeAngles.length; ++r) {
                                const a = ridgeAngles[r]
                                const spark = Math.pow(Math.max(0.0, Math.cos(a + 0.42)), 10.0)
                                if (spark > 0.04) {
                                    const sx = cx + Math.sin(a) * girdleHalfW
                                    const sy = girdleY
                                    const arm = (1.6 + 2.4 * spark) * (1.0 + flash * 0.35)
                                    const waist = arm * 0.23
                                    ctx.fillStyle = Qt.rgba(1, 1, 1, Math.min(1.0, spark * (0.95 + flash * 0.25)))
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

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: origamiEmblem.flap()
                        onClicked: origamiEmblem.flap()
                    }
                }

                RelayLabel {
                    text: pages.currentIndex === 2 ? qsTr("Snap layouts") : "Omagami"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    visible: pages.currentIndex !== 2 && backend.stationActive
                    radius: window.chipRadius
                    color: Qt.alpha(theme.accent, 0.15)
                    border.color: Qt.alpha(theme.accent, 0.35)
                    implicitWidth: stationBadgeText.implicitWidth + 10
                    implicitHeight: 19
                    RelayLabel {
                        id: stationBadgeText
                        anchors.centerIn: parent
                        text: qsTr("Station")
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: theme.accentText
                    }
                }
                Rectangle {
                    visible: pages.currentIndex !== 2 && !backend.enabled
                    radius: window.chipRadius
                    color: Qt.alpha(window.dangerColor, 0.16)
                    border.color: Qt.alpha(window.dangerColor, 0.45)
                    implicitWidth: disabledBadgeText.implicitWidth + 12
                    implicitHeight: 19
                    RelayLabel {
                        id: disabledBadgeText
                        anchors.centerIn: parent
                        text: qsTr("Killed")
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: window.dangerColor
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: window.showSettingsTab(3)
                    }
                }
                Item { Layout.fillWidth: true }

                SegmentedBar {
                    visible: pages.currentIndex !== 2
                    variant: "nav"
                    currentId: pages.currentIndex === 0 ? "spaces"
                             : pages.currentIndex === 3 ? "displays"
                             : pages.currentIndex === 4 ? "themes" : "settings"
                    items: [
                        { key: "spaces", label: qsTr("Spaces") },
                        { key: "displays", label: qsTr("Displays") },
                        { key: "themes", label: qsTr("Themes") },
                        { key: "settings", label: qsTr("Settings") }
                    ]
                    onPicked: function(value) {
                        if (value === "spaces")
                            window.openSearch()
                        else if (value === "displays")
                            window.showDisplays()
                        else if (value === "themes")
                            window.showThemes()
                        else
                            window.showSettings()
                    }
                }

                ActionButton {
                    visible: pages.currentIndex !== 2
                    text: "?"
                    buttonHeight: 34
                    leftPadding: 0
                    rightPadding: 0
                    implicitWidth: 34
                    onClicked: help.open()
                }

                ActionButton {
                    visible: pages.currentIndex === 2
                    text: qsTr("Back")
                    hint: "Esc"
                    onClicked: window.showSearch()
                }
            }

            Rectangle {
                visible: !window.hudMode
                Layout.fillWidth: true
                implicitHeight: 1
                color: window.hairline
            }

            StackLayout {
                id: pages
                objectName: "pages"
                Layout.fillWidth: true
                Layout.fillHeight: true
                property int previousNavSlot: 0
                property real foldStartAngle: 6.5
                transformOrigin: Item.Center
                transform: Rotation {
                    id: pageFoldRot
                    origin.x: pages.width * 0.5
                    origin.y: pages.height * 0.5
                    axis { x: 0; y: 1; z: 0 }
                    angle: 0
                }
                onCurrentIndexChanged: {
                    const nextSlot = window.navSlotForPage(currentIndex)
                    if (nextSlot !== previousNavSlot) {
                        window.triggerPageUnfold(previousNavSlot, nextSlot)
                        previousNavSlot = nextSlot
                    }
                }

                ParallelAnimation {
                    id: pageUnfoldAnim
                    NumberAnimation {
                        target: pageFoldRot
                        property: "angle"
                        from: pages.foldStartAngle
                        to: 0
                        duration: window.motion(Ix.short)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: pages
                        property: "scale"
                        from: window.motion(1) > 0 ? 0.986 : 1.0
                        to: 1.0
                        duration: window.motion(Ix.short)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: pages
                        property: "opacity"
                        from: window.motion(1) > 0 ? 0.72 : 1.0
                        to: 1.0
                        duration: window.motion(Ix.short)
                        easing.type: Easing.OutCubic
                    }
                }

                // Page 0: Compact Super+Tab Desktop Switcher HUD  OR  Unified Spaces & Frames overview
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // --- A. Minimalist Desktop Switcher HUD (Super+Tab) ---
                    ColumnLayout {
                        id: cycleHud
                        objectName: "cycleHud"
                        anchors.fill: parent
                        visible: window.hudMode
                        spacing: 10

                        // Top micro-strip: workspace pills + current space mode + expand-to-search icon
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Row {
                                spacing: 5
                                Repeater {
                                    model: window.hudMode ? backend.workspaces : []
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isCurrent: modelData.id === window.cycleWorkspace
                                        radius: height / 2
                                        implicitWidth: hudWsChip.implicitWidth + 16
                                        implicitHeight: 24
                                        color: isCurrent
                                            ? Qt.alpha(theme.accent, theme.light ? 0.22 : 0.28)
                                            : hudWsHover.hovered ? Qt.alpha(theme.foreground, 0.11) : Qt.alpha(theme.foreground, 0.06)
                                        border.width: isCurrent ? 1 : 0
                                        border.color: Qt.alpha(theme.accentText, 0.50)

                                        RelayLabel {
                                            id: hudWsChip
                                            anchors.centerIn: parent
                                            text: window.workspaceShortBadge(modelData)
                                            font.pixelSize: 11
                                            font.weight: isCurrent ? Font.DemiBold : Font.Medium
                                            color: isCurrent ? theme.accentText : Qt.alpha(theme.foreground, 0.72)
                                        }
                                        TapHandler {
                                            onTapped: {
                                                window.cycleWorkspace = modelData.id
                                                window.pendingCycleSteps = 0
                                                results.currentIndex = window.visibleResults.length ? 0 : -1
                                                hudStrip.positionViewAtBeginning()
                                            }
                                        }
                                        HoverHandler { id: hudWsHover; cursorShape: Qt.PointingHandCursor }
                                    }
                                }
                            }

                            RelayLabel {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pixelSize: 11
                                color: window.subtleForeground
                                text: window.cycleWorkspaceDetails
                                    ? window.workspaceLabel(window.cycleWorkspaceDetails) + " · " + window.modeLabel(window.cycleWorkspaceDetails.mode)
                                    : qsTr("Space %1").arg(window.cycleWorkspace)
                            }

                            ActionButton {
                                ghost: true
                                text: "⌕"
                                buttonHeight: 24
                                leftPadding: 8
                                rightPadding: 8
                                implicitWidth: 28
                                onClicked: window.openSearch()
                            }
                        }

                        // Center horizontal frame switcher strip
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            // Empty workspace state — pressing Enter switches right to it
                            ColumnLayout {
                                anchors.centerIn: parent
                                visible: hudStrip.count === 0 && backend.error.length === 0
                                spacing: 4

                                RelayLabel {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: qsTr("No frames on this space")
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: theme.foreground
                                }
                                RelayLabel {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: qsTr("Press Enter to switch here")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                }
                            }

                            ListView {
                                id: hudStrip
                                objectName: "hudStrip"
                                anchors.fill: parent
                                orientation: ListView.Horizontal
                                model: window.hudMode ? window.visibleResults : []
                                currentIndex: results.currentIndex
                                spacing: 10
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                keyNavigationEnabled: false

                                Keys.onPressed: function(event) {
                                    if (!window.cycling)
                                        return
                                    if (event.key === Qt.Key_Tab) {
                                        window.moveSelection(1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Backtab) {
                                        window.moveSelection(-1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        if (window.visibleResults.length > 0 && results.currentIndex >= 0)
                                            window.activateResult(results.currentIndex)
                                        else if (window.cycleWorkspace > 0)
                                            backend.focusWorkspace(window.cycleWorkspace)
                                        event.accepted = true
                                    } else if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
                                               && (event.key === Qt.Key_Backspace || (event.text.length > 0 && event.text >= " "))) {
                                        const typed = event.key === Qt.Key_Backspace ? "" : event.text
                                        window.openSearch()
                                        if (typed.length > 0) {
                                            searchField.text = typed
                                            searchField.cursorPosition = typed.length
                                        }
                                        event.accepted = true
                                    }
                                }

                                delegate: Rectangle {
                                    id: hudCard
                                    required property var modelData
                                    required property int index
                                    readonly property bool selected: index === results.currentIndex
                                    readonly property string iconUrl: window.appIconUrl(modelData.app, modelData.title)
                                    width: Math.max(126, Math.min(156, Math.floor((hudStrip.width - hudStrip.spacing * Math.max(0, Math.min(5, hudStrip.count) - 1)) / Math.max(1, Math.min(5, hudStrip.count)))))
                                    height: hudStrip.height
                                    radius: window.uiRadius + 3
                                    color: selected
                                        ? Qt.alpha(theme.accent, theme.light ? 0.20 : 0.26)
                                        : hudCardHover.hovered ? Qt.alpha(theme.foreground, 0.10) : Qt.alpha(theme.foreground, 0.05)
                                    border.width: selected ? 1.5 : 1
                                    border.color: selected
                                        ? theme.accentText
                                        : hudCardHover.hovered ? Qt.alpha(theme.foreground, 0.22) : Qt.alpha(theme.foreground, 0.08)
                                    scale: selected ? 1.0 : 0.985
                                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 6

                                        // App icon / fallback emblem
                                        Item {
                                            Layout.alignment: Qt.AlignHCenter
                                            implicitWidth: 42
                                            implicitHeight: 42

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 10
                                                visible: hudAppIcon.status !== Image.Ready
                                                color: hudCard.selected
                                                    ? Qt.alpha(theme.accent, 0.24)
                                                    : Qt.alpha(theme.foreground, 0.09)
                                                border.width: 1
                                                border.color: hudCard.selected
                                                    ? Qt.alpha(theme.accentText, 0.50)
                                                    : Qt.alpha(theme.foreground, 0.10)

                                                RelayLabel {
                                                    anchors.centerIn: parent
                                                    text: hudCard.modelData.floating ? "❐" : "▣"
                                                    font.pixelSize: 19
                                                    color: hudCard.selected ? theme.accentText : theme.foreground
                                                }
                                            }

                                            Image {
                                                id: hudAppIcon
                                                anchors.centerIn: parent
                                                width: 40
                                                height: 40
                                                sourceSize: Qt.size(80, 80)
                                                source: hudCard.iconUrl
                                                fillMode: Image.PreserveAspectFit
                                                smooth: true
                                                mipmap: true
                                                visible: status === Image.Ready
                                            }
                                        }

                                        RelayLabel {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                            font.weight: hudCard.selected ? Font.DemiBold : Font.Medium
                                            color: hudCard.selected ? theme.foreground : Qt.alpha(theme.foreground, 0.85)
                                            text: hudCard.modelData.title || hudCard.modelData.app
                                        }

                                        RelayLabel {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            font.pixelSize: 10
                                            color: hudCard.selected ? theme.accentText : window.subtleForeground
                                            text: hudCard.modelData.app || ""
                                        }
                                    }

                                    TapHandler {
                                        onTapped: {
                                            results.currentIndex = hudCard.index
                                            window.activateResult(hudCard.index)
                                        }
                                    }
                                    HoverHandler {
                                        id: hudCardHover
                                        cursorShape: Qt.PointingHandCursor
                                        onHoveredChanged: if (hovered) results.currentIndex = hudCard.index
                                    }
                                }
                            }
                        }

                        // Quiet micro-hints row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            RelayLabel {
                                font.pixelSize: 10
                                color: Qt.alpha(theme.foreground, 0.56)
                                text: qsTr("Tab switch · ← → space · Enter focus · Type to search")
                            }
                            Item { Layout.fillWidth: true }
                            RelayLabel {
                                font.pixelSize: 10
                                color: Qt.alpha(theme.foreground, 0.56)
                                text: qsTr("Esc close")
                            }
                        }
                    }

                    // --- B. Unified Spaces & Frames Overview ---
                    ColumnLayout {
                        anchors.fill: parent
                        visible: !window.hudMode
                        spacing: window.cardSpacing

                        // Command-palette Search Input
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: window.searchHeight
                            radius: window.uiRadius
                            color: searchField.activeFocus
                                ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                                : mainSearchHover.hovered
                                    ? Qt.alpha(theme.background, theme.light ? 0.74 : 0.50)
                                    : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
                            border.width: searchField.activeFocus ? 1.5 : 1
                            border.color: searchField.activeFocus
                                ? theme.accentText
                                : mainSearchHover.hovered
                                    ? Qt.alpha(theme.foreground, 0.24)
                                    : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                            HoverHandler { id: mainSearchHover }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                RelayLabel {
                                    text: "⌕"
                                    font.pixelSize: 17
                                    color: searchField.activeFocus ? theme.accentText : window.subtleForeground
                                }

                                TextField {
                                    id: searchField
                                    objectName: "searchField"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    leftPadding: 0
                                    rightPadding: 0
                                    topPadding: 0
                                    bottomPadding: 0
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.pixelSize: 14
                                    color: theme.foreground
                                    selectByMouse: true
                                    background: Item {}
                                    onTextChanged: { backend.search(text); results.currentIndex = results.count ? 0 : -1 }
                                    onAccepted: window.activateResult(results.currentIndex)

                                    RelayLabel {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: searchField.text.length === 0 && searchField.preeditText.length === 0
                                        text: qsTr("Search spaces and frames")
                                        font.pixelSize: 14
                                        color: window.subtleForeground
                                    }
                                }

                                Rectangle {
                                    visible: searchField.text.length > 0
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: window.uiRadius
                                    color: clearHover.hovered ? Qt.alpha(theme.foreground, 0.14) : Qt.alpha(theme.foreground, 0.07)
                                    RelayLabel {
                                        anchors.centerIn: parent
                                        text: "✕"
                                        font.pixelSize: 10
                                        color: window.subtleForeground
                                    }
                                    TapHandler { onTapped: { searchField.clear(); searchField.forceActiveFocus() } }
                                    HoverHandler { id: clearHover; cursorShape: Qt.PointingHandCursor }
                                }

                                Rectangle {
                                    visible: results.count > 0
                                    radius: height / 2
                                    color: Qt.alpha(theme.foreground, 0.07)
                                    implicitWidth: countBadge.implicitWidth + 12
                                    implicitHeight: 20
                                    RelayLabel {
                                        id: countBadge
                                        anchors.centerIn: parent
                                        text: String(results.count)
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: window.subtleForeground
                                    }
                                }
                            }
                        }

                        // Master-detail split: Spaces rail on left + Space controls & Frames on right
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: window.sectionSpacing

                            // Left rail: "All spaces" + grouped workspaces
                            Rectangle {
                                visible: window.organizedWorkspaces.length > 0
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.isCompact ? 186 : 214
                                radius: window.cardRadius
                                color: window.cardFill
                                border.width: 1
                                border.color: window.cardBorder
                                clip: true

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 6

                                    // "All spaces" overview filter row
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 34
                                        radius: window.uiRadius
                                        readonly property bool allSelected: window.selectedSpaceFilter === 0
                                        color: allSelected
                                            ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
                                            : allSpacesHover.hovered ? window.cardHoverFill : "transparent"
                                        border.width: allSelected ? 1 : 0
                                        border.color: Qt.alpha(theme.accentText, 0.45)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 6

                                            RelayLabel {
                                                Layout.fillWidth: true
                                                text: qsTr("All spaces")
                                                font.pixelSize: 12
                                                font.weight: parent.parent.allSelected ? Font.DemiBold : Font.Medium
                                                color: parent.parent.allSelected ? theme.accentText : theme.foreground
                                            }
                                            RelayLabel {
                                                text: String(window.totalOpenFrames)
                                                font.pixelSize: 11
                                                color: parent.parent.allSelected ? theme.accentText : window.subtleForeground
                                            }
                                        }
                                        TapHandler {
                                            onTapped: {
                                                window.selectedSpaceFilter = 0
                                                searchField.forceActiveFocus()
                                            }
                                        }
                                        HoverHandler { id: allSpacesHover; cursorShape: Qt.PointingHandCursor }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 1
                                        color: window.hairline
                                    }

                                    ListView {
                                        id: workspacePicker
                                        objectName: "workspacePicker"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        model: window.organizedWorkspaces
                                        clip: true
                                        spacing: 4
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                        function stepWorkspace(delta) {
                                            const list = window.organizedWorkspaces
                                            if (!list || list.length === 0) return
                                            let idx = list.findIndex(w => w.id === window.selectedWorkspaceId)
                                            if (idx < 0) idx = 0
                                            const next = (idx + delta + list.length) % list.length
                                            window.selectedWorkspaceId = list[next].id
                                            window.selectedSpaceFilter = list[next].id
                                            positionViewAtIndex(next, ListView.Contain)
                                        }

                                        Keys.onUpPressed: function(event) { stepWorkspace(-1); event.accepted = true }
                                        Keys.onDownPressed: function(event) { stepWorkspace(1); event.accepted = true }
                                        Keys.onReturnPressed: function(event) {
                                            if (window.selectedWorkspaceId > 0) backend.focusWorkspace(window.selectedWorkspaceId)
                                            event.accepted = true
                                        }
                                        Keys.onEnterPressed: function(event) {
                                            if (window.selectedWorkspaceId > 0) backend.focusWorkspace(window.selectedWorkspaceId)
                                            event.accepted = true
                                        }
                                        Keys.onPressed: function(event) {
                                            if (event.modifiers !== Qt.NoModifier || !window.workspaceSettings) return
                                            if (event.key === Qt.Key_1) { backend.setWorkspaceMode(window.workspaceSettings.id, "dwindle"); event.accepted = true }
                                            else if (event.key === Qt.Key_2) { backend.setWorkspaceMode(window.workspaceSettings.id, "scrolling"); event.accepted = true }
                                            else if (event.key === Qt.Key_3) { backend.setWorkspaceMode(window.workspaceSettings.id, "floating"); event.accepted = true }
                                        }

                                        section.property: "groupLabel"
                                        section.criteria: ViewSection.FullString
                                        section.delegate: Item {
                                            required property string section
                                            width: ListView.view ? ListView.view.width : workspacePicker.width
                                            height: 22

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 4
                                                anchors.rightMargin: 4
                                                spacing: 6

                                                RelayLabel {
                                                    text: section
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: window.subtleForeground
                                                }
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 1
                                                    color: window.hairline
                                                }
                                            }
                                        }

                                        delegate: Rectangle {
                                            id: wsItem
                                            required property var modelData
                                            readonly property bool selected: window.selectedSpaceFilter === modelData.id
                                            readonly property bool isActive: modelData.id === backend.activeWorkspace
                                            width: ListView.view ? ListView.view.width : workspacePicker.width
                                            height: 44
                                            radius: window.uiRadius
                                            color: selected
                                                ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
                                                : wsHover.hovered ? window.cardHoverFill : "transparent"
                                            border.width: selected ? 1 : 0
                                            border.color: Qt.alpha(theme.accentText, 0.55)
                                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 9
                                                anchors.rightMargin: 9
                                                spacing: 7

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 5

                                                        Rectangle {
                                                            visible: wsItem.isActive
                                                            implicitWidth: 6
                                                            implicitHeight: 6
                                                            radius: 3
                                                            color: theme.accentText
                                                        }
                                                        RelayLabel {
                                                            Layout.fillWidth: true
                                                            elide: Text.ElideRight
                                                            font.pixelSize: 12
                                                            font.weight: wsItem.selected || wsItem.isActive ? Font.DemiBold : Font.Medium
                                                            color: wsItem.selected ? theme.accentText : theme.foreground
                                                            text: wsItem.modelData.groupedByStation && (wsItem.modelData.monitor || "").length > 0
                                                                ? wsItem.modelData.monitor + " · #" + wsItem.modelData.id
                                                                : qsTr("Space %1").arg(
                                                                    (wsItem.modelData.displayNumber ?? 0) > 0
                                                                        ? wsItem.modelData.displayNumber
                                                                        : wsItem.modelData.name)
                                                        }
                                                    }

                                                    RelayLabel {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        font.pixelSize: 10
                                                        color: wsItem.modelData.mode === "floating" ? theme.accentText : window.subtleForeground
                                                        text: window.windowCountLabel(wsItem.modelData.windowCount ?? 0)
                                                            + " · " + window.modeLabel(wsItem.modelData.mode)
                                                    }
                                                }
                                            }

                                            TapHandler {
                                                onTapped: {
                                                    window.selectedWorkspaceId = wsItem.modelData.id
                                                    window.selectedSpaceFilter = wsItem.modelData.id
                                                    searchField.clear()
                                                    workspacePicker.forceActiveFocus()
                                                }
                                                onDoubleTapped: backend.focusWorkspace(wsItem.modelData.id)
                                            }
                                            HoverHandler { id: wsHover; cursorShape: Qt.PointingHandCursor }
                                        }
                                    }
                                }
                            }

                            // Right pane: Compact inline Space Controls + Frames list
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: window.cardSpacing

                                // Compact inline Space layout & floating bar (shown only when a specific space is selected)
                                Rectangle {
                                    objectName: "spaceControlsCard"
                                    Layout.fillWidth: true
                                    visible: window.selectedSpaceFilter > 0 && !!window.workspaceSettings && searchField.text.trim().length === 0
                                    implicitHeight: spaceBarCol.implicitHeight + 18
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: spaceBarCol
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1

                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    text: window.workspaceSettings ? window.workspaceLabel(window.workspaceSettings) : ""
                                                }
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    text: window.windowCountLabel(window.workspaceSettings?.windowCount ?? 0)
                                                        + (window.workspaceSettings?.id === backend.activeWorkspace
                                                           ? " · " + qsTr("Active") : "")
                                                }
                                            }

                                            ActionButton {
                                                visible: !!window.workspaceSettings && window.workspaceSettings.id !== backend.activeWorkspace
                                                ghost: true
                                                text: qsTr("Switch")
                                                buttonHeight: 28
                                                leftPadding: 10
                                                rightPadding: 10
                                                enabled: !backend.busy
                                                onClicked: backend.focusWorkspace(window.workspaceSettings.id)
                                            }

                                            SegmentedBar {
                                                compact: true
                                                implicitWidth: 218
                                                enabled: !backend.busy && !!window.workspaceSettings
                                                currentId: window.workspaceSettings ? (window.workspaceSettings.mode || "dwindle") : "dwindle"
                                                items: [
                                                    { key: "dwindle", label: qsTr("Tiling") },
                                                    { key: "scrolling", label: qsTr("Scrolling") },
                                                    { key: "floating", label: qsTr("Floating") }
                                                ]
                                                onPicked: function(value) {
                                                    if (window.workspaceSettings && value !== window.workspaceSettings.mode)
                                                        backend.setWorkspaceMode(window.workspaceSettings.id, value)
                                                }
                                            }
                                        }

                                        // Compact floating controls row (only when Floating mode is active)
                                        Rectangle {
                                            visible: window.workspaceSettings?.mode === "floating"
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: window.hairline
                                        }

                                        RowLayout {
                                            visible: window.workspaceSettings?.mode === "floating"
                                            Layout.fillWidth: true
                                            spacing: 12

                                            RowLayout {
                                                spacing: 6
                                                RelayLabel {
                                                    text: qsTr("Edge tile")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                }
                                                TogglePill {
                                                    onToggled: backend.edgeTileOnDrag = checked
                                                    Binding on checked { value: backend.edgeTileOnDrag }
                                                }
                                            }

                                            RowLayout {
                                                spacing: 6
                                                RelayLabel {
                                                    text: qsTr("Snap")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                }
                                                TogglePill {
                                                    onToggled: if (window.workspaceSettings) backend.setEdgeSnap(window.workspaceSettings.id, checked)
                                                    Binding on checked { value: window.workspaceSettings?.edgeSnap ?? false }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                RelayLabel {
                                                    text: qsTr("Gap")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                }
                                                Slider {
                                                    id: inlineGapSlider
                                                    Layout.fillWidth: true
                                                    implicitHeight: 22
                                                    from: 0
                                                    to: 32
                                                    stepSize: 1
                                                    onMoved: if (window.workspaceSettings) backend.setSnapGap(window.workspaceSettings.id, Math.round(value))
                                                    Binding on value {
                                                        when: !inlineGapSlider.pressed
                                                        value: window.workspaceSettings?.gap ?? 8
                                                    }
                                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                                    background: Rectangle {
                                                        x: inlineGapSlider.leftPadding
                                                        y: inlineGapSlider.topPadding + inlineGapSlider.availableHeight / 2 - height / 2
                                                        width: inlineGapSlider.availableWidth
                                                        height: 4
                                                        radius: 2
                                                        color: Qt.alpha(theme.foreground, 0.16)
                                                        Rectangle {
                                                            width: inlineGapSlider.visualPosition * parent.width
                                                            height: parent.height
                                                            radius: 2
                                                            color: theme.accentText
                                                        }
                                                    }
                                                    handle: Rectangle {
                                                        x: inlineGapSlider.leftPadding + inlineGapSlider.visualPosition * (inlineGapSlider.availableWidth - width)
                                                        y: inlineGapSlider.topPadding + inlineGapSlider.availableHeight / 2 - height / 2
                                                        width: 13
                                                        height: 13
                                                        radius: 6.5
                                                        color: theme.accentText
                                                        border.width: 2
                                                        border.color: theme.background
                                                        scale: inlineGapSlider.pressed ? 1.15 : 1.0
                                                        Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                                    }
                                                }
                                                RelayLabel {
                                                    text: qsTr("%1 px").arg(window.workspaceSettings?.gap ?? 8)
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    Layout.preferredWidth: 34
                                                    horizontalAlignment: Text.AlignRight
                                                }
                                            }
                                        }
                                    }
                                }

                                // Open Frames & Spaces List
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        visible: results.count === 0 && backend.error.length === 0
                                        spacing: 8
                                        RelayLabel {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "◎"
                                            font.pixelSize: 24
                                            color: Qt.alpha(theme.accentText, 0.72)
                                        }
                                        RelayLabel {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: window.selectedSpaceFilter > 0 && searchField.text.trim().length === 0
                                                ? qsTr("No frames on this space")
                                                : qsTr("No matching spaces or frames")
                                            font.pixelSize: 13
                                            color: window.subtleForeground
                                        }
                                        ActionButton {
                                            Layout.alignment: Qt.AlignHCenter
                                            visible: window.selectedSpaceFilter > 0 && searchField.text.trim().length === 0
                                                && window.selectedSpaceFilter !== backend.activeWorkspace
                                            ghost: true
                                            text: qsTr("Switch")
                                            onClicked: backend.focusWorkspace(window.selectedSpaceFilter)
                                        }
                                    }

                                    ListView {
                                        id: results
                                        objectName: "results"
                                        anchors.fill: parent
                                        model: window.visibleResults
                                        clip: true
                                        keyNavigationEnabled: false
                                        spacing: window.listSpacing
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                        delegate: Column {
                                            id: rowWrap
                                            required property var modelData
                                            required property int index
                                            readonly property bool selected: ListView.isCurrentItem
                                            readonly property bool workspace: modelData.address.length === 0
                                            readonly property string wsName: modelData.workspaceName || ""
                                            readonly property bool isSpecial: !workspace && ((modelData.workspace ?? 0) <= 0 || wsName.indexOf("special:") === 0)
                                            readonly property string specialName: wsName.indexOf("special:") === 0 ? wsName.slice(8) : ""
                                            readonly property bool isMinimized: isSpecial && specialName === "minimized"
                                            readonly property bool showSection: {
                                                if (window.cycling || searchField.text.trim().length === 0)
                                                    return false
                                                if (index === 0)
                                                    return true
                                                const prev = index > 0 && index - 1 < window.visibleResults.length
                                                    ? window.visibleResults[index - 1] : null
                                                return !prev || workspace !== (prev.address.length === 0)
                                            }
                                            readonly property int sectionCount: workspace ? window.visibleWorkspaceCount : window.visibleFrameCount
                                            readonly property bool snappable: !workspace && !isSpecial
                                                && (modelData.floating || !!window.floatingWorkspaceIds[modelData.workspace])
                                            readonly property string iconUrl: workspace ? "" : window.appIconUrl(modelData.app, modelData.title)
                                            width: Math.max(0, (ListView.view ? ListView.view.width : results.width) - 6)
                                            spacing: 4

                                            // Section header separating open Frames from Workspaces (spaces)
                                            RowLayout {
                                                visible: rowWrap.showSection
                                                width: parent.width
                                                height: rowWrap.index > 0 ? 24 : 16
                                                spacing: 8

                                                RelayLabel {
                                                    Layout.alignment: Qt.AlignBottom
                                                    text: rowWrap.workspace ? qsTr("Spaces") : qsTr("Frames")
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    font.letterSpacing: 0.7
                                                    color: rowWrap.workspace ? Qt.alpha(theme.accentText, 0.9) : window.subtleForeground
                                                }

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignBottom
                                                    Layout.bottomMargin: 5
                                                    implicitHeight: 1
                                                    color: rowWrap.workspace ? Qt.alpha(theme.accent, 0.22) : window.hairline
                                                }

                                                RelayLabel {
                                                    Layout.alignment: Qt.AlignBottom
                                                    text: String(rowWrap.sectionCount)
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: rowWrap.workspace ? Qt.alpha(theme.accentText, 0.82) : Qt.alpha(theme.foreground, 0.56)
                                                }
                                            }

                                            Rectangle {
                                                id: row
                                                objectName: rowWrap.workspace ? ("workspaceResult_" + rowWrap.modelData.workspace)
                                                                              : ("frameResult_" + rowWrap.index)
                                                width: parent.width
                                                height: rowWrap.workspace ? Math.max(window.resultRowHeight, 44) : window.resultRowHeight
                                                radius: window.uiRadius
                                                opacity: rowWrap.isMinimized && !rowWrap.selected ? 0.78 : 1.0
                                                color: rowWrap.selected
                                                    ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.20)
                                                    : rowHover.hovered ? window.cardHoverFill
                                                    : rowWrap.workspace ? Qt.alpha(theme.background, theme.light ? 0.46 : 0.34)
                                                    : window.cardFill
                                                border.width: 1
                                                border.color: rowWrap.selected
                                                    ? Qt.alpha(theme.accentText, 0.65)
                                                    : rowHover.hovered ? window.cardBorder
                                                    : rowWrap.workspace ? Qt.alpha(theme.accent, 0.24)
                                                    : "transparent"
                                                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                                Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                                // Left accent indicator pill on selected row
                                                Rectangle {
                                                    visible: rowWrap.selected
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.leftMargin: 4
                                                    width: 3
                                                    height: parent.height - 18
                                                    radius: 1.5
                                                    color: theme.accentText
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 13
                                                    anchors.rightMargin: 12
                                                    spacing: 11

                                                    // Real app icon (when available) or distinct Space/Dropdown/Frame emblem
                                                    Item {
                                                        implicitWidth: 30
                                                        implicitHeight: 30
                                                        readonly property bool isScratchTerm: !rowWrap.workspace && window.isScratchTerminal(rowWrap.modelData)

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            visible: parent.isScratchTerm
                                                            radius: window.uiRadius
                                                            clip: true
                                                            color: Qt.alpha(theme.background, theme.light ? 0.82 : 0.72)
                                                            border.width: 1
                                                            border.color: rowWrap.selected
                                                                ? Qt.alpha(theme.accentText, 0.72)
                                                                : Qt.alpha(theme.foreground, 0.24)

                                                            Canvas {
                                                                anchors.fill: parent
                                                                readonly property bool sel: rowWrap.selected
                                                                readonly property color acc: theme.accent
                                                                readonly property color accText: theme.accentText
                                                                readonly property color fg: theme.foreground
                                                                onSelChanged: requestPaint()
                                                                onAccChanged: requestPaint()
                                                                onAccTextChanged: requestPaint()
                                                                onFgChanged: requestPaint()
                                                                Component.onCompleted: requestPaint()
                                                                onPaint: {
                                                                    const ctx = getContext("2d")
                                                                    ctx.clearRect(0, 0, width, height)
                                                                    ctx.fillStyle = Qt.alpha(acc, sel ? 0.42 : 0.28)
                                                                    ctx.fillRect(0, 0, width, 5)
                                                                    ctx.fillStyle = Qt.alpha(acc, sel ? 0.22 : 0.14)
                                                                    ctx.fillRect(3, 5, width - 6, 16)
                                                                    ctx.strokeStyle = sel ? accText : fg
                                                                    ctx.lineWidth = 1.4
                                                                    ctx.lineCap = "round"
                                                                    ctx.lineJoin = "round"
                                                                    ctx.beginPath()
                                                                    ctx.moveTo(8, 10)
                                                                    ctx.lineTo(12, 13)
                                                                    ctx.lineTo(8, 16)
                                                                    ctx.stroke()
                                                                    ctx.beginPath()
                                                                    ctx.moveTo(14.5, 16)
                                                                    ctx.lineTo(20.5, 16)
                                                                    ctx.stroke()
                                                                    ctx.strokeStyle = accText
                                                                    ctx.beginPath()
                                                                    ctx.moveTo(width * 0.5 - 3.5, 23.5)
                                                                    ctx.lineTo(width * 0.5, 26.5)
                                                                    ctx.lineTo(width * 0.5 + 3.5, 23.5)
                                                                    ctx.stroke()
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            visible: !parent.isScratchTerm && rowAppIcon.status !== Image.Ready
                                                            radius: rowWrap.workspace ? 15 : window.uiRadius
                                                            color: rowWrap.selected
                                                                ? Qt.alpha(theme.accent, 0.24)
                                                                : rowWrap.workspace ? Qt.alpha(theme.accent, theme.light ? 0.12 : 0.15)
                                                                : Qt.alpha(theme.foreground, 0.08)
                                                            border.width: 1
                                                            border.color: rowWrap.selected
                                                                ? Qt.alpha(theme.accentText, 0.50)
                                                                : rowWrap.workspace ? Qt.alpha(theme.accent, 0.38)
                                                                : Qt.alpha(theme.foreground, 0.09)

                                                            RelayLabel {
                                                                anchors.centerIn: parent
                                                                text: rowWrap.workspace ? "▦"
                                                                    : rowWrap.isSpecial ? "◌"
                                                                    : rowWrap.modelData.floating ? "❐" : "▣"
                                                                color: rowWrap.selected || rowWrap.workspace
                                                                    ? theme.accentText
                                                                    : rowWrap.isSpecial ? window.subtleForeground : Qt.alpha(theme.foreground, 0.82)
                                                                font.pixelSize: 15
                                                            }
                                                        }

                                                        Image {
                                                            id: rowAppIcon
                                                            anchors.centerIn: parent
                                                            width: 26
                                                            height: 26
                                                            sourceSize: Qt.size(52, 52)
                                                            source: parent.isScratchTerm ? "" : rowWrap.iconUrl
                                                            fillMode: Image.PreserveAspectFit
                                                            smooth: true
                                                            mipmap: true
                                                            visible: !parent.isScratchTerm && status === Image.Ready
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1
                                                        RelayLabel {
                                                            objectName: rowWrap.workspace ? ("workspaceTitle_" + rowWrap.modelData.workspace)
                                                                                          : ("frameTitle_" + rowWrap.index)
                                                            Layout.fillWidth: true
                                                            font.pixelSize: 13
                                                            font.weight: rowWrap.selected || rowWrap.workspace ? Font.DemiBold : Font.Medium
                                                            text: {
                                                                if (rowWrap.workspace && rowWrap.modelData.title === String(rowWrap.modelData.workspace)) {
                                                                    if ((rowWrap.modelData.station ?? 0) > 0)
                                                                        return qsTr("Station %1 · %2").arg(rowWrap.modelData.station).arg(rowWrap.modelData.monitor)
                                                                    const num = (rowWrap.modelData.displayNumber ?? 0) > 0
                                                                        ? rowWrap.modelData.displayNumber : rowWrap.modelData.workspace
                                                                    return (rowWrap.modelData.monitor || "").length > 0
                                                                        ? qsTr("Space %1 · %2").arg(num).arg(rowWrap.modelData.monitor)
                                                                        : qsTr("Space %1").arg(num)
                                                                }
                                                                return rowWrap.modelData.title || rowWrap.modelData.app
                                                            }
                                                        }
                                                        RelayLabel {
                                                            objectName: rowWrap.workspace ? ("workspaceSubtitle_" + rowWrap.modelData.workspace)
                                                                                          : ("frameSubtitle_" + rowWrap.index)
                                                            Layout.fillWidth: true
                                                            visible: (rowWrap.workspace || backend.showAppSubtitle) && text.length > 0
                                                            text: {
                                                                if (rowWrap.workspace) {
                                                                    const countLabel = window.windowCountLabel(rowWrap.modelData.frameCount ?? 0)
                                                                    const modeText = window.modeLabel(rowWrap.modelData.workspaceMode || "dwindle")
                                                                    return qsTr("%1 · %2").arg(countLabel).arg(modeText)
                                                                }
                                                                const appName = rowWrap.modelData.app || ""
                                                                const stateLabel = rowWrap.isMinimized ? qsTr("Minimized")
                                                                    : rowWrap.isSpecial ? qsTr("Special (%1)").arg(rowWrap.specialName || "hidden")
                                                                    : rowWrap.modelData.floating ? qsTr("Floating") : qsTr("Tiled")
                                                                return appName.length > 0 ? qsTr("%1 · %2").arg(appName).arg(stateLabel) : stateLabel
                                                            }
                                                            color: rowWrap.workspace ? Qt.alpha(theme.foreground, 0.72) : window.subtleForeground
                                                            font.pixelSize: 11
                                                        }
                                                    }

                                                    // Quick Snap action on hover/selection for snappable frames
                                                    Rectangle {
                                                        visible: rowWrap.snappable && (rowWrap.selected || rowHover.hovered)
                                                        radius: height / 2
                                                        implicitWidth: rowSnapLabel.implicitWidth + 14
                                                        implicitHeight: 22
                                                        color: rowSnapHover.hovered
                                                            ? Qt.alpha(theme.accent, 0.28)
                                                            : Qt.alpha(theme.accent, 0.16)
                                                        border.width: 1
                                                        border.color: Qt.alpha(theme.accentText, 0.45)

                                                        RelayLabel {
                                                            id: rowSnapLabel
                                                            anchors.centerIn: parent
                                                            text: qsTr("Snap")
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: theme.accentText
                                                        }
                                                        TapHandler {
                                                            gesturePolicy: TapHandler.WithinBounds
                                                            onTapped: window.showSnapForAddress(rowWrap.modelData.address)
                                                        }
                                                        HoverHandler { id: rowSnapHover; cursorShape: Qt.PointingHandCursor }
                                                    }

                                                    // Location / Space pill (hidden when already filtered to that single space)
                                                    Rectangle {
                                                        visible: rowWrap.workspace || window.selectedSpaceFilter === 0 || searchField.text.trim().length > 0 || rowWrap.isSpecial
                                                        radius: height / 2
                                                        implicitWidth: wsBadge.implicitWidth + 14
                                                        implicitHeight: 22
                                                        color: rowWrap.selected
                                                            ? Qt.alpha(theme.accent, 0.22)
                                                            : rowWrap.workspace ? Qt.alpha(theme.accent, theme.light ? 0.12 : 0.14)
                                                            : Qt.alpha(theme.foreground, 0.07)
                                                        border.width: 1
                                                        border.color: rowWrap.selected
                                                            ? Qt.alpha(theme.accentText, 0.45)
                                                            : rowWrap.workspace ? Qt.alpha(theme.accent, 0.36)
                                                            : Qt.alpha(theme.foreground, 0.08)

                                                        RelayLabel {
                                                            id: wsBadge
                                                            objectName: rowWrap.workspace ? ("workspaceBadge_" + rowWrap.modelData.workspace)
                                                                                          : ("frameBadge_" + rowWrap.index)
                                                            anchors.centerIn: parent
                                                            text: {
                                                                if (rowWrap.isMinimized)
                                                                    return qsTr("Minimized")
                                                                if (rowWrap.isSpecial)
                                                                    return rowWrap.specialName.length > 0 ? rowWrap.specialName : qsTr("Special")
                                                                const tag = (rowWrap.modelData.station ?? 0) > 0
                                                                    ? "S" + rowWrap.modelData.station
                                                                    : "#" + ((rowWrap.modelData.displayNumber ?? 0) > 0
                                                                             ? rowWrap.modelData.displayNumber : rowWrap.modelData.workspace)
                                                                if (rowWrap.workspace)
                                                                    return qsTr("Space %1").arg(tag)
                                                                return (rowWrap.modelData.monitor || "").length > 0
                                                                    ? tag + " · " + rowWrap.modelData.monitor
                                                                    : tag
                                                            }
                                                            font.pixelSize: 11
                                                            font.weight: Font.DemiBold
                                                            color: rowWrap.selected || rowWrap.workspace ? theme.accentText : window.subtleForeground
                                                        }
                                                    }
                                                }
                                                TapHandler { onTapped: window.activateResult(rowWrap.index) }
                                                HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Page 1: Settings Studio (Shortcuts, Appearance, Behavior)
                ColumnLayout {
                    spacing: window.cardSpacing

                    SegmentedBar {
                        Layout.fillWidth: true
                        variant: "tabs"
                        currentId: ["shortcuts", "appearance", "behavior", "advanced"][window.settingsTab]
                        items: [
                            { key: "shortcuts", label: qsTr("Shortcuts"), objectName: "settingsTabShortcuts" },
                            { key: "appearance", label: qsTr("Appearance"), objectName: "settingsTabAppearance" },
                            { key: "behavior", label: qsTr("Behavior"), objectName: "settingsTabBehavior" },
                            { key: "advanced", label: qsTr("Advanced"), objectName: "settingsTabAdvanced" }
                        ]
                        onPicked: function(value) {
                            window.stopRecording()
                            backend.clearError()
                            window.confirmResetSettings = false
                            window.confirmRemoveOmagami = false
                            window.settingsTab = value === "shortcuts" ? 0
                                : value === "appearance" ? 1
                                : value === "behavior" ? 2 : 3
                            settingsFlick.contentY = 0
                        }
                    }

                    Flickable {
                        id: settingsFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: settingsStack.activeTabHeight + 4
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        Connections {
                            target: window
                            function onSettingsTabChanged() { settingsFlick.contentY = 0 }
                        }

                        StackLayout {
                            id: settingsStack
                            width: parent.width - 4
                            readonly property real activeTabHeight: {
                                const cur = currentIndex >= 0 && currentIndex < children.length ? children[currentIndex] : null
                                return cur ? cur.implicitHeight : 0
                            }
                            height: activeTabHeight
                            currentIndex: window.settingsTab
                            property int lastTab: 0
                            property real foldStart: 4.5
                            transform: Rotation {
                                id: settingsFoldRot
                                origin.x: settingsStack.width * 0.5
                                origin.y: Math.min(220, settingsStack.height * 0.35)
                                axis { x: 0; y: 1; z: 0 }
                                angle: 0
                            }
                            onCurrentIndexChanged: {
                                if (window.motion(1) > 0 && currentIndex !== lastTab) {
                                    const dir = currentIndex > lastTab ? 1 : -1
                                    foldStart = (window.rightToLeft ? -dir : dir) * 4.5
                                    settingsFoldAnim.restart()
                                    origamiEmblem.flap()
                                }
                                lastTab = currentIndex
                            }
                            ParallelAnimation {
                                id: settingsFoldAnim
                                NumberAnimation { target: settingsFoldRot; property: "angle"; from: settingsStack.foldStart; to: 0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                                NumberAnimation { target: settingsStack; property: "opacity"; from: window.motion(1) > 0 ? 0.76 : 1.0; to: 1.0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                            }

                            // Tab 0: Shortcuts (Record OR Type)
                            ColumnLayout {
                                spacing: 10

                                ShortcutEditorCard {
                                    id: mainShortcutEditor
                                    recorderId: "main"
                                    title: qsTr("Global shortcut")
                                    subtitle: qsTr("Open the frame switcher and cycle frames")
                                    currentValue: backend.shortcut
                                    defaultValue: "Super+Tab"
                                    placeholder: "Super+Tab"
                                    allowClear: false
                                    fieldObjectName: "shortcutField"
                                    recordButtonObjectName: "recordShortcutButton"
                                    recorderObjectName: "shortcutRecorder"
                                    onApplyRequested: function(text) { backend.saveShortcut(text) }
                                }

                                ShortcutEditorCard {
                                    id: searchShortcutEditor
                                    recorderId: "search"
                                    title: qsTr("Quick search shortcut")
                                    subtitle: qsTr("Optional shortcut to open all-space search directly")
                                    currentValue: backend.searchShortcut
                                    defaultValue: ""
                                    placeholder: qsTr("e.g. Super+Shift+Tab")
                                    allowClear: true
                                    fieldObjectName: "searchShortcutField"
                                    recordButtonObjectName: "recordSearchShortcutButton"
                                    recorderObjectName: "searchShortcutRecorder"
                                    onApplyRequested: function(text) { backend.saveSearchShortcut(text) }
                                }
                            }

                            // Tab 1: Appearance & Glass
                            ColumnLayout {
                                spacing: window.cardSpacing

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: glassCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: glassCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        SettingToggleRow {
                                            title: qsTr("Frosted glass")
                                            subtitle: qsTr("Applies live blur to Omagami, bar, launcher, and shell popups")
                                            checked: backend.glass
                                            onToggled: function(v) { backend.glass = v }
                                        }

                                        ColumnLayout {
                                            visible: backend.glass
                                            Layout.fillWidth: true
                                            spacing: window.cardSpacing

                                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                            SettingSliderRow {
                                                objectName: "blurOpacitySlider"
                                                title: qsTr("Opacity")
                                                valueText: qsTr("%1%").arg(backend.glassOpacity)
                                                from: 15
                                                to: 100
                                                stepSize: 1
                                                value: backend.glassOpacity
                                                sliderEnabled: backend.glass
                                                onMoved: function(v) { backend.glassOpacity = Math.round(v) }
                                            }

                                            SettingSliderRow {
                                                objectName: "blurStrengthSlider"
                                                title: qsTr("Blur")
                                                valueText: backend.blurStrength <= 0
                                                    ? qsTr("Off")
                                                    : qsTr("%1 px · %2×")
                                                        .arg(Math.max(1, Math.round(1 + backend.blurStrength * 0.19)))
                                                        .arg(Math.max(1, Math.min(5, Math.round(1 + backend.blurStrength * 0.04))))
                                                from: 0
                                                to: 100
                                                stepSize: 1
                                                value: backend.blurStrength
                                                sliderEnabled: backend.glass
                                                onMoved: function(v) { backend.blurStrength = Math.round(v) }
                                            }

                                            SettingSliderRow {
                                                objectName: "blurTintSlider"
                                                title: qsTr("Tinting")
                                                valueText: qsTr("%1%").arg(backend.accentTint)
                                                from: 0
                                                to: 50
                                                stepSize: 1
                                                value: backend.accentTint
                                                sliderEnabled: backend.glass
                                                onMoved: function(v) { backend.accentTint = Math.round(v) }
                                            }

                                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                            SettingSliderRow {
                                                objectName: "blurVibrancySlider"
                                                title: qsTr("Vibrancy")
                                                valueText: qsTr("%1%").arg(backend.blurVibrancy)
                                                from: 0
                                                to: 100
                                                stepSize: 1
                                                value: backend.blurVibrancy
                                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                                onMoved: function(v) { backend.blurVibrancy = Math.round(v) }
                                            }

                                            SettingSliderRow {
                                                objectName: "blurBrightnessSlider"
                                                title: qsTr("Brightness")
                                                valueText: qsTr("%1%").arg(backend.blurBrightness)
                                                from: 40
                                                to: 140
                                                stepSize: 1
                                                value: backend.blurBrightness
                                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                                onMoved: function(v) { backend.blurBrightness = Math.round(v) }
                                            }

                                            SettingSliderRow {
                                                objectName: "blurNoiseSlider"
                                                title: qsTr("Noise")
                                                valueText: qsTr("%1%").arg(backend.blurNoise)
                                                from: 0
                                                to: 10
                                                stepSize: 1
                                                value: backend.blurNoise
                                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                                onMoved: function(v) { backend.blurNoise = Math.round(v) }
                                            }

                                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                            SettingToggleRow {
                                                objectName: "glassTerminalsToggle"
                                                title: qsTr("Agent & terminals")
                                                subtitle: qsTr("Follow Omagami blur and glass settings on Agent and terminals")
                                                checked: backend.glassTerminals
                                                enabled: backend.glass && !backend.systemBlur
                                                onToggled: function(v) { backend.glassTerminals = v }
                                            }

                                            RowLayout {
                                                objectName: "glassWindowToggle"
                                                Layout.fillWidth: true
                                                spacing: 12
                                                enabled: backend.glass
                                                opacity: enabled ? 1.0 : 0.45

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    RowLayout {
                                                        spacing: 8
                                                        RelayLabel {
                                                            text: qsTr("Window glass shortcut")
                                                            font.pixelSize: 13
                                                            font.weight: Font.Medium
                                                        }
                                                        ChordPreview {
                                                            parts: ["Super", "Backspace"]
                                                            compact: true
                                                            accented: backend.glassWindowToggle
                                                        }
                                                    }
                                                    RelayLabel {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Toggle frosted glass per window with the default opacity keybind")
                                                        font.pixelSize: 11
                                                        color: window.subtleForeground
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }

                                                TogglePill {
                                                    onToggled: backend.glassWindowToggle = checked
                                                    Binding on checked {
                                                        value: backend.glassWindowToggle
                                                    }
                                                }
                                            }

                                            SettingToggleRow {
                                                objectName: "systemBlurToggle"
                                                title: qsTr("All apps")
                                                subtitle: qsTr("Apply translucency and live blur to all open app frames")
                                                checked: backend.systemBlur
                                                enabled: backend.glass
                                                onToggled: function(v) { backend.systemBlur = v }
                                            }

                                            ColumnLayout {
                                                id: appGlassList
                                                objectName: "appGlassList"
                                                visible: !backend.systemBlur
                                                Layout.fillWidth: true
                                                spacing: 6

                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    Layout.topMargin: 2
                                                    text: qsTr("Per-app glass (off by default)")
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: window.subtleForeground
                                                }

                                                Repeater {
                                                    model: backend.glassAppEntries
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        implicitHeight: appRowLayout.implicitHeight + 14
                                                        radius: window.controlRadius
                                                        color: modelData.enabled
                                                            ? Qt.alpha(theme.accent, theme.light ? 0.10 : 0.12)
                                                            : Qt.alpha(theme.foreground, theme.light ? 0.03 : 0.035)
                                                        border.width: 1
                                                        border.color: modelData.enabled
                                                            ? Qt.alpha(theme.accent, 0.35)
                                                            : window.hairline

                                                        RowLayout {
                                                            id: appRowLayout
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 10
                                                            anchors.topMargin: 7
                                                            anchors.bottomMargin: 7
                                                            spacing: 10

                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 1

                                                                RowLayout {
                                                                    spacing: 6
                                                                    RelayLabel {
                                                                        text: modelData.label
                                                                        font.pixelSize: 12
                                                                        font.weight: Font.Medium
                                                                    }
                                                                    Rectangle {
                                                                        visible: !!modelData.running
                                                                        radius: window.chipRadius
                                                                        color: Qt.alpha(window.successColor, 0.15)
                                                                        border.width: 1
                                                                        border.color: Qt.alpha(window.successColor, 0.40)
                                                                        implicitWidth: openBadgeText.implicitWidth + 8
                                                                        implicitHeight: 16
                                                                        RelayLabel {
                                                                            id: openBadgeText
                                                                            anchors.centerIn: parent
                                                                            text: qsTr("Open")
                                                                            font.pixelSize: 9
                                                                            font.weight: Font.DemiBold
                                                                            color: window.successColor
                                                                        }
                                                                    }
                                                                }
                                                                RelayLabel {
                                                                    Layout.fillWidth: true
                                                                    text: modelData.subtitle
                                                                    font.pixelSize: 11
                                                                    color: window.subtleForeground
                                                                }
                                                            }

                                                            ActionButton {
                                                                visible: !!modelData.removable
                                                                ghost: true
                                                                text: qsTr("Clear")
                                                                buttonHeight: 24
                                                                leftPadding: 8
                                                                rightPadding: 8
                                                                onClicked: backend.removeGlassApp(modelData.id)
                                                            }

                                                            TogglePill {
                                                                onToggled: backend.setAppGlassEnabled(modelData.id, checked)
                                                                Binding on checked {
                                                                    value: !!modelData.enabled
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.topMargin: 2
                                                    spacing: 8

                                                    TextField {
                                                        id: addGlassAppField
                                                        objectName: "addGlassAppField"
                                                        Layout.fillWidth: true
                                                        implicitHeight: 32
                                                        placeholderText: qsTr("Add app class (e.g. folio, obsidian)…")
                                                        font.pixelSize: 12
                                                        color: theme.foreground
                                                        placeholderTextColor: window.subtleForeground
                                                        selectByMouse: true
                                                        leftPadding: 10
                                                        rightPadding: 10
                                                        background: Rectangle {
                                                            radius: window.uiRadius
                                                            color: Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.07)
                                                            border.width: 1
                                                            border.color: addGlassAppField.activeFocus ? theme.accent : window.cardBorder
                                                        }
                                                        onAccepted: {
                                                            const value = text.trim()
                                                            if (value.length > 0) {
                                                                backend.addGlassApp(value)
                                                                text = ""
                                                            }
                                                        }
                                                    }

                                                    ActionButton {
                                                        text: qsTr("Add")
                                                        buttonHeight: 32
                                                        enabled: addGlassAppField.text.trim().length > 0
                                                        onClicked: {
                                                            backend.addGlassApp(addGlassAppField.text.trim())
                                                            addGlassAppField.text = ""
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: shapeCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: shapeCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Window shape")
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                }
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Rounding and outline for every window, Omagami and Super+Tab")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                            // Live preview of the current corner radius and border width.
                                            Rectangle {
                                                id: shapePreview
                                                objectName: "windowShapePreview"
                                                readonly property int previewRadius: backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                                                readonly property int previewBorder: backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                                                implicitWidth: 56
                                                implicitHeight: 38
                                                radius: Math.min(previewRadius, height / 2)
                                                color: Qt.alpha(theme.foreground, 0.08)
                                                border.width: Math.max(previewBorder, 1)
                                                border.color: previewBorder > 0 ? theme.accent : Qt.alpha(theme.foreground, 0.22)
                                                Behavior on radius { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                                                Rectangle {
                                                    x: 8; y: 8
                                                    width: parent.width * 0.45; height: 3; radius: 1.5
                                                    color: Qt.alpha(theme.foreground, 0.30)
                                                }
                                                Rectangle {
                                                    x: 8; y: 15
                                                    width: parent.width * 0.3; height: 3; radius: 1.5
                                                    color: Qt.alpha(theme.foreground, 0.18)
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                        SettingSliderRow {
                                            objectName: "cornerStrengthSlider"
                                            title: qsTr("Corner radius")
                                            followsTheme: backend.cornerStrength < 0
                                            valueText: {
                                                const v = backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                                                const shown = v <= 0 ? qsTr("Square") : qsTr("%1 px").arg(v)
                                                return followsTheme ? qsTr("Theme · %1").arg(shown) : shown
                                            }
                                            from: 0
                                            to: 24
                                            stepSize: 1
                                            value: backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                                            resettable: backend.cornerStrength >= 0
                                            onMoved: function(v) { backend.cornerStrength = Math.round(v) }
                                            onResetRequested: backend.cornerStrength = -1
                                        }

                                        SettingSliderRow {
                                            objectName: "borderStrengthSlider"
                                            title: qsTr("Border width")
                                            followsTheme: backend.borderStrength < 0
                                            valueText: {
                                                const v = backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                                                const shown = v <= 0 ? qsTr("None") : qsTr("%1 px").arg(v)
                                                return followsTheme ? qsTr("Theme · %1").arg(shown) : shown
                                            }
                                            from: 0
                                            to: 8
                                            stepSize: 1
                                            value: backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                                            resettable: backend.borderStrength >= 0
                                            onMoved: function(v) { backend.borderStrength = Math.round(v) }
                                            onResetRequested: backend.borderStrength = -1
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: layoutCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: layoutCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        RelayLabel {
                                            Layout.fillWidth: true
                                            text: qsTr("Layout density")
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                        }
                                        SegmentedBar {
                                            Layout.fillWidth: true
                                            compact: true
                                            currentId: backend.windowSize
                                            items: [
                                                { key: "compact", label: qsTr("Compact") },
                                                { key: "standard", label: qsTr("Standard") },
                                                { key: "spacious", label: qsTr("Spacious") }
                                            ]
                                            onPicked: function(value) { backend.windowSize = value }
                                        }

                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                        SettingToggleRow {
                                            title: qsTr("Smooth motion")
                                            subtitle: qsTr("Subtle animations for selection, hover, and popups")
                                            checked: backend.animations
                                            onToggled: function(v) { backend.animations = v }
                                        }

                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                        RelayLabel {
                                            Layout.fillWidth: true
                                            text: qsTr("Theme animations")
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                        }
                                        RelayLabel {
                                            Layout.fillWidth: true
                                            text: window.themeAnimationDescription(backend.themeAnimationMode)
                                            font.pixelSize: 11
                                            color: window.subtleForeground
                                            wrapMode: Text.WordWrap
                                        }
                                        SegmentedBar {
                                            Layout.fillWidth: true
                                            compact: true
                                            currentId: backend.themeAnimationMode
                                            items: [
                                                { key: "all", label: qsTr("Full") },
                                                { key: "boot-only", label: qsTr("Boot only") },
                                                { key: "off", label: qsTr("Paused") }
                                            ]
                                            onPicked: function(value) { backend.themeAnimationMode = value }
                                        }
                                    }
                                }
                            }

                            // Tab 2: Behavior
                            ColumnLayout {
                                spacing: window.cardSpacing

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: sortCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: sortCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        RelayLabel {
                                            Layout.fillWidth: true
                                            text: qsTr("Sort frames by")
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                        }
                                        SegmentedBar {
                                            Layout.fillWidth: true
                                            compact: true
                                            currentId: backend.sortOrder
                                            items: [
                                                { key: "recent", label: qsTr("Recent") },
                                                { key: "workspace", label: qsTr("Space") },
                                                { key: "title", label: qsTr("Name") }
                                            ]
                                            onPicked: function(value) { backend.sortOrder = value }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: togglesCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: togglesCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        SettingToggleRow {
                                            title: qsTr("Show spaces in search")
                                            subtitle: qsTr("Include space entries alongside open frames")
                                            checked: backend.showWorkspacesInSearch
                                            onToggled: function(v) { backend.showWorkspacesInSearch = v }
                                        }
                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                                        SettingToggleRow {
                                            title: qsTr("Show app subtitles")
                                            subtitle: qsTr("Display the application class beneath each frame title")
                                            checked: backend.showAppSubtitle
                                            onToggled: function(v) { backend.showAppSubtitle = v }
                                        }
                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                                        SettingToggleRow {
                                            title: qsTr("Show keyboard hints")
                                            subtitle: qsTr("Display the shortcut bar at the bottom of Omagami")
                                            checked: backend.showFooterHints
                                            onToggled: function(v) { backend.showFooterHints = v }
                                        }
                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                                        SettingToggleRow {
                                            title: qsTr("Auto-arrange companion frames")
                                            subtitle: qsTr("Place other floating frames into remaining snap zones")
                                            checked: backend.autoArrangeCompanions
                                            onToggled: function(v) { backend.autoArrangeCompanions = v }
                                        }
                                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                                        SettingToggleRow {
                                            title: qsTr("Edge-tile frames on drag")
                                            subtitle: qsTr("Push cursor to the left or right display edge to tile half")
                                            checked: backend.edgeTileOnDrag
                                            onToggled: function(v) { backend.edgeTileOnDrag = v }
                                        }
                                    }
                                }
                            }

                            // Tab 3: Advanced (Global kill switch & reset)
                            ColumnLayout {
                                spacing: window.cardSpacing

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: killSwitchCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: backend.enabled
                                        ? window.cardFill
                                        : Qt.alpha(window.dangerColor, theme.light ? 0.08 : 0.11)
                                    border.width: 1
                                    border.color: backend.enabled
                                        ? window.cardBorder
                                        : Qt.alpha(window.dangerColor, 0.42)

                                    ColumnLayout {
                                        id: killSwitchCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 3

                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Kill Omagami")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }

                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Disables Omagami across all workspaces and monitors — Super+Tab HUD, frosted glass, bar integration, snapping, and Hyprland hooks — restoring stock Omarchy until switched off.")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    wrapMode: Text.WordWrap
                                                }
                                            }

                                            TogglePill {
                                                id: globalEnableSwitch
                                                objectName: "globalEnableSwitch"
                                                danger: true
                                                onToggled: {
                                                    if (!checked)
                                                        window.confirmRemoveOmagami = false
                                                    backend.enabled = !checked
                                                }
                                                Binding on checked {
                                                    value: !backend.enabled
                                                }
                                            }
                                        }

                                        Rectangle {
                                            visible: !backend.enabled
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: Qt.alpha(window.dangerColor, 0.24)
                                        }

                                        RelayLabel {
                                            visible: !backend.enabled
                                            Layout.fillWidth: true
                                            text: qsTr("Omagami is killed on all workspaces. Switch off to restore your setup.")
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            color: window.dangerColor
                                            wrapMode: Text.WordWrap
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: backend.enabled ? window.hairline : Qt.alpha(window.dangerColor, 0.24)
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                opacity: backend.enabled ? 0.55 : 1.0
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Remove Omagami")
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                }
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: backend.enabled
                                                        ? qsTr("Turn on Kill Omagami first to enable removal.")
                                                        : qsTr("Uninstalls Omagami, its Hyprland hooks, bar plugins, and settings.")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    wrapMode: Text.WordWrap
                                                }
                                            }

                                            ActionButton {
                                                visible: !backend.enabled && window.confirmRemoveOmagami
                                                text: qsTr("Cancel")
                                                onClicked: window.confirmRemoveOmagami = false
                                            }
                                            ActionButton {
                                                objectName: "removeOmagamiButton"
                                                enabled: !backend.enabled
                                                text: (!backend.enabled && window.confirmRemoveOmagami)
                                                    ? qsTr("Confirm remove")
                                                    : qsTr("Remove Omagami")
                                                danger: true
                                                onClicked: {
                                                    if (!window.confirmRemoveOmagami) {
                                                        window.confirmRemoveOmagami = true
                                                        return
                                                    }
                                                    window.confirmRemoveOmagami = false
                                                    backend.removeOmagami()
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: resetCardCol.implicitHeight + window.cardPadding * 2
                                    radius: window.cardRadius
                                    color: window.cardFill
                                    border.width: 1
                                    border.color: window.cardBorder

                                    ColumnLayout {
                                        id: resetCardCol
                                        anchors.fill: parent
                                        anchors.margins: window.cardPadding
                                        spacing: window.cardSpacing

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Reset settings")
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                }
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Restore appearance, glass, and behavior preferences to defaults.")
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                    wrapMode: Text.WordWrap
                                                }
                                            }

                                            ActionButton {
                                                visible: window.confirmResetSettings
                                                text: qsTr("Cancel")
                                                onClicked: window.confirmResetSettings = false
                                            }
                                            ActionButton {
                                                objectName: "resetSettingsButton"
                                                text: window.confirmResetSettings
                                                    ? qsTr("Confirm reset")
                                                    : qsTr("Reset appearance & behavior")
                                                danger: true
                                                onClicked: {
                                                    if (!window.confirmResetSettings) {
                                                        window.confirmResetSettings = true
                                                        return
                                                    }
                                                    window.confirmResetSettings = false
        window.confirmRemoveOmagami = false
                                                    backend.resetSettings()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Page 2: Snap Layouts
                SnapLayouts { id: snapPage }

                // Page 3: Displays Management (matrix dot-grid canvas + display settings)
                ColumnLayout {
                    id: displaysPage
                    objectName: "displaysPage"
                    spacing: window.cardSpacing
                    focus: true

                    readonly property var selectedDraft: window.selectedDraftMonitor()
                    readonly property var selectedLive: window.selectedLiveMonitor()
                    readonly property bool selectedIsPrimary: !!selectedDraft && backend.primaryMonitor === selectedDraft.name
                    property real hoveredScale: 0
                    property int hoveredTransform: -1
                    readonly property var scalePresets: [1, 1.25, 1.5, 1.75, 2]
                    readonly property var activeScaleInfo: scaleDetails(selectedDraft, hoveredScale > 0 ? hoveredScale : 0)
                    readonly property int activeTransform: hoveredTransform >= 0
                        ? hoveredTransform
                        : (selectedDraft ? (((selectedDraft.transform || 0) % 4) + 4) % 4 : 0)
                    readonly property var activeRotationInfo: rotationDetails(selectedDraft, activeTransform)

                    Connections {
                        target: window
                        function onSelectedMonitorNameChanged() {
                            displaysPage.hoveredScale = 0
                            displaysPage.hoveredTransform = -1
                        }
                    }

                    function rotationDetails(mon, transformOverride) {
                        const t = (((transformOverride !== undefined ? transformOverride : (mon ? (mon.transform || 0) : 0)) % 4) + 4) % 4
                        const degrees = t * 90
                        const w = (mon && mon.width > 0) ? mon.width : 1920
                        const h = (mon && mon.height > 0) ? mon.height : 1080
                        const sc = Math.max(0.25, Number(mon ? mon.scale : 1) || 1)
                        let lw = Math.max(1, Math.round(w / sc))
                        let lh = Math.max(1, Math.round(h / sc))
                        if (t % 2 === 1) {
                            const tmp = lw; lw = lh; lh = tmp
                        }
                        const label = t === 0 ? qsTr("Landscape")
                            : t === 1 ? qsTr("Portrait")
                            : t === 2 ? qsTr("Landscape (flipped)")
                            : qsTr("Portrait (flipped)")
                        return {
                            transform: t,
                            degrees: degrees,
                            label: label,
                            logicalWidth: lw,
                            logicalHeight: lh
                        }
                    }

                    function nearestScalePresetIndex(sc) {
                        let bestIdx = 0
                        let bestDiff = 1e9
                        for (let i = 0; i < scalePresets.length; ++i) {
                            const diff = Math.abs(sc - scalePresets[i])
                            if (diff < bestDiff) {
                                bestDiff = diff
                                bestIdx = i
                            }
                        }
                        return bestIdx
                    }

                    function scaleTrackRatio(sc) {
                        const minSc = scalePresets[0]
                        const maxSc = scalePresets[scalePresets.length - 1]
                        return Math.max(0, Math.min(1, (sc - minSc) / (maxSc - minSc)))
                    }

                    function scaleDetails(mon, scaleOverride) {
                        const w = (mon && mon.width > 0) ? mon.width : 1920
                        const h = (mon && mon.height > 0) ? mon.height : 1080
                        const sc = Math.max(0.25, Number(scaleOverride > 0 ? scaleOverride : (mon ? mon.scale : 1)) || 1)
                        const pct = Math.round(sc * 100)
                        const rawW = w / sc
                        const rawH = h / sc
                        let lw = Math.max(1, Math.round(rawW))
                        let lh = Math.max(1, Math.round(rawH))
                        let natW = w
                        let natH = h
                        if (mon && ((mon.transform || 0) % 2 === 1)) {
                            const tmpL = lw; lw = lh; lh = tmpL
                            const tmpN = natW; natW = natH; natH = tmpN
                        }
                        const isNative = Math.abs(sc - 1.0) < 0.01
                        const isInteger = !isNative && Math.abs(sc - Math.round(sc)) < 0.01
                        const isExact = !isNative && !isInteger
                            && Math.abs(rawW - Math.round(rawW)) < 0.01
                            && Math.abs(rawH - Math.round(rawH)) < 0.01
                        let isPreset = false
                        for (let i = 0; i < scalePresets.length; ++i)
                            if (Math.abs(sc - scalePresets[i]) < 0.03)
                                isPreset = true
                        const scaleNum = Number(sc).toFixed(2).replace(/\.?0+$/, "")
                        const badge = !isPreset ? qsTr("Custom")
                            : isNative ? qsTr("Native")
                            : isInteger ? qsTr("Integer")
                            : isExact ? qsTr("Exact")
                            : qsTr("Fractional")
                        const crisp = isNative || isInteger || isExact
                        const hint = isNative ? qsTr("Native 1:1 pixels · Maximum desktop area")
                            : isInteger ? qsTr("Integer %1:1 scaling · Sharp HiDPI text").arg(Math.round(sc))
                            : isExact ? qsTr("Clean pixel division · Larger UI & crisp layout")
                            : qsTr("Fractional scaling · Larger UI, non-integer pixels")
                        const pw = mon ? (mon.physicalWidth || 0) : 0
                        const ph = mon ? (mon.physicalHeight || 0) : 0
                        let physicalInfo = qsTr("Native %1×%2").arg(natW).arg(natH)
                        let ppi = 0
                        if (pw > 0 && ph > 0) {
                            const diag = Math.hypot(pw, ph) / 25.4
                            if (diag > 1) {
                                const nativePpi = Math.hypot(w, h) / diag
                                ppi = Math.max(1, Math.round(nativePpi / sc))
                                const diagStr = (Math.round(diag * 10) / 10).toFixed(1).replace(/\.0$/, "")
                                physicalInfo = qsTr("Native %1×%2 · %3″ · %4 PPI").arg(natW).arg(natH).arg(diagStr).arg(ppi)
                            }
                        }
                        return {
                            scale: sc,
                            scaleNum: scaleNum,
                            percent: pct,
                            logicalWidth: lw,
                            logicalHeight: lh,
                            nativeWidth: natW,
                            nativeHeight: natH,
                            badge: badge,
                            crisp: crisp,
                            hint: hint,
                            physicalInfo: physicalInfo,
                            ppi: ppi,
                            isPreset: isPreset
                        }
                    }

                    // Display mode switcher (multi-display only)
                    RowLayout {
                        visible: window.draftMonitors.length > 1
                        Layout.fillWidth: true
                        spacing: 8

                        Item { Layout.fillWidth: true }

                        SegmentedBar {
                            Layout.preferredWidth: 230
                            compact: true
                            enabled: !backend.busy && !backend.previewActive
                            currentId: window.draftDisplayMode
                            items: [
                                { key: "extend", label: qsTr("Extend") },
                                { key: "mirror", label: qsTr("Mirror") },
                                { key: "single", label: qsTr("Single") }
                            ]
                            onPicked: function(value) { window.setDraftDisplayMode(value) }
                        }
                    }

                    // 12-second Keep / Revert safety confirmation banner
                    Rectangle {
                        Layout.fillWidth: true
                        visible: backend.previewActive
                        implicitHeight: previewBannerRow.implicitHeight + 14
                        radius: window.controlRadius
                        color: Qt.alpha(theme.accent, 0.16)
                        border.width: 1
                        border.color: Qt.alpha(theme.accent, 0.65)

                        RowLayout {
                            id: previewBannerRow
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 8

                            RelayLabel {
                                Layout.fillWidth: true
                                text: qsTr("Keep this display layout? Reverting in %1 s").arg(backend.previewSeconds)
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: theme.foreground
                            }

                            ActionButton {
                                text: qsTr("Revert")
                                danger: true
                                buttonHeight: 28
                                onClicked: {
                                    backend.revertMonitorLayout()
                                    window.syncDraftMonitors(true)
                                }
                            }

                            ActionButton {
                                text: qsTr("Keep")
                                primary: true
                                buttonHeight: 28
                                onClicked: {
                                    backend.keepMonitorLayout()
                                    window.draftDirty = false
                                }
                            }
                        }
                    }

                    // Interactive Display Arrangement Canvas with moving dotted matrix grid
                    Rectangle {
                        id: arrangementCanvas
                        objectName: "arrangementCanvas"
                        Layout.fillWidth: true
                        implicitHeight: window.isCompact ? 156 : window.isSpacious ? 210 : 186
                        radius: window.cardRadius
                        color: Qt.alpha(theme.background, theme.light ? 0.58 : 0.46)
                        border.width: 1
                        border.color: window.cardBorder
                        clip: true

                        property real gridPanX: 0
                        property real gridPanY: 0
                        property bool dragActive: false
                        property real dragFocusX: width * 0.5
                        property real dragFocusY: height * 0.5
                        property bool hasSnapGuideX: false
                        property real snapGuideX: 0
                        property bool hasSnapGuideY: false
                        property real snapGuideY: 0

                        Behavior on gridPanX {
                            enabled: backend.animations && !arrangementCanvas.dragActive
                            NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.InOutCubic }
                        }
                        Behavior on gridPanY {
                            enabled: backend.animations && !arrangementCanvas.dragActive
                            NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.InOutCubic }
                        }

                        readonly property var bounds: {
                            const list = window.draftMonitors
                            if (!list || list.length === 0)
                                return { minX: 0, minY: 0, spanX: 1920, spanY: 1080 }
                            let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9
                            for (let i = 0; i < list.length; ++i) {
                                const m = list[i]
                                const mx = m.x || 0
                                const my = m.y || 0
                                const mw = m.logicalWidth || 1920
                                const mh = m.logicalHeight || 1080
                                if (mx < minX) minX = mx
                                if (my < minY) minY = my
                                if (mx + mw > maxX) maxX = mx + mw
                                if (my + mh > maxY) maxY = my + mh
                            }
                            return {
                                minX: minX,
                                minY: minY,
                                spanX: Math.max(640, maxX - minX),
                                spanY: Math.max(360, maxY - minY)
                            }
                        }
                        readonly property real pad: 18
                        readonly property real availW: Math.max(100, width - pad * 2)
                        readonly property real availH: Math.max(60, height - pad * 2)
                        readonly property real mapScale: Math.min(availW / bounds.spanX, availH / bounds.spanY) * 0.84
                        readonly property real offsetX: (width - bounds.spanX * mapScale) / 2
                        readonly property real offsetY: (height - bounds.spanY * mapScale) / 2

                        // Coalesced static/interactive dotted matrix grid (zero idle CPU polling)
                        Timer {
                            id: gridRepaintCoalesce
                            interval: 16
                            repeat: false
                            onTriggered: matrixGrid.requestPaint()
                        }
                        function scheduleGridPaint() {
                            if (pages.currentIndex !== 3 || window.titlebarPopup)
                                return
                            if (!gridRepaintCoalesce.running)
                                gridRepaintCoalesce.start()
                        }
                        Connections {
                            target: pages
                            function onCurrentIndexChanged() {
                                if (pages.currentIndex === 3 && !window.titlebarPopup)
                                    arrangementCanvas.scheduleGridPaint()
                            }
                        }

                        onGridPanXChanged: scheduleGridPaint()
                        onGridPanYChanged: scheduleGridPaint()
                        onWidthChanged: scheduleGridPaint()
                        onHeightChanged: scheduleGridPaint()
                        onDragActiveChanged: scheduleGridPaint()
                        onHasSnapGuideXChanged: scheduleGridPaint()
                        onHasSnapGuideYChanged: scheduleGridPaint()
                        onSnapGuideXChanged: scheduleGridPaint()
                        onSnapGuideYChanged: scheduleGridPaint()
                        Connections {
                            target: theme
                            function onChanged() { arrangementCanvas.scheduleGridPaint() }
                        }

                        Canvas {
                            id: matrixGrid
                            anchors.fill: parent
                            renderStrategy: Canvas.Cooperative

                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                const step = 18
                                const ox = ((arrangementCanvas.gridDriftX + arrangementCanvas.gridPanX) % step + step) % step
                                const oy = ((arrangementCanvas.gridDriftY + arrangementCanvas.gridPanY) % step + step) % step
                                const fg = theme.foreground
                                const ac = theme.accent
                                const baseAlpha = theme.light ? 0.14 : 0.12
                                const cx = arrangementCanvas.dragFocusX
                                const cy = arrangementCanvas.dragFocusY
                                const dragging = arrangementCanvas.dragActive

                                for (let gx = ox; gx < width; gx += step) {
                                    for (let gy = oy; gy < height; gy += step) {
                                        // Fade softly near edges for spatial depth
                                        const edgeX = Math.min(gx, width - gx) / 28
                                        const edgeY = Math.min(gy, height - gy) / 22
                                        const edgeFade = Math.max(0.15, Math.min(1.0, Math.min(edgeX, edgeY)))
                                        let r = 1.15
                                        let col = Qt.rgba(fg.r, fg.g, fg.b, baseAlpha * edgeFade)
                                        if (dragging) {
                                            const dist = Math.hypot(gx - cx, gy - cy)
                                            if (dist < 110) {
                                                const boost = (1.0 - dist / 110)
                                                r = 1.15 + boost * 0.75
                                                col = Qt.rgba(ac.r, ac.g, ac.b, (baseAlpha + 0.24 * boost) * edgeFade)
                                            }
                                        }
                                        ctx.fillStyle = col
                                        ctx.beginPath()
                                        ctx.arc(gx, gy, r, 0, Math.PI * 2)
                                        ctx.fill()
                                    }
                                }

                                // Subtle hairline guides only when gentle snap engages
                                if (dragging && (arrangementCanvas.hasSnapGuideX || arrangementCanvas.hasSnapGuideY)) {
                                    ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.42)
                                    ctx.lineWidth = 1
                                    ctx.beginPath()
                                    if (arrangementCanvas.hasSnapGuideX) {
                                        const sx = Math.round(arrangementCanvas.snapGuideX) + 0.5
                                        ctx.moveTo(sx, 8)
                                        ctx.lineTo(sx, height - 8)
                                    }
                                    if (arrangementCanvas.hasSnapGuideY) {
                                        const sy = Math.round(arrangementCanvas.snapGuideY) + 0.5
                                        ctx.moveTo(8, sy)
                                        ctx.lineTo(width - 8, sy)
                                    }
                                    ctx.stroke()
                                }
                            }
                        }

                        RelayLabel {
                            anchors.centerIn: parent
                            visible: window.draftMonitors.length === 0
                            text: qsTr("No displays detected")
                            font.pixelSize: 12
                            color: window.subtleForeground
                        }

                        Repeater {
                            model: window.draftMonitors
                            delegate: Rectangle {
                                id: monTile
                                required property var modelData
                                required property int index
                                readonly property bool selected: window.selectedMonitorName === modelData.name
                                readonly property bool isDisabled: modelData.disabled === true
                                readonly property bool isMirrored: (modelData.mirrorOf || "").length > 0
                                readonly property bool isPrimary: backend.primaryMonitor === modelData.name
                                readonly property real baseX: arrangementCanvas.offsetX + ((modelData.x || 0) - arrangementCanvas.bounds.minX) * arrangementCanvas.mapScale
                                readonly property real baseY: arrangementCanvas.offsetY + ((modelData.y || 0) - arrangementCanvas.bounds.minY) * arrangementCanvas.mapScale
                                property real dragOffsetX: 0
                                property real dragOffsetY: 0
                                property bool isDragging: false
                                property int previewX: modelData.x || 0
                                property int previewY: modelData.y || 0

                                x: baseX + dragOffsetX
                                y: baseY + dragOffsetY
                                width: Math.max(24, (modelData.logicalWidth || 1920) * arrangementCanvas.mapScale)
                                height: Math.max(20, (modelData.logicalHeight || 1080) * arrangementCanvas.mapScale)
                                radius: Math.min(8, window.controlRadius)
                                z: isDragging ? 4 : selected ? 2 : 1
                                opacity: isDisabled ? 0.42 : 1.0
                                color: selected
                                    ? Qt.alpha(theme.accent, theme.light ? 0.20 : 0.24)
                                    : Qt.alpha(theme.background, tileHover.hovered ? 0.72 : 0.62)
                                border.width: selected ? 1.8 : 1
                                border.color: selected ? theme.accent : Qt.alpha(theme.foreground, tileHover.hovered ? 0.34 : 0.20)
                                Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro) } }

                                HoverHandler {
                                    id: tileHover
                                    cursorShape: Qt.OpenHandCursor
                                }

                                // Tiny star indicator on the default monitor
                                RelayLabel {
                                    visible: monTile.isPrimary && !monTile.isDisabled
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: 4
                                    anchors.rightMargin: 6
                                    text: "★"
                                    font.pixelSize: 10
                                    color: theme.accentText
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    spacing: 1

                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 4
                                        Rectangle {
                                            visible: modelData.focused === true && !monTile.isDisabled
                                            implicitWidth: 6
                                            implicitHeight: 6
                                            radius: 3
                                            color: theme.accent
                                        }
                                        RelayLabel {
                                            text: modelData.name
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: monTile.selected ? theme.accentText : theme.foreground
                                        }
                                    }
                                    RelayLabel {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: monTile.isDragging
                                            ? (monTile.previewX + ", " + monTile.previewY)
                                            : monTile.isDisabled ? qsTr("Off")
                                            : monTile.isMirrored ? qsTr("Mirror")
                                            : qsTr("%1×%2").arg(modelData.width).arg(modelData.height)
                                        font.pixelSize: 10
                                        color: window.subtleForeground
                                    }
                                    RelayLabel {
                                        visible: !monTile.isDisabled && !monTile.isDragging && monTile.height >= 52
                                        Layout.alignment: Qt.AlignHCenter
                                        text: qsTr("%1 Hz · %2×").arg(Math.round(modelData.refreshRate || 60)).arg(Number(modelData.scale || 1).toFixed(2).replace(/\.?0+$/, ""))
                                        font.pixelSize: 9
                                        color: window.subtleForeground
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !backend.previewActive
                                    property real pressCanvasX: 0
                                    property real pressCanvasY: 0
                                    property bool dragged: false
                                    onPressed: function(mouse) {
                                        window.selectedMonitorName = monTile.modelData.name
                                        const pt = monTile.mapToItem(arrangementCanvas, mouse.x, mouse.y)
                                        pressCanvasX = pt.x
                                        pressCanvasY = pt.y
                                        dragged = false
                                        cursorShape = Qt.ClosedHandCursor
                                    }
                                    onPositionChanged: function(mouse) {
                                        const pt = monTile.mapToItem(arrangementCanvas, mouse.x, mouse.y)
                                        const rawOffsetX = pt.x - pressCanvasX
                                        const rawOffsetY = pt.y - pressCanvasY
                                        if (!dragged && Math.abs(rawOffsetX) + Math.abs(rawOffsetY) < 4)
                                            return
                                        dragged = true
                                        monTile.isDragging = true
                                        arrangementCanvas.dragActive = true

                                        const sc = arrangementCanvas.mapScale
                                        if (sc <= 0)
                                            return
                                        let nextX = Math.round((monTile.modelData.x || 0) + rawOffsetX / sc)
                                        let nextY = Math.round((monTile.modelData.y || 0) + rawOffsetY / sc)
                                        const mw = monTile.modelData.logicalWidth || 1920
                                        const mh = monTile.modelData.logicalHeight || 1080
                                        const gentleSnap = 20
                                        let guideX = false, gxVal = 0
                                        let guideY = false, gyVal = 0

                                        for (let i = 0; i < window.draftMonitors.length; ++i) {
                                            const other = window.draftMonitors[i]
                                            if (other.name === monTile.modelData.name || other.disabled)
                                                continue
                                            const ox = other.x || 0
                                            const oy = other.y || 0
                                            const ow = other.logicalWidth || 1920
                                            const oh = other.logicalHeight || 1080
                                            if (Math.abs(nextX - (ox + ow)) <= gentleSnap) { nextX = ox + ow; guideX = true; gxVal = ox + ow }
                                            else if (Math.abs((nextX + mw) - ox) <= gentleSnap) { nextX = ox - mw; guideX = true; gxVal = ox }
                                            else if (Math.abs(nextX - ox) <= gentleSnap) { nextX = ox; guideX = true; gxVal = ox }

                                            const centerY = Math.round(oy + (oh - mh) / 2)
                                            if (Math.abs(nextY - oy) <= gentleSnap) { nextY = oy; guideY = true; gyVal = oy }
                                            else if (Math.abs(nextY - centerY) <= gentleSnap) { nextY = centerY; guideY = true; gyVal = oy + oh / 2 }
                                            else if (Math.abs((nextY + mh) - (oy + oh)) <= gentleSnap) { nextY = oy + oh - mh; guideY = true; gyVal = oy + oh }
                                            else if (Math.abs(nextY - (oy + oh)) <= gentleSnap) { nextY = oy + oh; guideY = true; gyVal = oy + oh }
                                            else if (Math.abs((nextY + mh) - oy) <= gentleSnap) { nextY = oy - mh; guideY = true; gyVal = oy }
                                        }

                                        monTile.previewX = nextX
                                        monTile.previewY = nextY
                                        monTile.dragOffsetX = (nextX - (monTile.modelData.x || 0)) * sc
                                        monTile.dragOffsetY = (nextY - (monTile.modelData.y || 0)) * sc

                                        // Subtle matrix-space parallax shift following drag motion
                                        arrangementCanvas.gridPanX = -rawOffsetX * 0.22
                                        arrangementCanvas.gridPanY = -rawOffsetY * 0.22
                                        arrangementCanvas.dragFocusX = monTile.x + monTile.width * 0.5
                                        arrangementCanvas.dragFocusY = monTile.y + monTile.height * 0.5
                                        arrangementCanvas.hasSnapGuideX = guideX
                                        arrangementCanvas.snapGuideX = arrangementCanvas.offsetX + (gxVal - arrangementCanvas.bounds.minX) * sc
                                        arrangementCanvas.hasSnapGuideY = guideY
                                        arrangementCanvas.snapGuideY = arrangementCanvas.offsetY + (gyVal - arrangementCanvas.bounds.minY) * sc
                                    }
                                    function resetDragState() {
                                        cursorShape = Qt.OpenHandCursor
                                        monTile.isDragging = false
                                        monTile.dragOffsetX = 0
                                        monTile.dragOffsetY = 0
                                        arrangementCanvas.dragActive = false
                                        arrangementCanvas.hasSnapGuideX = false
                                        arrangementCanvas.hasSnapGuideY = false
                                        arrangementCanvas.gridPanX = 0
                                        arrangementCanvas.gridPanY = 0
                                    }
                                    onCanceled: resetDragState()
                                    Component.onDestruction: if (monTile.isDragging) resetDragState()
                                    onReleased: {
                                        cursorShape = Qt.OpenHandCursor
                                        monTile.isDragging = false
                                        arrangementCanvas.dragActive = false
                                        arrangementCanvas.hasSnapGuideX = false
                                        arrangementCanvas.hasSnapGuideY = false
                                        arrangementCanvas.gridPanX = 0
                                        arrangementCanvas.gridPanY = 0
                                        if (!dragged || arrangementCanvas.mapScale <= 0) {
                                            monTile.dragOffsetX = 0
                                            monTile.dragOffsetY = 0
                                            return
                                        }
                                        const nextX = monTile.previewX
                                        const nextY = monTile.previewY
                                        monTile.dragOffsetX = 0
                                        monTile.dragOffsetY = 0
                                        window.draftMonitors = backend.snapMonitorDrop(window.draftMonitors, monTile.modelData.name, nextX, nextY, 20)
                                        window.draftDirty = true
                                    }
                                }
                            }
                        }
                    }

                    // Selected Display settings
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: displayTabCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: displayTabCol
                                width: parent.width
                                spacing: window.cardSpacing

                                SettingsCard {
                                    visible: !!displaysPage.selectedDraft

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            RowLayout {
                                                spacing: 6
                                                RelayLabel {
                                                    text: displaysPage.selectedDraft ? displaysPage.selectedDraft.name : ""
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }
                                                Rectangle {
                                                    visible: displaysPage.selectedIsPrimary
                                                    radius: 4
                                                    color: Qt.alpha(theme.accent, 0.18)
                                                    border.width: 1
                                                    border.color: Qt.alpha(theme.accent, 0.55)
                                                    implicitHeight: 19
                                                    implicitWidth: primaryTag.implicitWidth + 10
                                                    RelayLabel {
                                                        id: primaryTag
                                                        anchors.centerIn: parent
                                                        text: "★ " + qsTr("Default")
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                        color: theme.accentText
                                                    }
                                                }
                                            }
                                            RelayLabel {
                                                Layout.fillWidth: true
                                                text: displaysPage.selectedDraft
                                                    ? ((displaysPage.selectedDraft.model || displaysPage.selectedDraft.description || "")
                                                       + " · " + (displaysPage.selectedDraft.x || 0) + ", " + (displaysPage.selectedDraft.y || 0))
                                                    : ""
                                                font.pixelSize: 11
                                                color: window.subtleForeground
                                            }
                                        }

                                        ActionButton {
                                            visible: !displaysPage.selectedIsPrimary && window.draftMonitors.length > 1
                                            text: qsTr("Set default")
                                            buttonHeight: 28
                                            enabled: !backend.previewActive && !backend.busy && !!displaysPage.selectedLive && !displaysPage.selectedLive.disabled
                                            onClicked: backend.setPrimaryMonitor(displaysPage.selectedLive.name)
                                        }

                                        ActionButton {
                                            text: qsTr("Focus")
                                            buttonHeight: 28
                                            enabled: !backend.previewActive && !backend.busy && !!displaysPage.selectedLive && !displaysPage.selectedLive.disabled
                                            onClicked: backend.focusMonitor(displaysPage.selectedLive.name)
                                        }

                                        TogglePill {
                                            id: monitorEnableToggle
                                            readonly property bool isLastEnabled: !!displaysPage.selectedDraft
                                                && !displaysPage.selectedDraft.disabled
                                                && window.draftMonitors.filter(m => m.name !== displaysPage.selectedDraft.name && !m.disabled).length === 0
                                            visible: window.draftMonitors.length > 1
                                            enabled: !backend.previewActive && !isLastEnabled
                                            onToggled: {
                                                if (!displaysPage.selectedDraft)
                                                    return
                                                window.updateDraftMonitor(displaysPage.selectedDraft.name, { disabled: !checked, mirrorOf: "" })
                                            }
                                            Binding on checked {
                                                value: displaysPage.selectedDraft ? !displaysPage.selectedDraft.disabled : true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                     // Resolution & Refresh rate
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        enabled: !!displaysPage.selectedDraft && !displaysPage.selectedDraft.disabled && !backend.previewActive
                                        opacity: enabled ? 1.0 : 0.45

                                        RelayLabel {
                                            text: qsTr("Resolution & refresh")
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                        Item { Layout.fillWidth: true }
                                        ComboBox {
                                            id: modeCombo
                                            implicitWidth: 236
                                            implicitHeight: 30
                                            model: displaysPage.selectedDraft ? (displaysPage.selectedDraft.availableModes || []) : []
                                            Binding on currentIndex {
                                                value: {
                                                    if (!displaysPage.selectedDraft) return -1
                                                    const list = displaysPage.selectedDraft.availableModes || []
                                                    return list.indexOf(displaysPage.selectedDraft.currentMode)
                                                }
                                            }
                                            onActivated: function(idx) {
                                                if (!displaysPage.selectedDraft || idx < 0)
                                                    return
                                                const list = displaysPage.selectedDraft.availableModes || []
                                                if (idx < list.length)
                                                    window.updateDraftMonitor(displaysPage.selectedDraft.name, { currentMode: list[idx] })
                                            }
                                            contentItem: RelayLabel {
                                                leftPadding: 10
                                                rightPadding: modeCombo.indicator.width + 8
                                                text: modeCombo.displayText
                                                font.pixelSize: 12
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                radius: window.controlRadius
                                                color: Qt.alpha(theme.foreground, 0.06)
                                                border.width: 1
                                                border.color: modeCombo.activeFocus ? theme.accent : window.cardBorder
                                            }
                                        }
                                    }

                                    // Rich Scale selector with logical resolution, percentage, pixel-division quality & effective PPI
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 5
                                        enabled: !!displaysPage.selectedDraft && !displaysPage.selectedDraft.disabled && !backend.previewActive
                                        opacity: enabled ? 1.0 : 0.45

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RelayLabel {
                                                text: qsTr("Scale")
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                            }

                                            Rectangle {
                                                id: scaleQualityPill
                                                objectName: "scaleQualityBadge"
                                                radius: 4
                                                color: displaysPage.activeScaleInfo.crisp
                                                    ? Qt.alpha(theme.accent, theme.light ? 0.14 : 0.18)
                                                    : Qt.alpha(theme.foreground, 0.08)
                                                border.width: 1
                                                border.color: displaysPage.activeScaleInfo.crisp
                                                    ? Qt.alpha(theme.accentText, 0.55)
                                                    : window.cardBorder
                                                implicitHeight: 18
                                                implicitWidth: scaleBadgeText.implicitWidth + 10

                                                RelayLabel {
                                                    id: scaleBadgeText
                                                    anchors.centerIn: parent
                                                    text: displaysPage.activeScaleInfo.badge
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: displaysPage.activeScaleInfo.crisp ? theme.accentText : window.subtleForeground
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            RelayLabel {
                                                id: scaleSummaryLabel
                                                objectName: "scaleSummaryLabel"
                                                text: qsTr("Looks like %1×%2 · %3%")
                                                    .arg(displaysPage.activeScaleInfo.logicalWidth)
                                                    .arg(displaysPage.activeScaleInfo.logicalHeight)
                                                    .arg(displaysPage.activeScaleInfo.percent)
                                                font.pixelSize: 11
                                                font.weight: displaysPage.hoveredScale > 0 ? Font.DemiBold : Font.Medium
                                                color: displaysPage.hoveredScale > 0 ? theme.accentText : window.subtleForeground
                                            }
                                        }

                                        // Interactive locked-detent Scale scrubber (drag, click, wheel, or arrow keys)
                                        Rectangle {
                                            id: scaleSelector
                                            objectName: "scaleSelector"
                                            Layout.fillWidth: true
                                            implicitHeight: window.isCompact ? 62 : 70
                                            radius: window.controlRadius
                                            color: Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.06)
                                            border.color: scaleTrackMouse.dragging || activeFocus ? theme.accent : window.cardBorder
                                            border.width: 1
                                            activeFocusOnTab: true
                                            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro) } }

                                            readonly property real trackPad: 54
                                            readonly property real railY: window.isCompact ? 19 : 22
                                            readonly property real railW: Math.max(1, width - trackPad * 2)
                                            readonly property real currentScale: displaysPage.selectedDraft ? Number(displaysPage.selectedDraft.scale || 1) : 1
                                            readonly property real lockedRatio: displaysPage.scaleTrackRatio(currentScale)
                                            readonly property real thumbRatio: scaleTrackMouse.dragging ? scaleTrackMouse.magneticRatio : lockedRatio
                                            readonly property real thumbCenterX: trackPad + thumbRatio * railW
                                            readonly property int hoverPresetIdx: displaysPage.hoveredScale > 0
                                                ? displaysPage.nearestScalePresetIndex(displaysPage.hoveredScale) : -1

                                            function commitScaleIndex(idx) {
                                                const clamped = Math.max(0, Math.min(displaysPage.scalePresets.length - 1, idx))
                                                const nextScale = displaysPage.scalePresets[clamped]
                                                if (displaysPage.selectedDraft && Math.abs(currentScale - nextScale) >= 0.005)
                                                    window.updateDraftMonitor(displaysPage.selectedDraft.name, { scale: nextScale })
                                            }

                                            function indexForX(px) {
                                                const t = Math.max(0, Math.min(1, (px - trackPad) / railW))
                                                return Math.round(t * (displaysPage.scalePresets.length - 1))
                                            }

                                            Keys.onLeftPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) - 1)
                                            Keys.onRightPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) + 1)

                                            // Base rail
                                            Rectangle {
                                                x: scaleSelector.trackPad
                                                y: scaleSelector.railY - height / 2
                                                width: scaleSelector.railW
                                                height: 5
                                                radius: 2.5
                                                color: Qt.alpha(theme.foreground, theme.light ? 0.16 : 0.18)
                                            }

                                            // Active accent fill rail
                                            Rectangle {
                                                x: scaleSelector.trackPad
                                                y: scaleSelector.railY - height / 2
                                                width: Math.max(0, scaleThumb.x + scaleThumb.width / 2 - scaleSelector.trackPad)
                                                height: 5
                                                radius: 2.5
                                                color: theme.accent
                                            }

                                            // Locked detent points + labels (scale%, logical resolution)
                                            Repeater {
                                                model: displaysPage.scalePresets
                                                delegate: Item {
                                                    id: detentItem
                                                    required property real modelData
                                                    required property int index
                                                    readonly property var info: displaysPage.scaleDetails(displaysPage.selectedDraft, modelData)
                                                    readonly property bool selected: !!displaysPage.selectedDraft
                                                        && Math.abs(scaleSelector.currentScale - modelData) < 0.03
                                                    readonly property bool hovered: scaleSelector.hoverPresetIdx === index
                                                    readonly property bool passed: scaleSelector.currentScale + 0.02 >= modelData
                                                    readonly property real centerX: scaleSelector.trackPad
                                                        + (index / (displaysPage.scalePresets.length - 1)) * scaleSelector.railW
                                                    objectName: "scaleOption_" + info.percent

                                                    x: centerX - width / 2
                                                    y: 0
                                                    width: Math.max(78, scaleSelector.railW / Math.max(1, displaysPage.scalePresets.length - 1))
                                                    height: scaleSelector.height

                                                    // Hover preview ghost ring on unlocked detent
                                                    Rectangle {
                                                        visible: detentItem.hovered && !detentItem.selected
                                                        x: parent.width / 2 - width / 2
                                                        y: scaleSelector.railY - height / 2
                                                        width: 22
                                                        height: 22
                                                        radius: 11
                                                        color: Qt.alpha(theme.accent, 0.16)
                                                        border.width: 1
                                                        border.color: Qt.alpha(theme.accent, 0.55)
                                                    }

                                                    // Locked detent dot on the rail
                                                    Rectangle {
                                                        x: parent.width / 2 - width / 2
                                                        y: scaleSelector.railY - height / 2
                                                        width: detentItem.selected ? 11 : 9
                                                        height: detentItem.selected ? 11 : 9
                                                        radius: width / 2
                                                        color: detentItem.passed || detentItem.hovered
                                                            ? theme.accent
                                                            : theme.background
                                                        border.width: 1.5
                                                        border.color: detentItem.passed || detentItem.hovered
                                                            ? theme.accent
                                                            : Qt.alpha(theme.foreground, 0.35)
                                                    }

                                                    // Detent label + logical resolution directly under the locked point
                                                    ColumnLayout {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        y: scaleSelector.railY + (window.isCompact ? 11 : 13)
                                                        spacing: 1

                                                        RelayLabel {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            text: qsTr("%1× · %2%").arg(detentItem.info.scaleNum).arg(detentItem.info.percent)
                                                            font.pixelSize: window.isCompact ? 10 : 11
                                                            font.weight: detentItem.selected || detentItem.hovered ? Font.DemiBold : Font.Medium
                                                            color: detentItem.selected || detentItem.hovered ? theme.accentText : theme.foreground
                                                        }
                                                        RelayLabel {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            text: qsTr("%1×%2").arg(detentItem.info.logicalWidth).arg(detentItem.info.logicalHeight)
                                                            font.pixelSize: 10
                                                            color: detentItem.selected
                                                                ? Qt.alpha(theme.accentText, 0.88)
                                                                : window.subtleForeground
                                                        }
                                                    }
                                                }
                                            }

                                            // Magnetic draggable thumb handle with smooth detent snap
                                            Item {
                                                id: scaleThumb
                                                width: 20
                                                height: 20
                                                x: scaleSelector.thumbCenterX - width / 2
                                                y: scaleSelector.railY - height / 2
                                                z: 3
                                                Behavior on x {
                                                    enabled: window.motion(1) > 0 && !scaleTrackMouse.dragging
                                                    NumberAnimation {
                                                        duration: window.motion(Ix.short)
                                                        easing.type: Easing.OutCubic
                                                    }
                                                }

                                                // Subtle outer halo while hovering or dragging
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: scaleTrackMouse.dragging ? 32 : scaleTrackMouse.containsMouse ? 26 : 20
                                                    height: width
                                                    radius: width / 2
                                                    color: Qt.alpha(theme.accent, scaleTrackMouse.dragging ? 0.28 : 0.16)
                                                    opacity: scaleTrackMouse.dragging || scaleTrackMouse.containsMouse ? 1 : 0
                                                    Behavior on width { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                                    Behavior on opacity { NumberAnimation { duration: window.motion(Ix.micro) } }
                                                }

                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: scaleTrackMouse.dragging ? 20 : 17
                                                    height: width
                                                    radius: width / 2
                                                    color: theme.accent
                                                    border.width: 2
                                                    border.color: theme.background
                                                    Behavior on width { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                                    Rectangle {
                                                        anchors.centerIn: parent
                                                        width: 5
                                                        height: 5
                                                        radius: 2.5
                                                        color: theme.accentForeground
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: scaleTrackMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                preventStealing: true
                                                property bool dragging: false
                                                property real magneticRatio: 0
                                                cursorShape: !scaleSelector.enabled ? Qt.ArrowCursor : dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                                                function updateMagneticDrag(px) {
                                                    const rawT = Math.max(0, Math.min(1, (px - scaleSelector.trackPad) / scaleSelector.railW))
                                                    const steps = Math.max(1, displaysPage.scalePresets.length - 1)
                                                    const idx = Math.round(rawT * steps)
                                                    const detentT = idx / steps
                                                    // Gentle magnetic pull toward the locked normal scale detent
                                                    magneticRatio = Math.max(0, Math.min(1, detentT + (rawT - detentT) * 0.28))
                                                    return idx
                                                }

                                                onPressed: function(mouse) {
                                                    scaleSelector.forceActiveFocus()
                                                    dragging = true
                                                    const idx = updateMagneticDrag(mouse.x)
                                                    displaysPage.hoveredScale = displaysPage.scalePresets[idx]
                                                    scaleSelector.commitScaleIndex(idx)
                                                }
                                                onPositionChanged: function(mouse) {
                                                    const idx = dragging ? updateMagneticDrag(mouse.x) : scaleSelector.indexForX(mouse.x)
                                                    displaysPage.hoveredScale = displaysPage.scalePresets[idx]
                                                    if (dragging)
                                                        scaleSelector.commitScaleIndex(idx)
                                                }
                                                onReleased: {
                                                    dragging = false
                                                }
                                                onCanceled: {
                                                    dragging = false
                                                    displaysPage.hoveredScale = 0
                                                }
                                                onExited: {
                                                    if (!dragging)
                                                        displaysPage.hoveredScale = 0
                                                }
                                                onWheel: function(wheel) {
                                                    if (wheel.angleDelta.y === 0) {
                                                        wheel.accepted = false
                                                        return
                                                    }
                                                    const step = wheel.angleDelta.y > 0 ? 1 : -1
                                                    const nextIdx = displaysPage.nearestScalePresetIndex(scaleSelector.currentScale) + step
                                                    scaleSelector.commitScaleIndex(nextIdx)
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            RelayLabel {
                                                id: scaleHintLabel
                                                objectName: "scaleHintLabel"
                                                Layout.fillWidth: true
                                                text: displaysPage.activeScaleInfo.hint
                                                font.pixelSize: 10
                                                color: window.subtleForeground
                                            }

                                            RelayLabel {
                                                id: scalePhysicalLabel
                                                objectName: "scalePhysicalLabel"
                                                text: displaysPage.activeScaleInfo.physicalInfo
                                                font.pixelSize: 10
                                                color: window.subtleForeground
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                                    // Interactive Rotation compass dial + quick 90° steppers + locked cardinal stops
                                    Rectangle {
                                        id: rotationControl
                                        objectName: "rotationControl"
                                        Layout.fillWidth: true
                                        implicitHeight: window.isCompact ? 76 : 84
                                        radius: window.controlRadius
                                        color: Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05)
                                        border.width: 1
                                        border.color: rotationDialMouse.dragging || rotationDial.activeFocus ? theme.accent : window.cardBorder
                                        enabled: !!displaysPage.selectedDraft && !displaysPage.selectedDraft.disabled && !backend.previewActive
                                        opacity: enabled ? 1.0 : 0.45
                                        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro) } }

                                        function commitTransform(t) {
                                            if (!displaysPage.selectedDraft)
                                                return
                                            const norm = ((t % 4) + 4) % 4
                                            if ((displaysPage.selectedDraft.transform || 0) !== norm)
                                                window.updateDraftMonitor(displaysPage.selectedDraft.name, { transform: norm })
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            anchors.topMargin: 8
                                            anchors.bottomMargin: 8
                                            spacing: 12

                                            // Left: Locked-flex column so changing orientation badge text
                                            // NEVER shifts the dial or rotation buttons under the cursor.
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredWidth: 1
                                                Layout.minimumWidth: 0
                                                spacing: 3
                                                clip: true

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    RelayLabel {
                                                        text: qsTr("Rotation")
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                    }
                                                    Rectangle {
                                                        objectName: "rotationOrientationBadge"
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        Layout.maximumWidth: rotBadgeText.implicitWidth + 10
                                                        radius: 4
                                                        color: displaysPage.activeTransform === 0
                                                            ? Qt.alpha(theme.foreground, 0.08)
                                                            : Qt.alpha(theme.accent, theme.light ? 0.14 : 0.18)
                                                        border.width: 1
                                                        border.color: displaysPage.activeTransform === 0
                                                            ? window.cardBorder
                                                            : Qt.alpha(theme.accentText, 0.55)
                                                        implicitHeight: 18
                                                        implicitWidth: rotBadgeText.implicitWidth + 10

                                                        RelayLabel {
                                                            id: rotBadgeText
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 5
                                                            anchors.rightMargin: 5
                                                            horizontalAlignment: Text.AlignHCenter
                                                            verticalAlignment: Text.AlignVCenter
                                                            elide: Text.ElideRight
                                                            text: displaysPage.activeRotationInfo.label
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: displaysPage.activeTransform === 0 ? window.subtleForeground : theme.accentText
                                                        }
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                }

                                                RelayLabel {
                                                    id: rotationSummaryLabel
                                                    objectName: "rotationSummaryLabel"
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: qsTr("%1° · %2×%3")
                                                        .arg(displaysPage.activeRotationInfo.degrees)
                                                        .arg(displaysPage.activeRotationInfo.logicalWidth)
                                                        .arg(displaysPage.activeRotationInfo.logicalHeight)
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                    color: displaysPage.hoveredTransform >= 0 || rotationDialMouse.dragging ? theme.accentText : window.subtleForeground
                                                }

                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: qsTr("Drag dial or step 90°")
                                                    font.pixelSize: 10
                                                    color: Qt.alpha(theme.foreground, 0.62)
                                                }
                                            }

                                            // Center: Fixed-size draggable Rotation Dial (never shifts position)
                                            Item {
                                                id: rotationDial
                                                objectName: "rotationDial"
                                                readonly property int dialSize: window.isCompact ? 58 : 66
                                                Layout.preferredWidth: dialSize
                                                Layout.minimumWidth: dialSize
                                                Layout.maximumWidth: dialSize
                                                Layout.preferredHeight: dialSize
                                                Layout.minimumHeight: dialSize
                                                Layout.maximumHeight: dialSize
                                                activeFocusOnTab: true
                                                readonly property real displayAngle: rotationDialMouse.dragging && rotationDialMouse.moved
                                                    ? rotationDialMouse.magneticAngle
                                                    : displaysPage.activeRotationInfo.degrees

                                                Keys.onLeftPressed: function(event) {
                                                    const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                    rotationControl.commitTransform(cur - 1)
                                                    event.accepted = true
                                                }
                                                Keys.onRightPressed: function(event) {
                                                    const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                    rotationControl.commitTransform(cur + 1)
                                                    event.accepted = true
                                                }

                                                // Compass outer ring
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: width / 2
                                                    color: Qt.alpha(theme.background, theme.light ? 0.62 : 0.50)
                                                    border.width: rotationDialMouse.dragging || rotationDialMouse.containsMouse || rotationDial.activeFocus ? 1.5 : 1
                                                    border.color: rotationDialMouse.dragging || rotationDialMouse.containsMouse || rotationDial.activeFocus
                                                        ? Qt.alpha(theme.accent, 0.78)
                                                        : window.cardBorder
                                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro) } }
                                                }

                                                // Subtle inner compass ring
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: parent.width - 14
                                                    height: parent.height - 14
                                                    radius: width / 2
                                                    color: "transparent"
                                                    border.width: 1
                                                    border.color: Qt.alpha(theme.foreground, 0.08)
                                                }

                                                // 4 locked cardinal compass dots (0° top, 90° right, 180° bottom, 270° left)
                                                Repeater {
                                                    model: 4
                                                    delegate: Rectangle {
                                                        required property int index
                                                        readonly property bool active: displaysPage.activeTransform === index
                                                        readonly property real rad: (index * 90 - 90) * Math.PI / 180
                                                        readonly property real r: rotationDial.width / 2 - 5
                                                        x: rotationDial.width / 2 + Math.cos(rad) * r - width / 2
                                                        y: rotationDial.height / 2 + Math.sin(rad) * r - height / 2
                                                        width: active ? 7 : 4
                                                        height: width
                                                        radius: width / 2
                                                        color: active ? theme.accent : Qt.alpha(theme.foreground, 0.28)
                                                    }
                                                }

                                                // Orbiting magnetic compass pointer pip while dragging
                                                Item {
                                                    anchors.fill: parent
                                                    rotation: rotationDial.displayAngle
                                                    Behavior on rotation {
                                                        enabled: window.motion(1) > 0 && !rotationDialMouse.dragging
                                                        RotationAnimation {
                                                            duration: window.motion(Ix.short)
                                                            direction: RotationAnimation.Shortest
                                                            easing.type: Easing.OutCubic
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: rotationDialMouse.dragging || rotationDialMouse.containsMouse
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        y: 1.5
                                                        width: 10
                                                        height: 10
                                                        radius: 5
                                                        color: Qt.alpha(theme.accent, 0.26)
                                                        border.width: 1
                                                        border.color: theme.accent
                                                    }
                                                }

                                                // Live-rotating mini display silhouette showing top bar edge & tiny workspace tiles
                                                Item {
                                                    id: miniMonitorGlyph
                                                    objectName: "rotationPreviewMonitor"
                                                    anchors.centerIn: parent
                                                    width: window.isCompact ? 26 : 32
                                                    height: window.isCompact ? 18 : 22
                                                    rotation: rotationDial.displayAngle
                                                    Behavior on rotation {
                                                        enabled: window.motion(1) > 0 && !rotationDialMouse.dragging
                                                        RotationAnimation {
                                                            duration: window.motion(Ix.short)
                                                            direction: RotationAnimation.Shortest
                                                            easing.type: Easing.OutCubic
                                                        }
                                                    }

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        radius: 4
                                                        color: Qt.alpha(theme.accent, theme.light ? 0.16 : 0.22)
                                                        border.width: 1.5
                                                        border.color: theme.accent
                                                        clip: true

                                                        // Top-edge bar strip so orientation (0° vs 180° vs 90° vs 270°) is unmistakable
                                                        Rectangle {
                                                            anchors.top: parent.top
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            height: 4
                                                            color: theme.accent
                                                        }

                                                        // Tiny tiled desktop silhouette inside the mini screen
                                                        Rectangle {
                                                            x: 3
                                                            y: 6.5
                                                            width: parent.width * 0.48
                                                            height: parent.height - 9.5
                                                            radius: 1.5
                                                            color: Qt.alpha(theme.foreground, 0.22)
                                                        }
                                                        Rectangle {
                                                            x: parent.width * 0.48 + 5
                                                            y: 6.5
                                                            width: parent.width - (parent.width * 0.48 + 8)
                                                            height: parent.height - 9.5
                                                            radius: 1.5
                                                            color: Qt.alpha(theme.foreground, 0.14)
                                                        }
                                                    }
                                                }

                                                MouseArea {
                                                    id: rotationDialMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    preventStealing: true
                                                    property bool dragging: false
                                                    property bool moved: false
                                                    property real pressX: 0
                                                    property real pressY: 0
                                                    property int dragTransform: 0
                                                    property real magneticAngle: 0
                                                    cursorShape: !rotationControl.enabled ? Qt.ArrowCursor : dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                                    function updateMagneticAngle(px, py) {
                                                        const dx = px - width / 2
                                                        const dy = py - height / 2
                                                        if (Math.hypot(dx, dy) < 8)
                                                            return dragTransform
                                                        // 0° at top (-90 deg), 90° right, 180° bottom, 270° left
                                                        let rawDeg = Math.atan2(dy, dx) * 180 / Math.PI + 90
                                                        if (rawDeg < 0) rawDeg += 360
                                                        // 6° hysteresis around the 45° quadrant diagonals prevents boundary flicker
                                                        const curLocked = dragTransform * 90
                                                        const distFromCur = Math.abs(((rawDeg - curLocked + 540) % 360) - 180)
                                                        const t = distFromCur <= 51 ? dragTransform : (Math.round(rawDeg / 90) % 4)
                                                        dragTransform = t
                                                        const lockedDeg = t * 90
                                                        const delta = ((rawDeg - lockedDeg + 540) % 360) - 180
                                                        magneticAngle = lockedDeg + delta * 0.28
                                                        return t
                                                    }

                                                    onPressed: function(mouse) {
                                                        rotationDial.forceActiveFocus()
                                                        dragging = true
                                                        moved = false
                                                        pressX = mouse.x
                                                        pressY = mouse.y
                                                        dragTransform = displaysPage.selectedDraft ? (((displaysPage.selectedDraft.transform || 0) % 4) + 4) % 4 : 0
                                                        magneticAngle = dragTransform * 90
                                                    }
                                                    onPositionChanged: function(mouse) {
                                                        if (!dragging)
                                                            return
                                                        if (!moved && Math.hypot(mouse.x - pressX, mouse.y - pressY) < 4)
                                                            return
                                                        moved = true
                                                        const t = updateMagneticAngle(mouse.x, mouse.y)
                                                        displaysPage.hoveredTransform = t
                                                    }
                                                    onReleased: {
                                                        if (dragging) {
                                                            if (moved) {
                                                                rotationControl.commitTransform(dragTransform)
                                                            } else {
                                                                const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                                rotationControl.commitTransform(cur + 1)
                                                            }
                                                        }
                                                        dragging = false
                                                        moved = false
                                                        displaysPage.hoveredTransform = -1
                                                    }
                                                    onCanceled: {
                                                        dragging = false
                                                        moved = false
                                                        displaysPage.hoveredTransform = -1
                                                    }
                                                    onWheel: function(wheel) {
                                                        if (wheel.angleDelta.y === 0) {
                                                            wheel.accepted = false
                                                            return
                                                        }
                                                        const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                        rotationControl.commitTransform(cur + (wheel.angleDelta.y > 0 ? 1 : -1))
                                                    }
                                                }
                                            }

                                            // Right: Fixed-width ↺ stepper + 4 locked angle stops + ↻ stepper
                                            RowLayout {
                                                readonly property int totalW: 32 + 4 + 176 + 4 + 32
                                                Layout.preferredWidth: totalW
                                                Layout.minimumWidth: totalW
                                                Layout.maximumWidth: totalW
                                                spacing: 4

                                                AbstractButton {
                                                    id: rotateCcwBtn
                                                    objectName: "rotateLeftButton"
                                                    implicitWidth: 32
                                                    implicitHeight: 34
                                                    padding: 0
                                                    hoverEnabled: true
                                                    onHoveredChanged: {
                                                        if (rotationDialMouse.dragging) return
                                                        if (hovered && displaysPage.selectedDraft)
                                                            displaysPage.hoveredTransform = (((displaysPage.selectedDraft.transform || 0) - 1) % 4 + 4) % 4
                                                        else if (!hovered)
                                                            displaysPage.hoveredTransform = -1
                                                    }
                                                    onClicked: {
                                                        const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                        rotationControl.commitTransform(cur - 1)
                                                    }
                                                    background: Rectangle {
                                                        radius: window.uiRadius
                                                        color: rotateCcwBtn.hovered ? Qt.alpha(theme.foreground, 0.11) : Qt.alpha(theme.foreground, 0.055)
                                                        border.width: rotateCcwBtn.activeFocus ? 1 : 0
                                                        border.color: theme.accentText
                                                    }
                                                    contentItem: RelayLabel {
                                                        text: "↺"
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                        font.pixelSize: 14
                                                        color: rotateCcwBtn.hovered ? theme.accentText : theme.foreground
                                                    }
                                                    HoverHandler { cursorShape: rotationControl.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                                                }

                                                Rectangle {
                                                    id: rotTrack
                                                    implicitWidth: 176
                                                    implicitHeight: 34
                                                    radius: window.uiRadius + 2
                                                    color: Qt.alpha(theme.foreground, theme.light ? 0.055 : 0.065)
                                                    border.width: 1
                                                    border.color: Qt.alpha(theme.foreground, theme.light ? 0.11 : 0.10)
                                                    readonly property int selIdx: displaysPage.selectedDraft
                                                        ? (((displaysPage.selectedDraft.transform || 0) % 4) + 4) % 4 : 0
                                                    readonly property Item selItem: selIdx >= 0 && selIdx < rotRepeater.count
                                                        ? rotRepeater.itemAt(selIdx) : null

                                                    Rectangle {
                                                        visible: !!rotTrack.selItem && rotTrack.selItem.width > 0
                                                        x: rotTrack.selItem ? rotRow.x + rotTrack.selItem.x : 3
                                                        y: 3
                                                        width: rotTrack.selItem ? rotTrack.selItem.width : 0
                                                        height: Math.max(0, rotTrack.height - 6)
                                                        radius: window.uiRadius
                                                        color: Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                                                        border.width: 1
                                                        border.color: Qt.alpha(theme.foreground, theme.light ? 0.14 : 0.18)
                                                        Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                                                        Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                                                    }

                                                    RowLayout {
                                                        id: rotRow
                                                        anchors.fill: parent
                                                        anchors.margins: 3
                                                        spacing: 2

                                                        Repeater {
                                                            id: rotRepeater
                                                            model: [0, 1, 2, 3]
                                                            delegate: AbstractButton {
                                                                id: rotBtn
                                                                required property int modelData
                                                                readonly property bool selected: !!displaysPage.selectedDraft
                                                                    && (((displaysPage.selectedDraft.transform || 0) % 4) === modelData)
                                                                objectName: "rotationOption_" + (modelData * 90)
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                Layout.preferredWidth: 1
                                                                padding: 0
                                                                hoverEnabled: true

                                                                onHoveredChanged: {
                                                                    if (rotationDialMouse.dragging) return
                                                                    if (hovered)
                                                                        displaysPage.hoveredTransform = modelData
                                                                    else if (displaysPage.hoveredTransform === modelData)
                                                                        displaysPage.hoveredTransform = -1
                                                                }
                                                                onClicked: rotationControl.commitTransform(modelData)

                                                                background: Rectangle {
                                                                    radius: window.uiRadius
                                                                    color: rotBtn.hovered && !rotBtn.selected ? Qt.alpha(theme.foreground, 0.05) : "transparent"
                                                                    border.width: rotBtn.activeFocus ? 1 : 0
                                                                    border.color: theme.accentText
                                                                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro) } }
                                                                }

                                                                contentItem: RelayLabel {
                                                                    text: (rotBtn.modelData * 90) + "°"
                                                                    horizontalAlignment: Text.AlignHCenter
                                                                    verticalAlignment: Text.AlignVCenter
                                                                    font.pixelSize: 11
                                                                    font.weight: rotBtn.selected ? Font.DemiBold : Font.Medium
                                                                    color: rotBtn.selected ? theme.foreground : (rotBtn.hovered ? theme.foreground : Qt.alpha(theme.foreground, 0.68))
                                                                }
                                                                HoverHandler { cursorShape: rotationControl.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                                                            }
                                                        }
                                                    }
                                                }

                                                AbstractButton {
                                                    id: rotateCwBtn
                                                    objectName: "rotateRightButton"
                                                    implicitWidth: 32
                                                    implicitHeight: 34
                                                    padding: 0
                                                    hoverEnabled: true
                                                    onHoveredChanged: {
                                                        if (rotationDialMouse.dragging) return
                                                        if (hovered && displaysPage.selectedDraft)
                                                            displaysPage.hoveredTransform = ((displaysPage.selectedDraft.transform || 0) + 1) % 4
                                                        else if (!hovered)
                                                            displaysPage.hoveredTransform = -1
                                                    }
                                                    onClicked: {
                                                        const cur = displaysPage.selectedDraft ? (displaysPage.selectedDraft.transform || 0) : 0
                                                        rotationControl.commitTransform(cur + 1)
                                                    }
                                                    background: Rectangle {
                                                        radius: window.uiRadius
                                                        color: rotateCwBtn.hovered ? Qt.alpha(theme.foreground, 0.11) : Qt.alpha(theme.foreground, 0.055)
                                                        border.width: rotateCwBtn.activeFocus ? 1 : 0
                                                        border.color: theme.accentText
                                                    }
                                                    contentItem: RelayLabel {
                                                        text: "↻"
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                        font.pixelSize: 14
                                                        color: rotateCwBtn.hovered ? theme.accentText : theme.foreground
                                                    }
                                                    HoverHandler { cursorShape: rotationControl.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                    // Sticky Apply / Reset bar for pending display geometry/mode changes
                    Rectangle {
                        Layout.fillWidth: true
                        visible: window.draftDirty && !backend.previewActive
                        implicitHeight: applyBarRow.implicitHeight + 12
                        radius: window.controlRadius
                        color: Qt.alpha(theme.accent, 0.11)
                        border.width: 1
                        border.color: Qt.alpha(theme.accent, 0.45)

                        RowLayout {
                            id: applyBarRow
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 8

                            RelayLabel {
                                Layout.fillWidth: true
                                text: qsTr("Display layout changes pending")
                                font.pixelSize: 12
                                color: theme.foreground
                            }
                            ActionButton {
                                text: qsTr("Reset")
                                buttonHeight: 28
                                onClicked: window.syncDraftMonitors(true)
                            }
                            ActionButton {
                                text: qsTr("Apply layout")
                                primary: true
                                buttonHeight: 28
                                enabled: !backend.busy
                                onClicked: backend.applyMonitorLayout(window.draftMonitors)
                            }
                        }
                    }
                }

                // Page 4: Theme Manager, Theme Animations & Bar
                ColumnLayout {
                    id: themesPage
                    objectName: "themesPage"
                    spacing: window.cardSpacing

                    readonly property var selectedLive: window.selectedLiveMonitor()
                    readonly property var selectedBar: selectedLive ? selectedLive.bar : null

                    // Bar vs Installed vs Discover (omarchytheme.com) section tabs
                    SegmentedBar {
                        objectName: "themesTabBar"
                        Layout.fillWidth: true
                        variant: "tabs"
                        currentId: window.themesTab === 0 ? "bar"
                                 : window.themesTab === 1 ? "installed"
                                 : window.themesTab === 2 ? "discover" : "wallhaven"
                        items: [
                            { key: "bar", label: qsTr("Bar") },
                            { key: "installed", label: qsTr("Installed (%1)").arg(backend.themes.length) },
                            { key: "discover", label: qsTr("Discover · omarchytheme.com") },
                            { key: "wallhaven", label: qsTr("Wallpapers · wallhaven.cc") }
                        ]
                        onPicked: function(value) {
                            if (value === "bar") {
                                window.openThemeBar()
                            } else if (value === "wallhaven") {
                                window.openWallhaven()
                            } else if (value === "discover") {
                                window.openDiscoverThemes()
                            } else {
                                window.openInstalledThemes()
                            }
                        }
                    }

                    StackLayout {
                        id: themesStack
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        currentIndex: window.themesTab
                        property int lastTab: 0
                        property real foldStart: 4.5
                        transform: Rotation {
                            id: themesFoldRot
                            origin.x: themesStack.width * 0.5
                            origin.y: themesStack.height * 0.4
                            axis { x: 0; y: 1; z: 0 }
                            angle: 0
                        }
                        onCurrentIndexChanged: {
                            if (window.motion(1) > 0 && currentIndex !== lastTab) {
                                const dir = currentIndex > lastTab ? 1 : -1
                                foldStart = (window.rightToLeft ? -dir : dir) * 4.5
                                themesFoldAnim.restart()
                                origamiEmblem.flap()
                            }
                            lastTab = currentIndex
                        }
                        ParallelAnimation {
                            id: themesFoldAnim
                            NumberAnimation { target: themesFoldRot; property: "angle"; from: themesStack.foldStart; to: 0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                            NumberAnimation { target: themesStack; property: "opacity"; from: window.motion(1) > 0 ? 0.76 : 1.0; to: 1.0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                        }

                        // Themes Tab 0: Status Bar customization
                        Flickable {
                            id: themeBarTab
                            objectName: "themeBarTab"
                            clip: true
                            contentWidth: width
                            contentHeight: barTabCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: barTabCol
                                width: parent.width
                                spacing: window.cardSpacing

                                SettingsCard {
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            RelayLabel {
                                                Layout.fillWidth: true
                                                text: qsTr("Status bar")
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                            }
                                            RelayLabel {
                                                text: backend.activeBarId === "luke.omagami"
                                                    ? qsTr("Per-display controls active")
                                                    : qsTr("Omagami in tray")
                                                font.pixelSize: 11
                                                color: window.subtleForeground
                                            }
                                        }
                                        SegmentedBar {
                                            objectName: "barModeSelector"
                                            Layout.fillWidth: true
                                            compact: true
                                            currentId: backend.activeBarId === "luke.omagami" ? "omagami" : "default"
                                            items: [
                                                { key: "omagami", label: qsTr("Omagami bar") },
                                                { key: "default", label: qsTr("Default bar") }
                                            ]
                                            onPicked: function(value) {
                                                if (value === "default")
                                                    backend.activateDefaultBar()
                                                else
                                                    backend.activateOmagamiBar()
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: window.cardSpacing
                                        visible: backend.activeBarId === "luke.omagami" && !!themesPage.selectedLive

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: window.hairline
                                        }

                                        SettingToggleRow {
                                            visible: backend.monitors.length > 1
                                            title: qsTr("Same bar on all displays")
                                            subtitle: backend.barsSynced
                                                ? qsTr("Changes apply to every display together")
                                                : qsTr("Displays currently have different bar settings")
                                            checked: window.applyBarToAll && backend.barsSynced
                                            onToggled: function(v) {
                                                window.applyBarToAll = v
                                                if (v && themesPage.selectedLive)
                                                    backend.syncBarSettingsToAll(themesPage.selectedLive.name)
                                            }
                                        }

                                        Rectangle {
                                            visible: backend.monitors.length > 1
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: window.hairline
                                        }

                                        ColumnLayout {
                                            visible: backend.monitors.length > 1 && !(window.applyBarToAll && backend.barsSynced)
                                            Layout.fillWidth: true
                                            spacing: 4

                                            RelayLabel {
                                                text: qsTr("Display")
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                            }
                                            SegmentedBar {
                                                objectName: "barDisplaySelector"
                                                Layout.fillWidth: true
                                                compact: true
                                                currentId: themesPage.selectedLive ? themesPage.selectedLive.name : ""
                                                items: backend.monitors.map(m => ({ key: m.name, label: m.name }))
                                                onPicked: function(value) { window.selectedMonitorName = value }
                                            }
                                        }

                                        SettingToggleRow {
                                            visible: !(window.applyBarToAll && backend.barsSynced && backend.monitors.length > 1)
                                            title: themesPage.selectedLive ? qsTr("Bar on %1").arg(themesPage.selectedLive.name) : qsTr("Bar")
                                            subtitle: qsTr("Omagami bar settings apply live per display")
                                            checked: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true
                                            onToggled: function(v) {
                                                if (themesPage.selectedLive)
                                                    backend.setMonitorBarSetting(themesPage.selectedLive.name, "enabled", v, false)
                                            }
                                        }

                                        Rectangle {
                                            visible: !(window.applyBarToAll && backend.barsSynced && backend.monitors.length > 1)
                                            Layout.fillWidth: true
                                            implicitHeight: 1
                                            color: window.hairline
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            enabled: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true

                                            RelayLabel {
                                                text: qsTr("Bar position")
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                            }
                                            SegmentedBar {
                                                Layout.fillWidth: true
                                                compact: true
                                                currentId: themesPage.selectedBar ? (themesPage.selectedBar.position || "top") : "top"
                                                items: [
                                                    { key: "top", label: qsTr("Top") },
                                                    { key: "bottom", label: qsTr("Bottom") },
                                                    { key: "left", label: qsTr("Left") },
                                                    { key: "right", label: qsTr("Right") }
                                                ]
                                                onPicked: function(value) {
                                                    if (themesPage.selectedLive)
                                                        backend.setMonitorBarSetting(themesPage.selectedLive.name, "position", value,
                                                                                     window.applyBarToAll && backend.barsSynced)
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            enabled: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                RelayLabel {
                                                    text: qsTr("Background")
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                }
                                                SegmentedBar {
                                                    Layout.fillWidth: true
                                                    compact: true
                                                    currentId: themesPage.selectedBar ? (themesPage.selectedBar.background || "solid") : "solid"
                                                    items: [
                                                        { key: "solid", label: qsTr("Solid") },
                                                        { key: "blur", label: qsTr("Glassy") },
                                                        { key: "transparent", label: qsTr("Clear") }
                                                    ]
                                                    onPicked: function(value) {
                                                        if (themesPage.selectedLive)
                                                            backend.setMonitorBarSetting(themesPage.selectedLive.name, "background", value,
                                                                                         window.applyBarToAll && backend.barsSynced)
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.preferredWidth: 165
                                                spacing: 4
                                                RelayLabel {
                                                    text: qsTr("Style")
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                }
                                                SegmentedBar {
                                                    Layout.fillWidth: true
                                                    compact: true
                                                    currentId: themesPage.selectedBar ? (themesPage.selectedBar.style || "default") : "default"
                                                    items: [
                                                        { key: "default", label: qsTr("Default") },
                                                        { key: "pill", label: qsTr("Pill") }
                                                    ]
                                                    onPicked: function(value) {
                                                        if (themesPage.selectedLive)
                                                            backend.setMonitorBarSetting(themesPage.selectedLive.name, "style", value,
                                                                                         window.applyBarToAll && backend.barsSynced)
                                                    }
                                                }
                                            }
                                        }

                                        SettingSliderRow {
                                            sliderEnabled: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true
                                            title: (themesPage.selectedBar && (themesPage.selectedBar.position === "left" || themesPage.selectedBar.position === "right"))
                                                ? qsTr("Bar length") : qsTr("Bar width")
                                            valueText: qsTr("%1%").arg(themesPage.selectedBar ? (themesPage.selectedBar.width || 100) : 100)
                                            from: 15
                                            to: 100
                                            stepSize: 1
                                            value: themesPage.selectedBar ? (themesPage.selectedBar.width || 100) : 100
                                            onMoved: function(v) {
                                                if (themesPage.selectedLive)
                                                    backend.setMonitorBarSetting(themesPage.selectedLive.name, "width", Math.round(v),
                                                                                 window.applyBarToAll && backend.barsSynced)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Themes Tab 1: Installed themes & wallpapers
                        ColumnLayout {
                            spacing: window.cardSpacing

                            // Theme animation policy card (Full / Boot only / Paused)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: themeAnimCardCol.implicitHeight + window.cardPadding * 2
                                radius: window.cardRadius
                                color: window.cardFill
                                border.width: 1
                                border.color: window.cardBorder

                                ColumnLayout {
                                    id: themeAnimCardCol
                                    anchors.fill: parent
                                    anchors.margins: window.cardPadding
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            RowLayout {
                                                spacing: 6
                                                RelayLabel {
                                                    text: qsTr("Theme animations")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }
                                                Rectangle {
                                                    radius: window.chipRadius
                                                    color: backend.themeAnimationMode === "all"
                                                        ? Qt.alpha(window.successColor, 0.16)
                                                        : backend.themeAnimationMode === "boot-only"
                                                            ? Qt.alpha(theme.accent, 0.18)
                                                            : Qt.alpha(theme.foreground, 0.10)
                                                    border.width: 1
                                                    border.color: backend.themeAnimationMode === "all"
                                                        ? Qt.alpha(window.successColor, 0.45)
                                                        : backend.themeAnimationMode === "boot-only"
                                                            ? Qt.alpha(theme.accent, 0.50)
                                                            : window.cardBorder
                                                    implicitWidth: animStatusText.implicitWidth + 10
                                                    implicitHeight: 18

                                                    RelayLabel {
                                                        id: animStatusText
                                                        anchors.centerIn: parent
                                                        text: backend.themeAnimationMode === "all"
                                                            ? (backend.themeLoopActive ? qsTr("Playing") : qsTr("Enabled"))
                                                            : backend.themeAnimationMode === "boot-only"
                                                                ? qsTr("Boot only")
                                                                : qsTr("Paused")
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                        color: backend.themeAnimationMode === "all"
                                                            ? window.successColor
                                                            : backend.themeAnimationMode === "boot-only"
                                                                ? theme.accentText
                                                                : window.subtleForeground
                                                    }
                                                }
                                            }

                                            RelayLabel {
                                                Layout.fillWidth: true
                                                text: window.themeAnimationDescription(backend.themeAnimationMode)
                                                font.pixelSize: 11
                                                color: window.subtleForeground
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        SegmentedBar {
                                            objectName: "themeAnimModeBar"
                                            compact: true
                                            implicitWidth: 252
                                            currentId: backend.themeAnimationMode
                                            items: [
                                                { key: "all", label: qsTr("Full") },
                                                { key: "boot-only", label: qsTr("Boot only") },
                                                { key: "off", label: qsTr("Paused") }
                                            ]
                                            onPicked: function(value) { backend.themeAnimationMode = value }
                                        }
                                    }
                                }
                            }

                            // Active theme & wallpaper strip + Install from Git / omarchytheme.com row
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: activeThemeCol.implicitHeight + window.cardPadding * 2
                                radius: window.cardRadius
                                color: window.cardFill
                                border.width: 1
                                border.color: window.cardBorder

                                ColumnLayout {
                                    id: activeThemeCol
                                    anchors.fill: parent
                                    anchors.margins: window.cardPadding
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Rectangle {
                                            width: 12
                                            height: 12
                                            radius: 6
                                            color: theme.accent
                                            border.width: 1
                                            border.color: Qt.alpha(theme.foreground, 0.35)
                                        }

                                        RelayLabel {
                                            text: {
                                                const cur = backend.themes.find(t => t.slug === backend.currentTheme)
                                                return cur ? cur.name : (backend.currentTheme || qsTr("No active theme"))
                                            }
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }

                                        RelayLabel {
                                            visible: backend.currentThemeBackgrounds.length > 0
                                            text: qsTr("%1 wallpapers").arg(backend.currentThemeBackgrounds.length)
                                            font.pixelSize: 11
                                            color: window.subtleForeground
                                        }

                                        Item { Layout.fillWidth: true }

                                        ActionButton {
                                            visible: backend.currentThemeBackgrounds.length > 1
                                            ghost: true
                                            text: qsTr("Next wallpaper")
                                            buttonHeight: 28
                                            leftPadding: 10
                                            rightPadding: 10
                                            onClicked: backend.nextBackground()
                                        }

                                        ActionButton {
                                            ghost: true
                                            text: qsTr("Refresh")
                                            buttonHeight: 28
                                            leftPadding: 10
                                            rightPadding: 10
                                            enabled: backend.themeBusySlug.length === 0
                                            onClicked: backend.refreshCurrentTheme()
                                        }
                                    }

                                    // Wallpapers strip for current theme — adapts cleanly to any count
                                    ListView {
                                        id: wallpaperStrip
                                        visible: backend.currentThemeBackgrounds.length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: 68
                                        orientation: ListView.Horizontal
                                        spacing: 8
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: (!window.titlebarPopup && pages.currentIndex === 4) ? backend.currentThemeBackgrounds : []

                                        readonly property int itemCount: backend.currentThemeBackgrounds.length
                                        readonly property real minTileW: 116
                                        readonly property real tileWidth: {
                                            const n = Math.max(1, itemCount)
                                            const avail = Math.max(120, width)
                                            if (n === 1)
                                                return Math.min(200, avail)
                                            if (n === 2)
                                                return Math.min(230, (avail - spacing) / 2)
                                            const fitAll = (avail - spacing * (n - 1)) / n
                                            if (fitAll >= minTileW)
                                                return fitAll
                                            const visibleCols = Math.max(2, Math.floor((avail + spacing) / (minTileW + spacing)))
                                            return Math.floor((avail - spacing * (visibleCols - 1)) / visibleCols)
                                        }

                                        WheelHandler {
                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                            onWheel: function(event) {
                                                if (wallpaperStrip.contentWidth <= wallpaperStrip.width) {
                                                    event.accepted = false
                                                    return
                                                }
                                                const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                                                    ? event.angleDelta.x : event.angleDelta.y
                                                const maxX = Math.max(0, wallpaperStrip.contentWidth - wallpaperStrip.width)
                                                wallpaperStrip.contentX = Math.max(0, Math.min(maxX, wallpaperStrip.contentX - delta * 0.6))
                                                event.accepted = true
                                            }
                                        }

                                        delegate: Item {
                                            id: bgThumb
                                            required property var modelData
                                            width: wallpaperStrip.tileWidth
                                            height: wallpaperStrip.height - 2

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: window.uiRadius
                                                color: Qt.alpha(theme.background, 0.75)
                                                border.width: bgThumb.modelData.active ? 2 : 1
                                                border.color: bgThumb.modelData.active ? theme.accentText
                                                    : bgThumbMouse.containsMouse ? Qt.alpha(theme.foreground, 0.35)
                                                    : window.cardBorder
                                                clip: true

                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 1
                                                    visible: !bgThumb.modelData.isVideo
                                                    source: !bgThumb.modelData.isVideo ? (bgThumb.modelData.fileUrl || ("file://" + bgThumb.modelData.path)) : ""
                                                    sourceSize: Qt.size(320, 140)
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    cache: true
                                                }

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 20
                                                    color: Qt.rgba(0, 0, 0, 0.58)

                                                    RelayLabel {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 6
                                                        anchors.rightMargin: 6
                                                        text: bgThumb.modelData.name
                                                        font.pixelSize: 10
                                                        color: "#ffffff"
                                                        elide: Text.ElideRight
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                }

                                                Row {
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 4
                                                    spacing: 3

                                                    Rectangle {
                                                        visible: bgThumb.modelData.hasLoop || bgThumb.modelData.isVideo
                                                        radius: 3
                                                        color: Qt.rgba(0, 0, 0, 0.65)
                                                        implicitWidth: loopTag.implicitWidth + 6
                                                        implicitHeight: 14
                                                        RelayLabel {
                                                            id: loopTag
                                                            anchors.centerIn: parent
                                                            text: bgThumb.modelData.isVideo ? qsTr("Video") : qsTr("Loop")
                                                            font.pixelSize: 9
                                                            color: "#ffffff"
                                                        }
                                                    }
                                                    Rectangle {
                                                        visible: bgThumb.modelData.hasIntro
                                                        radius: 3
                                                        color: Qt.rgba(0, 0, 0, 0.65)
                                                        implicitWidth: introTag.implicitWidth + 6
                                                        implicitHeight: 14
                                                        RelayLabel {
                                                            id: introTag
                                                            anchors.centerIn: parent
                                                            text: qsTr("Intro")
                                                            font.pixelSize: 9
                                                            color: "#ffffff"
                                                        }
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: bgThumbMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.setBackground(bgThumb.modelData.path)
                                            }
                                        }
                                    }
                                }
                            }

                            // Search + Filter row
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: window.uiRadius
                                    color: themeSearchField.activeFocus
                                        ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                                        : themeSearchHover.hovered
                                            ? Qt.alpha(theme.background, theme.light ? 0.74 : 0.50)
                                            : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
                                    border.width: themeSearchField.activeFocus ? 1.5 : 1
                                    border.color: themeSearchField.activeFocus
                                        ? theme.accentText
                                        : themeSearchHover.hovered
                                            ? Qt.alpha(theme.foreground, 0.24)
                                            : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    HoverHandler { id: themeSearchHover }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 11
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        RelayLabel {
                                            text: "⌕"
                                            font.pixelSize: 15
                                            color: themeSearchField.activeFocus ? theme.accentText : window.subtleForeground
                                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                        }

                                        TextField {
                                            id: themeSearchField
                                            objectName: "themeSearchField"
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            leftPadding: 0
                                            rightPadding: 0
                                            topPadding: 0
                                            bottomPadding: 0
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.pixelSize: 12
                                            color: theme.foreground
                                            selectByMouse: true
                                            background: Item {}
                                            onTextChanged: window.themeQuery = text

                                            RelayLabel {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: themeSearchField.text.length === 0 && themeSearchField.preeditText.length === 0
                                                text: qsTr("Search themes…")
                                                font.pixelSize: 12
                                                color: window.subtleForeground
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Rectangle {
                                            visible: themeSearchField.text.length > 0
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            radius: 10
                                            color: themeClearHover.hovered ? Qt.alpha(theme.foreground, 0.16) : Qt.alpha(theme.foreground, 0.08)
                                            RelayLabel {
                                                anchors.centerIn: parent
                                                text: "✕"
                                                font.pixelSize: 9
                                                color: window.subtleForeground
                                            }
                                            TapHandler { onTapped: { themeSearchField.clear(); themeSearchField.forceActiveFocus() } }
                                            HoverHandler { id: themeClearHover; cursorShape: Qt.PointingHandCursor }
                                        }
                                    }
                                }

                                SegmentedBar {
                                    variant: "pills"
                                    Layout.alignment: Qt.AlignVCenter
                                    currentId: window.themeFilter
                                    items: [
                                        { key: "all", label: qsTr("All") },
                                        { key: "dark", label: qsTr("Dark") },
                                        { key: "light", label: qsTr("Light") },
                                        { key: "animated", label: qsTr("Animated") },
                                        { key: "custom", label: qsTr("Custom") }
                                    ]
                                    onPicked: function(value) { window.themeFilter = value }
                                }
                            }

                            // Installed theme gallery grid
                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: themeGrid.implicitHeight + 6
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                GridLayout {
                                    id: themeGrid
                                    width: parent.width - 4
                                    columns: window.isCompact ? 2 : 3
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    Repeater {
                                        model: (!window.titlebarPopup && pages.currentIndex === 4) ? window.filteredThemes : []

                                        delegate: Rectangle {
                                            id: themeCard
                                            required property var modelData
                                            readonly property bool isApplying: backend.themeBusySlug === modelData.slug
                                            readonly property bool confirmingRemove: window.confirmRemoveThemeSlug === modelData.slug
                                            Layout.fillWidth: true
                                            implicitHeight: 158
                                            radius: window.cardRadius
                                            color: modelData.active
                                                ? Qt.alpha(theme.accent, 0.14)
                                                : cardHoverArea.containsMouse ? window.cardHoverFill : window.cardFill
                                            border.width: modelData.active ? 2 : 1
                                            border.color: modelData.active ? theme.accent
                                                : cardHoverArea.containsMouse ? Qt.alpha(theme.foreground, 0.28)
                                                : window.cardBorder
                                            clip: true

                                            MouseArea {
                                                id: cardHoverArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: (!themeCard.modelData.active && backend.themeBusySlug.length === 0)
                                                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: {
                                                    window.confirmRemoveThemeSlug = ""
                                                    if (!themeCard.modelData.active && backend.themeBusySlug.length === 0)
                                                        backend.applyTheme(themeCard.modelData.slug)
                                                }
                                            }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                spacing: 0

                                                // Preview banner
                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: themeCard.modelData.background
                                                    }

                                                    Image {
                                                        anchors.fill: parent
                                                        visible: themeCard.modelData.previewPath.length > 0
                                                        source: themeCard.modelData.previewPath.length > 0
                                                            ? (themeCard.modelData.previewUrl || ("file://" + themeCard.modelData.previewPath)) : ""
                                                        sourceSize: Qt.size(280, 140)
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: true
                                                    }

                                                    // Top-left Active / Applying badge
                                                    Rectangle {
                                                        visible: themeCard.modelData.active || themeCard.isApplying
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.margins: 6
                                                        radius: window.chipRadius
                                                        color: theme.accent
                                                        implicitWidth: activeBadgeLabel.implicitWidth + 10
                                                        implicitHeight: 18

                                                        RelayLabel {
                                                            id: activeBadgeLabel
                                                            anchors.centerIn: parent
                                                            text: themeCard.isApplying ? qsTr("Applying…") : qsTr("Active")
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: theme.accentForeground
                                                        }
                                                    }

                                                    // Top-right animation badges
                                                    Row {
                                                        anchors.top: parent.top
                                                        anchors.right: parent.right
                                                        anchors.margins: 6
                                                        spacing: 4

                                                        Rectangle {
                                                            visible: themeCard.modelData.hasLoop || themeCard.modelData.hasIntro
                                                            radius: 4
                                                            color: Qt.rgba(0, 0, 0, 0.65)
                                                            implicitWidth: animBadge.implicitWidth + 8
                                                            implicitHeight: 16
                                                            RelayLabel {
                                                                id: animBadge
                                                                anchors.centerIn: parent
                                                                text: themeCard.modelData.hasLoop && themeCard.modelData.hasIntro
                                                                    ? qsTr("Intro · Loop")
                                                                    : themeCard.modelData.hasLoop ? qsTr("Loop") : qsTr("Intro")
                                                                font.pixelSize: 9
                                                                color: "#ffffff"
                                                            }
                                                        }
                                                    }
                                                }

                                                // Footer strip with name & color swatches
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Layout.margins: 8
                                                    spacing: 5

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6

                                                        RelayLabel {
                                                            Layout.fillWidth: true
                                                            text: themeCard.modelData.name
                                                            font.pixelSize: 12
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }

                                                        Rectangle {
                                                            visible: themeCard.modelData.source !== "stock"
                                                            radius: 4
                                                            color: Qt.alpha(theme.accent, 0.16)
                                                            implicitWidth: srcLabel.implicitWidth + 8
                                                            implicitHeight: 16
                                                            RelayLabel {
                                                                id: srcLabel
                                                                anchors.centerIn: parent
                                                                text: themeCard.modelData.source === "overlay"
                                                                    ? qsTr("Overlay") : qsTr("Custom")
                                                                font.pixelSize: 9
                                                                color: theme.accentText
                                                            }
                                                        }

                                                        Rectangle {
                                                            visible: themeCard.modelData.removable && !themeCard.modelData.active
                                                            radius: 4
                                                            color: themeCard.confirmingRemove
                                                                ? window.dangerColor
                                                                : removeBtnArea.containsMouse
                                                                    ? Qt.alpha(window.dangerColor, 0.22)
                                                                    : Qt.alpha(theme.foreground, 0.08)
                                                            implicitWidth: removeLabel.implicitWidth + 8
                                                            implicitHeight: 18

                                                            RelayLabel {
                                                                id: removeLabel
                                                                anchors.centerIn: parent
                                                                text: themeCard.confirmingRemove ? qsTr("Remove?") : "×"
                                                                font.pixelSize: 10
                                                                font.weight: Font.DemiBold
                                                                color: themeCard.confirmingRemove ? "#ffffff" : window.dangerColor
                                                            }

                                                            MouseArea {
                                                                id: removeBtnArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: function(mouse) {
                                                                    mouse.accepted = true
                                                                    if (themeCard.confirmingRemove) {
                                                                        window.confirmRemoveThemeSlug = ""
                                                                        backend.removeTheme(themeCard.modelData.slug)
                                                                    } else {
                                                                        window.confirmRemoveThemeSlug = themeCard.modelData.slug
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    // Color swatches
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 4

                                                        Rectangle {
                                                            width: 14
                                                            height: 10
                                                            radius: 3
                                                            color: themeCard.modelData.background
                                                            border.width: 1
                                                            border.color: Qt.alpha(theme.foreground, 0.25)
                                                        }
                                                        Rectangle {
                                                            width: 14
                                                            height: 10
                                                            radius: 3
                                                            color: themeCard.modelData.foreground
                                                            border.width: 1
                                                            border.color: Qt.alpha(theme.foreground, 0.25)
                                                        }
                                                        Repeater {
                                                            model: themeCard.modelData.swatches
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                width: 10
                                                                height: 10
                                                                radius: 5
                                                                color: modelData
                                                            }
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        RelayLabel {
                                                            text: themeCard.modelData.light ? qsTr("Light") : qsTr("Dark")
                                                            font.pixelSize: 10
                                                            color: window.subtleForeground
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                RelayLabel {
                                    visible: window.filteredThemes.length === 0
                                    anchors.centerIn: parent
                                    text: qsTr("No matching themes")
                                    font.pixelSize: 13
                                    color: window.subtleForeground
                                }
                            }
                        }

                        // Themes Tab 2: Discover & Install from omarchytheme.com
                        ColumnLayout {
                            objectName: "discoverThemesTab"
                            spacing: window.cardSpacing

                            // Search & action toolbar
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: window.uiRadius
                                    color: discoverSearchField.activeFocus
                                        ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                                        : discoverSearchHover.hovered
                                            ? Qt.alpha(theme.background, theme.light ? 0.74 : 0.50)
                                            : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
                                    border.width: discoverSearchField.activeFocus ? 1.5 : 1
                                    border.color: discoverSearchField.activeFocus
                                        ? theme.accentText
                                        : discoverSearchHover.hovered
                                            ? Qt.alpha(theme.foreground, 0.24)
                                            : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    HoverHandler { id: discoverSearchHover }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 11
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        RelayLabel {
                                            text: "⌕"
                                            font.pixelSize: 15
                                            color: discoverSearchField.activeFocus ? theme.accentText : window.subtleForeground
                                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                        }

                                        TextField {
                                            id: discoverSearchField
                                            objectName: "discoverSearchField"
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            leftPadding: 0
                                            rightPadding: 0
                                            topPadding: 0
                                            bottomPadding: 0
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.pixelSize: 12
                                            color: theme.foreground
                                            selectByMouse: true
                                            background: Item {}
                                            onTextChanged: window.discoverQuery = text

                                            RelayLabel {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: discoverSearchField.text.length === 0 && discoverSearchField.preeditText.length === 0
                                                text: qsTr("Search omarchytheme.com by name or author…")
                                                font.pixelSize: 12
                                                color: window.subtleForeground
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Rectangle {
                                            visible: discoverSearchField.text.length > 0
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            radius: 10
                                            color: discoverClearHover.hovered ? Qt.alpha(theme.foreground, 0.16) : Qt.alpha(theme.foreground, 0.08)
                                            RelayLabel {
                                                anchors.centerIn: parent
                                                text: "✕"
                                                font.pixelSize: 9
                                                color: window.subtleForeground
                                            }
                                            TapHandler { onTapped: { discoverSearchField.clear(); discoverSearchField.forceActiveFocus() } }
                                            HoverHandler { id: discoverClearHover; cursorShape: Qt.PointingHandCursor }
                                        }
                                    }
                                }

                                ActionButton {
                                    active: window.showInstallThemeRow
                                    text: window.showInstallThemeRow ? qsTr("Cancel") : qsTr("Install URL…")
                                    buttonHeight: 36
                                    leftPadding: 12
                                    rightPadding: 12
                                    onClicked: {
                                        window.showInstallThemeRow = !window.showInstallThemeRow
                                        if (window.showInstallThemeRow)
                                            installThemeField.forceActiveFocus()
                                    }
                                }

                                ActionButton {
                                    text: backend.catalogLoading ? qsTr("Loading…") : qsTr("Refresh")
                                    buttonHeight: 36
                                    leftPadding: 12
                                    rightPadding: 12
                                    enabled: !backend.catalogLoading
                                    onClicked: backend.fetchThemeCatalog(true)
                                }
                            }

                            // Inline Git or omarchytheme.com URL install bar
                            RowLayout {
                                visible: window.showInstallThemeRow
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: window.uiRadius
                                    color: installThemeField.activeFocus
                                        ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                                        : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
                                    border.width: installThemeField.activeFocus ? 1.5 : 1
                                    border.color: installThemeField.activeFocus ? theme.accentText : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                    TextField {
                                        id: installThemeField
                                        objectName: "installThemeField"
                                        anchors.fill: parent
                                        leftPadding: 11
                                        rightPadding: 11
                                        topPadding: 0
                                        bottomPadding: 0
                                        verticalAlignment: TextInput.AlignVCenter
                                        font.pixelSize: 12
                                        color: theme.foreground
                                        selectByMouse: true
                                        background: Item {}
                                        onAccepted: {
                                            if (text.trim().length > 0 && backend.themeBusySlug.length === 0) {
                                                backend.installTheme(text)
                                                if (backend.error.length === 0) {
                                                    text = ""
                                                    window.showInstallThemeRow = false
                                                }
                                            }
                                        }

                                        RelayLabel {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 11
                                            anchors.rightMargin: 11
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: installThemeField.text.length === 0 && installThemeField.preeditText.length === 0
                                            text: qsTr("Paste a Git repo or omarchytheme.com/themes/… URL")
                                            font.pixelSize: 12
                                            color: window.subtleForeground
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                ActionButton {
                                    text: qsTr("Install")
                                    primary: true
                                    buttonHeight: 36
                                    enabled: installThemeField.text.trim().length > 0 && backend.themeBusySlug.length === 0
                                    onClicked: {
                                        backend.installTheme(installThemeField.text)
                                        if (backend.error.length === 0) {
                                            installThemeField.text = ""
                                            window.showInstallThemeRow = false
                                        }
                                    }
                                }
                            }

                            // Tone filter + Sort row
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                SegmentedBar {
                                    variant: "pills"
                                    Layout.alignment: Qt.AlignVCenter
                                    currentId: window.discoverTone
                                    items: [
                                        { key: "all", label: qsTr("All") },
                                        { key: "dark", label: qsTr("Dark") },
                                        { key: "light", label: qsTr("Light") },
                                        { key: "oled", label: qsTr("OLED") }
                                    ]
                                    onPicked: function(value) { window.discoverTone = value }
                                }

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 1
                                    implicitHeight: 18
                                    color: window.hairline
                                }

                                SegmentedBar {
                                    compact: true
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 204
                                    currentId: window.discoverSort
                                    items: [
                                        { key: "stars", label: qsTr("Stars") },
                                        { key: "name", label: qsTr("Name") },
                                        { key: "newest", label: qsTr("Newest") }
                                    ]
                                    onPicked: function(value) { window.discoverSort = value }
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    visible: !backend.catalogLoading && backend.catalogThemes.length > 0
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: height / 2
                                    color: Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.06)
                                    border.width: 1
                                    border.color: Qt.alpha(theme.foreground, theme.light ? 0.10 : 0.10)
                                    implicitWidth: discoverCountLbl.implicitWidth + 16
                                    implicitHeight: 24

                                    RelayLabel {
                                        id: discoverCountLbl
                                        anchors.centerIn: parent
                                        text: qsTr("%1 themes").arg(window.filteredDiscoverThemes.length)
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: window.subtleForeground
                                    }
                                }
                            }

                            // Virtualized GridView for all 700+ community themes
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                GridView {
                                    id: discoverGrid
                                    objectName: "discoverThemeGrid"
                                    anchors.fill: parent
                                    clip: true
                                    visible: !backend.catalogLoading && backend.catalogError.length === 0 && count > 0
                                    readonly property int cols: window.isCompact ? 2 : 3
                                    cellWidth: Math.max(1, Math.floor((width - 4) / cols))
                                    cellHeight: 184
                                    cacheBuffer: 400
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: (!window.titlebarPopup && pages.currentIndex === 4) ? window.filteredDiscoverThemes : []
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    delegate: Item {
                                        id: dSlot
                                        required property var modelData
                                        width: discoverGrid.cellWidth
                                        height: discoverGrid.cellHeight

                                        readonly property bool isBusy: backend.themeBusySlug === modelData.slug
                                            || (modelData.installed && backend.themeBusySlug === modelData.installedSlug)

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.rightMargin: 10
                                            anchors.bottomMargin: 10
                                            radius: window.cardRadius
                                            color: dSlot.modelData.active
                                                ? Qt.alpha(theme.accent, 0.14)
                                                : dHover.containsMouse ? window.cardHoverFill : window.cardFill
                                            border.width: dSlot.modelData.active ? 2 : 1
                                            border.color: dSlot.modelData.active ? theme.accent
                                                : dHover.containsMouse ? Qt.alpha(theme.foreground, 0.28)
                                                : window.cardBorder
                                            clip: true

                                            MouseArea {
                                                id: dHover
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: (!dSlot.modelData.active && backend.themeBusySlug.length === 0)
                                                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: {
                                                    if (dSlot.modelData.active || backend.themeBusySlug.length > 0)
                                                        return
                                                    if (dSlot.modelData.installed)
                                                        backend.applyTheme(dSlot.modelData.installedSlug || dSlot.modelData.slug)
                                                    else if (dSlot.modelData.gitUrl)
                                                        backend.installCatalogTheme(dSlot.modelData.slug, dSlot.modelData.gitUrl)
                                                }
                                            }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                spacing: 0

                                                // Preview area (remote preview image over native palette fallback)
                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: dSlot.modelData.background

                                                        // Clean mini terminal preview fallback while image loads or if missing
                                                        Column {
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.margins: 12
                                                            spacing: 5
                                                            visible: dPreview.status !== Image.Ready

                                                            Row {
                                                                spacing: 4
                                                                Rectangle { width: 22; height: 5; radius: 2.5; color: dSlot.modelData.accent }
                                                                Rectangle { width: 52; height: 5; radius: 2.5; color: Qt.alpha(dSlot.modelData.foreground, 0.65) }
                                                            }
                                                            Row {
                                                                spacing: 4
                                                                Rectangle { width: 38; height: 5; radius: 2.5; color: Qt.alpha(dSlot.modelData.foreground, 0.40) }
                                                                Rectangle { width: 28; height: 5; radius: 2.5; color: dSlot.modelData.swatches.length > 1 ? dSlot.modelData.swatches[1] : dSlot.modelData.accent }
                                                            }
                                                            Row {
                                                                spacing: 4
                                                                Rectangle { width: 46; height: 5; radius: 2.5; color: dSlot.modelData.swatches.length > 2 ? dSlot.modelData.swatches[2] : dSlot.modelData.accent }
                                                                Rectangle { width: 30; height: 5; radius: 2.5; color: Qt.alpha(dSlot.modelData.foreground, 0.35) }
                                                            }
                                                        }
                                                    }

                                                    Image {
                                                        id: dPreview
                                                        anchors.fill: parent
                                                        source: dSlot.modelData.previewUrl
                                                        sourceSize: Qt.size(280, 140)
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: true
                                                    }

                                                    // Top-left status badge
                                                    Rectangle {
                                                        visible: dSlot.modelData.active || dSlot.modelData.installed || dSlot.isBusy
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.margins: 6
                                                        radius: window.chipRadius
                                                        color: dSlot.modelData.active || dSlot.isBusy
                                                            ? theme.accent : Qt.rgba(0, 0, 0, 0.68)
                                                        implicitWidth: dStatusLbl.implicitWidth + 10
                                                        implicitHeight: 18

                                                        RelayLabel {
                                                            id: dStatusLbl
                                                            anchors.centerIn: parent
                                                            text: dSlot.isBusy
                                                                ? (dSlot.modelData.installed ? qsTr("Applying…") : qsTr("Installing…"))
                                                                : dSlot.modelData.active ? qsTr("Active") : qsTr("Installed")
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: dSlot.modelData.active || dSlot.isBusy ? theme.accentForeground : "#ffffff"
                                                        }
                                                    }

                                                    // Top-right stars pill
                                                    Rectangle {
                                                        anchors.top: parent.top
                                                        anchors.right: parent.right
                                                        anchors.margins: 6
                                                        radius: 4
                                                        color: Qt.rgba(0, 0, 0, 0.66)
                                                        implicitWidth: dStarLbl.implicitWidth + 8
                                                        implicitHeight: 16

                                                        RelayLabel {
                                                            id: dStarLbl
                                                            anchors.centerIn: parent
                                                            text: "★ " + dSlot.modelData.stars
                                                            font.pixelSize: 9
                                                            color: "#ffffff"
                                                        }
                                                    }
                                                }

                                                // Footer: title, author, swatches + Install/Apply button
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Layout.margins: 8
                                                    spacing: 5

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1

                                                            RelayLabel {
                                                                Layout.fillWidth: true
                                                                text: dSlot.modelData.name
                                                                font.pixelSize: 12
                                                                font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                            }
                                                            RelayLabel {
                                                                Layout.fillWidth: true
                                                                visible: dSlot.modelData.author.length > 0
                                                                text: qsTr("by %1").arg(dSlot.modelData.author)
                                                                font.pixelSize: 10
                                                                color: window.subtleForeground
                                                                elide: Text.ElideRight
                                                            }
                                                        }

                                                        ActionButton {
                                                            text: dSlot.isBusy
                                                                ? (dSlot.modelData.installed ? qsTr("Applying…") : qsTr("Installing…"))
                                                                : dSlot.modelData.active ? qsTr("Active")
                                                                : dSlot.modelData.installed ? qsTr("Apply")
                                                                : qsTr("Install")
                                                            primary: !dSlot.modelData.installed && !dSlot.modelData.active
                                                            buttonHeight: 24
                                                            leftPadding: 8
                                                            rightPadding: 8
                                                            enabled: !dSlot.modelData.active && backend.themeBusySlug.length === 0
                                                            onClicked: {
                                                                if (dSlot.modelData.installed)
                                                                    backend.applyTheme(dSlot.modelData.installedSlug)
                                                                else
                                                                    backend.installCatalogTheme(dSlot.modelData.slug, dSlot.modelData.gitUrl)
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 4

                                                        Rectangle {
                                                            width: 14
                                                            height: 10
                                                            radius: 3
                                                            color: dSlot.modelData.background
                                                            border.width: 1
                                                            border.color: Qt.alpha(theme.foreground, 0.25)
                                                        }
                                                        Rectangle {
                                                            width: 14
                                                            height: 10
                                                            radius: 3
                                                            color: dSlot.modelData.foreground
                                                            border.width: 1
                                                            border.color: Qt.alpha(theme.foreground, 0.25)
                                                        }
                                                        Repeater {
                                                            model: dSlot.modelData.swatches
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                width: 10
                                                                height: 10
                                                                radius: 5
                                                                color: modelData
                                                            }
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        RelayLabel {
                                                            text: dSlot.modelData.oled ? qsTr("OLED")
                                                                : dSlot.modelData.light ? qsTr("Light") : qsTr("Dark")
                                                            font.pixelSize: 10
                                                            color: window.subtleForeground
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Loading / Error / Empty states
                                ColumnLayout {
                                    visible: backend.catalogLoading || backend.catalogError.length > 0 || discoverGrid.count === 0
                                    anchors.centerIn: parent
                                    spacing: 10

                                    RelayLabel {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: backend.catalogLoading
                                            ? qsTr("Loading themes from omarchytheme.com…")
                                            : backend.catalogError.length > 0
                                                ? backend.catalogError
                                                : qsTr("No matching themes")
                                        font.pixelSize: 13
                                        color: backend.catalogError.length > 0 ? window.dangerColor : window.subtleForeground
                                    }

                                    ActionButton {
                                        Layout.alignment: Qt.AlignHCenter
                                        visible: !backend.catalogLoading && backend.catalogError.length > 0
                                        text: qsTr("Retry")
                                        primary: true
                                        onClicked: backend.fetchThemeCatalog(true)
                                    }
                                }
                            }
                        }

                        // Themes Tab 3: Wallpapers from wallhaven.cc, and the ones downloaded
                        ColumnLayout {
                            objectName: "wallhavenTab"
                            spacing: window.cardSpacing

                            // Search, Browse / Downloaded, Refresh
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: window.uiRadius
                                    opacity: window.wallhavenView === "browse" ? 1.0 : 0.5
                                    color: wallhavenSearchField.activeFocus
                                        ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                                        : wallhavenSearchHover.hovered
                                            ? Qt.alpha(theme.background, theme.light ? 0.74 : 0.50)
                                            : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
                                    border.width: wallhavenSearchField.activeFocus ? 1.5 : 1
                                    border.color: wallhavenSearchField.activeFocus
                                        ? theme.accentText
                                        : wallhavenSearchHover.hovered
                                            ? Qt.alpha(theme.foreground, 0.24)
                                            : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
                                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    HoverHandler { id: wallhavenSearchHover }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 11
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        RelayLabel {
                                            text: "⌕"
                                            font.pixelSize: 15
                                            color: wallhavenSearchField.activeFocus ? theme.accentText : window.subtleForeground
                                        }

                                        TextField {
                                            id: wallhavenSearchField
                                            objectName: "wallhavenSearchField"
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            leftPadding: 0
                                            rightPadding: 0
                                            topPadding: 0
                                            bottomPadding: 0
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.pixelSize: 12
                                            color: theme.foreground
                                            selectByMouse: true
                                            maximumLength: 100
                                            background: Item {}
                                            onTextChanged: {
                                                window.wallhavenQuery = text
                                                window.wallhavenView = "browse"
                                                window.queueWallhavenSearch()
                                            }
                                            onAccepted: window.searchWallhaven(1)

                                            RelayLabel {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: wallhavenSearchField.text.length === 0 && wallhavenSearchField.preeditText.length === 0
                                                text: qsTr("Search wallhaven.cc: mountains, +tag, -tag, @uploader…")
                                                font.pixelSize: 12
                                                color: window.subtleForeground
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Rectangle {
                                            visible: wallhavenSearchField.text.length > 0
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            radius: 10
                                            color: wallhavenClearHover.hovered ? Qt.alpha(theme.foreground, 0.16) : Qt.alpha(theme.foreground, 0.08)
                                            RelayLabel {
                                                anchors.centerIn: parent
                                                text: "✕"
                                                font.pixelSize: 9
                                                color: window.subtleForeground
                                            }
                                            TapHandler { onTapped: { wallhavenSearchField.clear(); wallhavenSearchField.forceActiveFocus() } }
                                            HoverHandler { id: wallhavenClearHover; cursorShape: Qt.PointingHandCursor }
                                        }
                                    }
                                }

                                SegmentedBar {
                                    objectName: "wallhavenViewBar"
                                    implicitWidth: 236
                                    Layout.alignment: Qt.AlignVCenter
                                    currentId: window.wallhavenView
                                    items: [
                                        { key: "browse", label: qsTr("Browse") },
                                        { key: "library", label: qsTr("Downloaded (%1)").arg(backend.wallhavenLibrary.length) }
                                    ]
                                    onPicked: function(value) {
                                        window.wallhavenView = value
                                        if (value === "library")
                                            backend.refreshWallhavenLibrary()
                                    }
                                }

                                ActionButton {
                                    text: backend.wallhavenLoading ? qsTr("Loading…") : qsTr("Refresh")
                                    buttonHeight: 36
                                    leftPadding: 12
                                    rightPadding: 12
                                    enabled: !backend.wallhavenLoading
                                    onClicked: {
                                        if (window.wallhavenView === "library")
                                            backend.refreshWallhavenLibrary()
                                        else
                                            window.searchWallhaven(1)
                                    }
                                }
                            }

                            // Browse: sorting, order, and the toplist's time range
                            RowLayout {
                                visible: window.wallhavenView === "browse"
                                Layout.fillWidth: true
                                spacing: 10

                                SegmentedBar {
                                    objectName: "wallhavenSortBar"
                                    variant: "pills"
                                    Layout.alignment: Qt.AlignVCenter
                                    currentId: window.wallhavenSorting
                                    items: [
                                        { key: "toplist", label: qsTr("Top") },
                                        { key: "hot", label: qsTr("Hot") },
                                        { key: "date_added", label: qsTr("Latest") },
                                        { key: "views", label: qsTr("Views") },
                                        { key: "favorites", label: qsTr("Favorites") },
                                        { key: "random", label: qsTr("Random") },
                                        { key: "relevance", label: qsTr("Relevance") }
                                    ]
                                    onPicked: function(value) {
                                        window.wallhavenSorting = value
                                        window.searchWallhaven(1)
                                    }
                                }

                                ActionButton {
                                    objectName: "wallhavenOrderButton"
                                    visible: window.wallhavenSorting !== "random"
                                    text: window.wallhavenOrder === "desc" ? qsTr("↓ Descending") : qsTr("↑ Ascending")
                                    buttonHeight: 30
                                    leftPadding: 10
                                    rightPadding: 10
                                    onClicked: {
                                        window.wallhavenOrder = window.wallhavenOrder === "desc" ? "asc" : "desc"
                                        window.searchWallhaven(1)
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    visible: !backend.wallhavenLoading && backend.wallhavenTotal > 0
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: height / 2
                                    color: Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.06)
                                    border.width: 1
                                    border.color: Qt.alpha(theme.foreground, 0.10)
                                    implicitWidth: wallhavenTotalLbl.implicitWidth + 16
                                    implicitHeight: 24

                                    RelayLabel {
                                        id: wallhavenTotalLbl
                                        anchors.centerIn: parent
                                        text: qsTr("%1 wallpapers").arg(Number(backend.wallhavenTotal).toLocaleString(Qt.locale(), "f", 0))
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: window.subtleForeground
                                    }
                                }
                            }

                            // Browse: filters (toplist range, categories, resolution, ratio, color)
                            Flow {
                                visible: window.wallhavenView === "browse"
                                Layout.fillWidth: true
                                spacing: 8

                                SegmentedBar {
                                    visible: window.wallhavenSorting === "toplist"
                                    variant: "pills"
                                    currentId: window.wallhavenRange
                                    items: [
                                        { key: "1d", label: qsTr("Day") },
                                        { key: "3d", label: qsTr("3 days") },
                                        { key: "1w", label: qsTr("Week") },
                                        { key: "1M", label: qsTr("Month") },
                                        { key: "3M", label: qsTr("3 months") },
                                        { key: "6M", label: qsTr("6 months") },
                                        { key: "1y", label: qsTr("Year") }
                                    ]
                                    onPicked: function(value) {
                                        window.wallhavenRange = value
                                        window.searchWallhaven(1)
                                    }
                                }

                                Repeater {
                                    model: [qsTr("General"), qsTr("Anime"), qsTr("People")]
                                    delegate: ActionButton {
                                        required property int index
                                        required property string modelData
                                        text: modelData
                                        active: window.wallhavenCategories.charAt(index) === "1"
                                        buttonHeight: 30
                                        leftPadding: 10
                                        rightPadding: 10
                                        onClicked: window.toggleWallhavenCategory(index)
                                    }
                                }

                                SegmentedBar {
                                    variant: "pills"
                                    currentId: window.wallhavenAtleast
                                    items: [
                                        { key: "", label: qsTr("Any size") },
                                        { key: "1920x1080", label: "1080p+" },
                                        { key: "2560x1440", label: "1440p+" },
                                        { key: "3840x2160", label: "4K+" }
                                    ]
                                    onPicked: function(value) {
                                        window.wallhavenAtleast = value
                                        window.searchWallhaven(1)
                                    }
                                }

                                SegmentedBar {
                                    variant: "pills"
                                    currentId: window.wallhavenRatio
                                    items: [
                                        { key: "", label: qsTr("Any ratio") },
                                        { key: "16x9", label: "16:9" },
                                        { key: "16x10", label: "16:10" },
                                        { key: "21x9", label: "21:9" },
                                        { key: "32x9", label: "32:9" },
                                        { key: "portrait", label: qsTr("Portrait") }
                                    ]
                                    onPicked: function(value) {
                                        window.wallhavenRatio = value
                                        window.searchWallhaven(1)
                                    }
                                }

                                // Wallhaven searches by its own palette only
                                Row {
                                    spacing: 4
                                    height: 30

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 20
                                        height: 20
                                        radius: 10
                                        color: "transparent"
                                        border.width: window.wallhavenColor === "" ? 2 : 1
                                        border.color: window.wallhavenColor === "" ? theme.accent : Qt.alpha(theme.foreground, 0.3)
                                        RelayLabel {
                                            anchors.centerIn: parent
                                            text: "∅"
                                            font.pixelSize: 10
                                            color: window.subtleForeground
                                        }
                                        TapHandler { onTapped: { window.wallhavenColor = ""; window.searchWallhaven(1) } }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        ToolTip.visible: anyColorHover.hovered
                                        ToolTip.text: qsTr("Any color")
                                        HoverHandler { id: anyColorHover }
                                    }

                                    Repeater {
                                        model: ["660000", "cc0000", "ea4c88", "993399", "333399", "0066cc", "0099cc", "66cccc",
                                                "77cc33", "336600", "999900", "ffff00", "ff9900", "cc6633", "663300", "000000",
                                                "999999", "ffffff", "424153"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 20
                                            height: 20
                                            radius: 10
                                            color: "#" + modelData
                                            border.width: window.wallhavenColor === modelData ? 2 : 1
                                            border.color: window.wallhavenColor === modelData ? theme.accent : Qt.alpha(theme.foreground, 0.25)
                                            scale: window.wallhavenColor === modelData ? 1.12 : 1.0
                                            Behavior on scale { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                                            TapHandler {
                                                onTapped: {
                                                    window.wallhavenColor = window.wallhavenColor === modelData ? "" : modelData
                                                    window.searchWallhaven(1)
                                                }
                                            }
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        }
                                    }
                                }
                            }

                            // Downloaded: how to sort, and where they live
                            RowLayout {
                                visible: window.wallhavenView === "library"
                                Layout.fillWidth: true
                                spacing: 10

                                SegmentedBar {
                                    objectName: "wallhavenLibrarySortBar"
                                    variant: "pills"
                                    Layout.alignment: Qt.AlignVCenter
                                    currentId: window.wallhavenLibrarySort
                                    items: [
                                        { key: "newest", label: qsTr("Newest") },
                                        { key: "oldest", label: qsTr("Oldest") },
                                        { key: "resolution", label: qsTr("Resolution") },
                                        { key: "size", label: qsTr("File size") },
                                        { key: "name", label: qsTr("Name") }
                                    ]
                                    onPicked: function(value) { window.wallhavenLibrarySort = value }
                                }

                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Saved with the %1 theme's wallpapers").arg(backend.currentTheme)
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignRight
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                // Browse grid
                                GridView {
                                    id: wallhavenGrid
                                    objectName: "wallhavenGrid"
                                    anchors.fill: parent
                                    clip: true
                                    visible: window.wallhavenView === "browse" && count > 0
                                    readonly property int cols: window.isCompact ? 2 : 3
                                    cellWidth: Math.max(1, Math.floor((width - 4) / cols))
                                    cellHeight: Math.round(cellWidth * 0.62) + 38
                                    cacheBuffer: 400
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: (!window.titlebarPopup && pages.currentIndex === 4 && window.themesTab === 3)
                                        ? backend.wallhavenResults : []
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    // The next page arrives as the last row comes into view.
                                    onAtYEndChanged: {
                                        if (atYEnd && count > 0 && !backend.wallhavenLoading
                                                && backend.wallhavenPage < backend.wallhavenLastPage)
                                            window.searchWallhaven(backend.wallhavenPage + 1)
                                    }

                                    delegate: Item {
                                        id: wSlot
                                        required property var modelData
                                        width: wallhavenGrid.cellWidth
                                        height: wallhavenGrid.cellHeight
                                        readonly property bool downloading: backend.wallhavenDownloading.indexOf(modelData.id) >= 0

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.rightMargin: 10
                                            anchors.bottomMargin: 10
                                            radius: window.cardRadius
                                            color: wHover.hovered ? window.cardHoverFill : window.cardFill
                                            border.width: 1
                                            border.color: wHover.hovered ? Qt.alpha(theme.foreground, 0.28) : window.cardBorder
                                            clip: true
                                            HoverHandler { id: wHover }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                spacing: 0

                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: wSlot.modelData.colors.length > 0 ? wSlot.modelData.colors[0] : window.cardFill
                                                    }

                                                    Image {
                                                        anchors.fill: parent
                                                        source: wSlot.modelData.thumb
                                                        sourceSize: Qt.size(300, 200)
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: true
                                                    }

                                                    TapHandler {
                                                        enabled: !wSlot.downloading
                                                        onTapped: backend.downloadWallhaven(wSlot.modelData.id, true)
                                                    }
                                                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                                                    Rectangle {
                                                        visible: wSlot.modelData.downloaded || wSlot.downloading
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.margins: 6
                                                        radius: window.chipRadius
                                                        color: wSlot.downloading ? theme.accent : Qt.rgba(0, 0, 0, 0.68)
                                                        implicitWidth: wStatusLbl.implicitWidth + 10
                                                        implicitHeight: 18
                                                        RelayLabel {
                                                            id: wStatusLbl
                                                            anchors.centerIn: parent
                                                            text: wSlot.downloading ? qsTr("Downloading…") : qsTr("Downloaded")
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: wSlot.downloading ? theme.accentForeground : "#ffffff"
                                                        }
                                                    }

                                                    Rectangle {
                                                        anchors.top: parent.top
                                                        anchors.right: parent.right
                                                        anchors.margins: 6
                                                        radius: 4
                                                        color: Qt.rgba(0, 0, 0, 0.66)
                                                        implicitWidth: wStatsLbl.implicitWidth + 8
                                                        implicitHeight: 16
                                                        RelayLabel {
                                                            id: wStatsLbl
                                                            anchors.centerIn: parent
                                                            text: "♥ " + window.wallhavenCount(wSlot.modelData.favorites)
                                                                  + "   ◉ " + window.wallhavenCount(wSlot.modelData.views)
                                                            font.pixelSize: 9
                                                            color: "#ffffff"
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.leftMargin: 8
                                                    Layout.rightMargin: 6
                                                    Layout.preferredHeight: 36
                                                    spacing: 4

                                                    RelayLabel {
                                                        Layout.fillWidth: true
                                                        text: wSlot.modelData.resolution
                                                        font.pixelSize: 11
                                                        font.weight: Font.Medium
                                                        color: theme.foreground
                                                        elide: Text.ElideRight
                                                    }

                                                    ActionButton {
                                                        text: "↗"
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: qsTr("Open on wallhaven.cc")
                                                        ghost: true
                                                        buttonHeight: 24
                                                        leftPadding: 6
                                                        rightPadding: 6
                                                        implicitWidth: 28
                                                        onClicked: Qt.openUrlExternally(wSlot.modelData.url)
                                                    }

                                                    ActionButton {
                                                        visible: !wSlot.modelData.downloaded
                                                        text: "↓"
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: qsTr("Download")
                                                        buttonHeight: 24
                                                        leftPadding: 6
                                                        rightPadding: 6
                                                        implicitWidth: 28
                                                        enabled: !wSlot.downloading
                                                        onClicked: backend.downloadWallhaven(wSlot.modelData.id, false)
                                                    }

                                                    ActionButton {
                                                        text: qsTr("Set")
                                                        primary: true
                                                        buttonHeight: 24
                                                        leftPadding: 8
                                                        rightPadding: 8
                                                        implicitWidth: 44
                                                        enabled: !wSlot.downloading
                                                        onClicked: backend.downloadWallhaven(wSlot.modelData.id, true)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    footer: Item {
                                        width: wallhavenGrid.width
                                        height: backend.wallhavenLoading && wallhavenGrid.count > 0 ? 36 : 0
                                        RelayLabel {
                                            anchors.centerIn: parent
                                            visible: parent.height > 0
                                            text: qsTr("Loading more…")
                                            font.pixelSize: 11
                                            color: window.subtleForeground
                                        }
                                    }
                                }

                                // Downloaded grid
                                GridView {
                                    id: wallhavenLibraryGrid
                                    objectName: "wallhavenLibraryGrid"
                                    anchors.fill: parent
                                    clip: true
                                    visible: window.wallhavenView === "library" && count > 0
                                    readonly property int cols: window.isCompact ? 2 : 3
                                    cellWidth: Math.max(1, Math.floor((width - 4) / cols))
                                    cellHeight: Math.round(cellWidth * 0.62) + 38
                                    cacheBuffer: 400
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: (!window.titlebarPopup && pages.currentIndex === 4 && window.themesTab === 3)
                                        ? window.sortedWallhavenLibrary : []
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    delegate: Item {
                                        id: lSlot
                                        required property var modelData
                                        width: wallhavenLibraryGrid.cellWidth
                                        height: wallhavenLibraryGrid.cellHeight

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.rightMargin: 10
                                            anchors.bottomMargin: 10
                                            radius: window.cardRadius
                                            color: lSlot.modelData.active ? Qt.alpha(theme.accent, 0.14)
                                                : lHover.hovered ? window.cardHoverFill : window.cardFill
                                            border.width: lSlot.modelData.active ? 2 : 1
                                            border.color: lSlot.modelData.active ? theme.accent
                                                : lHover.hovered ? Qt.alpha(theme.foreground, 0.28) : window.cardBorder
                                            clip: true
                                            HoverHandler { id: lHover }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                spacing: 0

                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true

                                                    Image {
                                                        anchors.fill: parent
                                                        source: lSlot.modelData.fileUrl
                                                        sourceSize: Qt.size(320, 200)
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: true
                                                    }

                                                    TapHandler {
                                                        enabled: !lSlot.modelData.active
                                                        onTapped: backend.setBackground(lSlot.modelData.path)
                                                    }
                                                    HoverHandler { cursorShape: lSlot.modelData.active ? Qt.ArrowCursor : Qt.PointingHandCursor }

                                                    Rectangle {
                                                        visible: lSlot.modelData.active
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.margins: 6
                                                        radius: window.chipRadius
                                                        color: theme.accent
                                                        implicitWidth: lActiveLbl.implicitWidth + 10
                                                        implicitHeight: 18
                                                        RelayLabel {
                                                            id: lActiveLbl
                                                            anchors.centerIn: parent
                                                            text: qsTr("Active")
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: theme.accentForeground
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.leftMargin: 8
                                                    Layout.rightMargin: 6
                                                    Layout.preferredHeight: 36
                                                    spacing: 4

                                                    RelayLabel {
                                                        Layout.fillWidth: true
                                                        text: lSlot.modelData.resolution.length > 0
                                                                ? qsTr("%1 · %2").arg(lSlot.modelData.resolution).arg(window.wallhavenBytes(lSlot.modelData.fileSize))
                                                                : window.wallhavenBytes(lSlot.modelData.fileSize)
                                                        font.pixelSize: 11
                                                        font.weight: Font.Medium
                                                        color: theme.foreground
                                                        elide: Text.ElideRight
                                                    }

                                                    ActionButton {
                                                        text: "↗"
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: qsTr("Open on wallhaven.cc")
                                                        ghost: true
                                                        buttonHeight: 24
                                                        leftPadding: 6
                                                        rightPadding: 6
                                                        implicitWidth: 28
                                                        onClicked: Qt.openUrlExternally(lSlot.modelData.url)
                                                    }

                                                    ActionButton {
                                                        text: "✕"
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: qsTr("Delete")
                                                        danger: true
                                                        buttonHeight: 24
                                                        leftPadding: 6
                                                        rightPadding: 6
                                                        implicitWidth: 28
                                                        onClicked: window.deleteWallpaperWithUndo(lSlot.modelData.path)
                                                    }

                                                    ActionButton {
                                                        text: lSlot.modelData.active ? qsTr("Active") : qsTr("Set")
                                                        primary: !lSlot.modelData.active
                                                        buttonHeight: 24
                                                        leftPadding: 8
                                                        rightPadding: 8
                                                        enabled: !lSlot.modelData.active
                                                        onClicked: backend.setBackground(lSlot.modelData.path)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Loading / error / empty states
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    visible: window.wallhavenView === "browse"
                                        ? wallhavenGrid.count === 0
                                        : wallhavenLibraryGrid.count === 0

                                    RelayLabel {
                                        Layout.alignment: Qt.AlignHCenter
                                        horizontalAlignment: Text.AlignHCenter
                                        text: window.wallhavenView === "library"
                                            ? qsTr("No wallpapers downloaded for this theme yet")
                                            : backend.wallhavenLoading
                                                ? qsTr("Loading wallpapers from wallhaven.cc…")
                                                : backend.wallhavenError.length > 0
                                                    ? backend.wallhavenError
                                                    : window.wallhavenSearched ? qsTr("No matching wallpapers") : ""
                                        font.pixelSize: 13
                                        color: window.wallhavenView === "browse" && backend.wallhavenError.length > 0
                                            ? window.dangerColor : window.subtleForeground
                                    }

                                    ActionButton {
                                        Layout.alignment: Qt.AlignHCenter
                                        visible: window.wallhavenView === "browse" && !backend.wallhavenLoading
                                            && backend.wallhavenError.length > 0
                                        text: qsTr("Retry")
                                        primary: true
                                        onClicked: window.searchWallhaven(1)
                                    }

                                    ActionButton {
                                        Layout.alignment: Qt.AlignHCenter
                                        visible: window.wallhavenView === "library"
                                        text: qsTr("Browse wallhaven.cc")
                                        primary: true
                                        onClicked: window.wallhavenView = "browse"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Error banner
            Rectangle {
                Layout.fillWidth: true
                visible: backend.error.length > 0
                implicitHeight: errorLabel.implicitHeight + 14
                radius: window.controlRadius
                color: Qt.alpha(window.dangerColor, 0.14)
                border.width: 1
                border.color: Qt.alpha(window.dangerColor, 0.50)

                RelayLabel {
                    id: errorLabel
                    anchors.fill: parent
                    anchors.margins: 7
                    text: backend.error
                    color: window.dangerColor
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
            }

            // Footer hint strip (hidden in compact Super+Tab HUD)
            ColumnLayout {
                Layout.fillWidth: true
                visible: backend.showFooterHints && pages.currentIndex <= 1 && !window.hudMode
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: window.hairline
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Row {
                        visible: pages.currentIndex === 0 && window.cycling
                        spacing: 12
                        Row {
                            spacing: 4
                            Keycap { label: "← →"; compact: true }
                            RelayLabel { text: qsTr("Space"); font.pixelSize: 11; color: window.subtleForeground; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            spacing: 4
                            Keycap { label: "↑ ↓"; compact: true }
                            RelayLabel { text: qsTr("Frame"); font.pixelSize: 11; color: window.subtleForeground; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            spacing: 4
                            Keycap { label: "↵"; compact: true }
                            RelayLabel { text: qsTr("Focus"); font.pixelSize: 11; color: window.subtleForeground; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }

                    Row {
                        visible: pages.currentIndex === 0 && !window.cycling
                        spacing: 12
                        Row {
                            spacing: 4
                            Keycap { label: "↑ ↓"; compact: true }
                            RelayLabel { text: qsTr("Select"); font.pixelSize: 11; color: window.subtleForeground; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            spacing: 4
                            Keycap { label: "↵"; compact: true }
                            RelayLabel { text: qsTr("Switch"); font.pixelSize: 11; color: window.subtleForeground; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            visible: window.canSnap
                            spacing: 4
                            Keycap { label: "F4"; compact: true; accented: true }
                            RelayLabel { text: qsTr("Snap"); font.pixelSize: 11; color: theme.accentText; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }

                    Row {
                        visible: pages.currentIndex === 1
                        spacing: 6
                        RelayLabel {
                            text: qsTr("Current shortcut: %1").arg(backend.shortcut)
                            font.pixelSize: 11
                            color: window.subtleForeground
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Row {
                        spacing: 4
                        Keycap { label: "Esc"; compact: true }
                        RelayLabel {
                            text: pages.currentIndex === 0 ? qsTr("Close") : qsTr("Back")
                            font.pixelSize: 11
                            color: window.subtleForeground
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        // Titlebar Snap Dropdown Content (386 x 224) — unfolds from top edge like origami paper
        ColumnLayout {
            id: dropdownContent
            anchors.fill: parent
            anchors.margins: window.width >= 155 ? 12 : 4
            spacing: window.width >= 155 ? 8 : 3
            visible: window.titlebarPopup
            transformOrigin: Item.Top
            transform: Rotation {
                id: dropdownFoldRot
                origin.x: dropdownContent.width * 0.5
                origin.y: 0
                axis { x: 1; y: 0; z: 0 }
                angle: 0
            }

            ParallelAnimation {
                id: dropdownReveal
                NumberAnimation {
                    target: dropdownFoldRot
                    property: "angle"
                    from: window.motion(1) > 0 ? -18 : 0
                    to: 0
                    duration: window.motion(Ix.short)
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: dropdownContent
                    property: "opacity"
                    from: window.motion(1) > 0 ? 0.55 : 1
                    to: 1
                    duration: window.motion(Ix.short)
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: dropdownContent
                    property: "scale"
                    from: window.motion(1) > 0 ? 0.96 : 1
                    to: 1
                    duration: window.motion(Ix.short)
                    easing.type: Easing.OutCubic
                }
            }
            LayoutMirroring.enabled: window.rightToLeft
            LayoutMirroring.childrenInherit: true

            RelayLabel {
                Layout.fillWidth: true
                text: qsTr("Snap layouts")
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            SnapLayouts {
                id: popupChoices
                objectName: "popupChoices"
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
            RelayLabel {
                Layout.fillWidth: true
                visible: backend.error.length > 0
                text: backend.error
                color: window.dangerColor
                wrapMode: Text.WordWrap
            }
        }
    }


    // Undo toast: reversible destructive actions happen at once and offer
    // Undo (Ctrl+Z) for Ix.undoMs instead of asking first.
    Rectangle {
        id: undoToast
        objectName: "undoToast"
        readonly property bool shown: window.undoText.length > 0
        parent: Overlay.overlay
        z: 100
        width: toastRow.implicitWidth + 28
        height: 44
        x: (parent.width - width) / 2
        y: parent.height - height - 20 + (shown ? 0 : 10)
        radius: window.uiRadius + 2
        color: theme.background
        border.width: 1
        border.color: Qt.alpha(theme.foreground, 0.22)
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Accessible.role: Accessible.AlertMessage
        Accessible.name: window.undoText
        Behavior on opacity { NumberAnimation { duration: window.motion(undoToast.shown ? Ix.short : Ix.exit(Ix.short)); easing.type: undoToast.shown ? Easing.OutCubic : Easing.InCubic } }
        Behavior on y { NumberAnimation { duration: window.motion(undoToast.shown ? Ix.medium : Ix.exit(Ix.short)); easing.type: undoToast.shown ? Easing.OutBack : Easing.InCubic; easing.overshoot: Ix.foldOvershoot } }

        RowLayout {
            id: toastRow
            anchors.centerIn: parent
            spacing: 12
            RelayLabel {
                text: window.undoText
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            ActionButton {
                text: qsTr("Undo")
                hint: "Ctrl+Z"
                active: true
                buttonHeight: 28
                onClicked: window.finishUndo(false)
            }
        }

        // Time left before the action is final.
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: parent.radius
            anchors.bottomMargin: 1
            height: 2
            radius: 1
            color: Qt.alpha(theme.accent, 0.7)
            width: 0
            NumberAnimation on width {
                id: undoCountdown
                running: false
                duration: Ix.undoMs
            }
            Connections {
                target: undoTimer
                function onRunningChanged() {
                    undoCountdown.stop()
                    if (undoTimer.running && window.motion(1) > 0) {
                        undoCountdown.from = undoToast.width - undoToast.radius * 2
                        undoCountdown.to = 0
                        undoCountdown.start()
                    }
                }
            }
        }
    }

    Dialog {
        id: help
        implicitWidth: 440
        width: Math.min(440, window.width - 32)
        objectName: "help"
        anchors.centerIn: parent
        title: qsTr("Keyboard shortcuts")
        modal: true
        focus: true
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: window.motion(1) > 0 ? 0.0 : 1.0; to: 1.0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: window.motion(1) > 0 ? Ix.foldFrom : 1.0; to: 1.0; duration: window.motion(Ix.medium); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: window.motion(Ix.exit(Ix.short)); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: window.motion(1) > 0 ? 0.97 : 1.0; duration: window.motion(Ix.exit(Ix.short)); easing.type: Easing.InCubic }
            }
        }
        background: Rectangle {
            radius: theme.radius
            color: theme.background
            border.color: Qt.alpha(theme.foreground, 0.28)
            border.width: 1
        }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.45) }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: window.rightToLeft
            LayoutMirroring.childrenInherit: true
            alignment: Qt.AlignRight
            background: Item {}
            ActionButton { text: qsTr("Close"); onClicked: help.close() }
        }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: window.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 8

            Repeater {
                model: [
                    { keys: backend.shortcutParts(backend.shortcut), desc: qsTr("Open frame switcher"), chord: true },
                    { keys: backend.searchShortcut.length > 0 ? backend.shortcutParts(backend.searchShortcut) : [], desc: qsTr("Quick search shortcut"), chord: true },
                    { keys: ["F2"], desc: qsTr("Settings"), chord: false },
                    { keys: ["F3"], desc: qsTr("Spaces"), chord: false },
                    { keys: ["F4"], desc: qsTr("Snap layouts"), chord: false },
                    { keys: ["F5"], desc: qsTr("Displays"), chord: false },
                    { keys: ["F6"], desc: qsTr("Themes"), chord: false },
                    { keys: ["←", "→"], desc: qsTr("Switch space in cycle mode"), chord: false },
                    { keys: ["↑", "↓"], desc: qsTr("Move selection"), chord: false },
                    { keys: ["Esc"], desc: qsTr("Back or close"), chord: false }
                ]
                delegate: RowLayout {
                    required property var modelData
                    visible: modelData.keys.length > 0
                    Layout.fillWidth: true
                    spacing: 10

                    RelayLabel {
                        Layout.fillWidth: true
                        text: modelData.desc
                        font.pixelSize: 12
                    }
                    ChordPreview {
                        parts: modelData.keys
                        compact: true
                        joinWithPlus: modelData.chord
                    }
                }
            }
        }
    }
}
