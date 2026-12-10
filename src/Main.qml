import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "Interaction.js" as Ix
import "MarkLight.js" as Ml
import "components"
import "pages"

ApplicationWindow {
    id: window

    // Items that live in the page files, under the names the functions below use.
    property alias hudStrip: workspacesPage.hudStrip
    property alias searchField: workspacesPage.searchField
    property alias workspacePicker: workspacesPage.workspacePicker
    property alias results: workspacesPage.results
    property alias mainShortcutEditor: settingsPage.mainShortcutEditor
    property alias searchShortcutEditor: settingsPage.searchShortcutEditor
    property alias spotlightShortcutEditor: settingsPage.spotlightShortcutEditor
    property alias arrangementCanvas: displaysPage.arrangementCanvas
    property alias themeSearchField: themesPage.themeSearchField
    property alias discoverSearchField: themesPage.discoverSearchField
    property alias wallhavenSearchField: themesPage.wallhavenSearchField
    property bool titlebarPopup: false
    property bool initialCycling: false
    property bool appIconsEnabled: false
    property bool motionEnabled: true
    // Full: every token as written. Reduced: nothing moves, but fold and
    // crease still fade, so a change is never silent. Off: all instant.
    function motion(ms) { return motionEnabled && backend.motion === "full" ? ms : 0 }
    function fade(ms) {
        if (!motionEnabled || backend.motion === "off") return 0
        return backend.motion === "reduced" ? Ix.reducedFade : ms
    }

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

    readonly property int preferredWidth: isCompact ? 900 : isSpacious ? 1080 : 980
    // Tiles across in the theme and wallpaper galleries, from the tile size chosen.
    readonly property int galleryColumns: backend.galleryView === "large" ? 2 : backend.galleryView === "small" ? 4 : 3
    readonly property int preferredHeight: isCompact ? 620 : isSpacious ? 740 : 680
    readonly property bool hudMode: !titlebarPopup && cycling && pages.currentIndex === 0
    readonly property int screenW: Screen.width > 0 ? Screen.width : 1920
    readonly property int screenH: Screen.height > 0 ? Screen.height : 1080
    readonly property int hudWidth: Math.min(Math.max(460, Math.min(6, Math.max(3, visibleResults.length)) * 144 + 44), screenW * 0.80)
    readonly property int hudHeight: 214

    // The window's size, from the density, the same on every page. Hyprland keeps
    // a floating window at the size it opened at, so each new size is asked
    // of it once things have settled.
    property int fitWidth: Math.min(preferredWidth, screenW * 0.90)
    property int fitHeight: Math.min(preferredHeight, screenH * 0.88)
    // While shown, a new size goes to Hyprland, which animates the window to
    // it; the app follows the window as it changes instead of jumping ahead
    // and being cut off. The bound size catches up once that has settled.
    function refitWindow() {
        if (titlebarPopup || hudMode)
            return
        const w = preferredWidth
        const nextW = Math.round(Math.min(w, screenW * 0.92))
        const nextH = Math.round(Math.min(preferredHeight, screenH * 0.88))
        const target = settleFitTimer.running ? pendingFit : Qt.size(fitWidth, fitHeight)
        if (nextW === target.width && nextH === target.height)
            return
        if (visible && !startHidden) {
            backend.fitAppWindow(nextW, nextH)
            pendingFit = Qt.size(nextW, nextH)
            settleFitTimer.restart()
        } else {
            fitWidth = nextW
            fitHeight = nextH
        }
    }
    property size pendingFit: Qt.size(0, 0)
    Timer {
        id: settleFitTimer
        interval: 450
        onTriggered: {
            window.fitWidth = window.pendingFit.width
            window.fitHeight = window.pendingFit.height
        }
    }
    Timer { id: refitTimer; interval: 0; onTriggered: window.refitWindow() }
    onPreferredWidthChanged: refitTimer.restart()
    onPreferredHeightChanged: refitTimer.restart()
    onVisibleChanged: if (visible) refitTimer.restart()

    width: titlebarPopup ? 386 : hudMode ? hudWidth : fitWidth
    height: titlebarPopup ? 224 : hudMode ? hudHeight : fitHeight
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
    readonly property color subtleForeground: theme.subtleText
    readonly property color dangerColor: theme.dangerText
    readonly property color successColor: theme.colors.green || "#9ece6a"

    property int selectedWorkspaceId: 0
    property int selectedSpaceFilter: 0
    property string selectedMonitorName: ""
    property var draftMonitors: []
    property bool draftDirty: false
    property string draftDisplayMode: "extend"
    property bool applyBarToAll: true
    property bool applyDockToAll: true
    property int settingsTab: 0
    property int themesTab: 0
    // Bar & Dock is one rail entry with two tabs; it reopens the last one.
    property int lastBarDockTab: 0
    onThemesTabChanged: if (themesTab === 0 || themesTab === 4) lastBarDockTab = themesTab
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

    // Safe apply (plan §6): a risky change is already live; Keep makes it
    // stay, and Revert, Esc, Ctrl+Z or the timeout put it back.
    property bool safeApply: false
    property int safeSecondsLeft: 0

    function offerUndo(text, commit, revert) {
        finishUndo(true)
        undoCommit = commit
        undoRevert = revert
        undoText = text
        undoTimer.interval = Ix.undoMs
        undoTimer.restart()
    }
    function applySafely(text, revert) {
        finishUndo(true)
        undoCommit = null
        undoRevert = revert
        undoText = text
        safeApply = true
        safeSecondsLeft = Math.round(Ix.safeApplyMs / 1000)
        undoTimer.interval = Ix.safeApplyMs
        undoTimer.restart()
        safeTick.restart()
    }
    function finishUndo(commit) {
        undoTimer.stop()
        safeTick.stop()
        const done = commit ? undoCommit : undoRevert
        undoText = ""
        undoCommit = null
        undoRevert = null
        safeApply = false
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
    property string pendingRemoveBackgroundPath: ""
    function removeBackgroundWithUndo(path) {
        finishUndo(true)
        pendingRemoveBackgroundPath = path
        offerUndo(qsTr("Wallpaper removed"),
                  () => { backend.removeBackground(path); if (pendingRemoveBackgroundPath === path) pendingRemoveBackgroundPath = "" },
                  () => { if (pendingRemoveBackgroundPath === path) pendingRemoveBackgroundPath = "" })
    }
    property bool showInstallThemeRow: false
    property string pendingRemoveThemeSlug: ""
    function removeThemeWithUndo(slug, name) {
        finishUndo(true)
        pendingRemoveThemeSlug = slug
        offerUndo(qsTr("Removed %1").arg(name),
                  () => { backend.removeTheme(slug); if (pendingRemoveThemeSlug === slug) pendingRemoveThemeSlug = "" },
                  () => { if (pendingRemoveThemeSlug === slug) pendingRemoveThemeSlug = "" })
    }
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
    // An undo offer commits when it runs out; a safe apply reverts.
    Timer { id: undoTimer; interval: Ix.undoMs; onTriggered: window.finishUndo(!window.safeApply) }
    Timer { id: safeTick; interval: 1000; repeat: true; onTriggered: window.safeSecondsLeft = Math.max(0, window.safeSecondsLeft - 1) }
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

    // A section picked on the folio rail.
    function openSection(page, key) {
        if (page === "settings") {
            const index = ["shortcuts", "advanced"].indexOf(key)
            confirmRemoveOmagami = false
            if (pages.currentIndex !== 1)
                showSettingsTab(index)
            else {
                stopRecording()
                backend.clearError()
                settingsTab = Math.max(0, index)
            }
        } else if (page === "themes") {
            if (pages.currentIndex !== 4)
                showThemes()
            if (key === "bardock") {
                if (themesTab !== 0 && themesTab !== 4) {
                    if (lastBarDockTab === 4) openThemeDock()
                    else openThemeBar()
                }
            }
            else if (key === "bar") openThemeBar()
            else if (key === "dock") openThemeDock()
            else if (key === "glass") openThemeTab(5)
            else if (key === "behavior") openThemeTab(6)
            else if (key === "installed" || key === "theme") openInstalledThemes()
            else if (key === "discover") openDiscoverThemes()
            else openWallhaven()
        }
    }

    function showSettingsTab(tabIndex) {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        settingsTab = (tabIndex >= 0 && tabIndex <= 1) ? tabIndex : 0
        mainShortcutEditor.syncFromBackend()
        searchShortcutEditor.syncFromBackend()
        spotlightShortcutEditor.syncFromBackend()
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

    function showHome() {
        stopRecording()
        cycling = false
        pendingCycleSteps = 0
        backend.clearError()
        backend.refreshThemes()
        pages.currentIndex = 5
        homePage.forceActiveFocus()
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
        if (force) {
            applyBarToAll = backend.barsSynced
            applyDockToAll = backend.dock.synced !== false
        }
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
        else if (themesTab === 3)
            openWallhaven()
        else
            themesPage.forceActiveFocus()
    }

    function openThemeBar() {
        themesTab = 0
        backend.clearError()
        syncDraftMonitors(false)
        themesPage.forceActiveFocus()
    }

    function openThemeDock() {
        themesTab = 4
        backend.clearError()
        syncDraftMonitors(false)
        themesPage.forceActiveFocus()
    }

    // Glass (5) and Behavior (6): settings pages with nothing to load first.
    function openThemeTab(index) {
        themesTab = index
        backend.clearError()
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
            if (t.slug === pendingRemoveThemeSlug || t.hidden)
                return false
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
        if (window.fade(1) <= 0)
            return
        const dir = toSlot >= fromSlot ? 1 : -1
        pages.foldStartAngle = window.motion(1) > 0 ? (window.rightToLeft ? -dir : dir) * 6.5 : 0
        pageUnfoldAnim.restart()
        if (window.motion(1) > 0)
            creaseSheenAnim.restart()
    }

    function navSlotForPage(pageIndex) {
        if (pageIndex === 5) return -1
        if (pageIndex === 0) return 0
        if (pageIndex === 3) return 1
        if (pageIndex === 4) return 2
        if (pageIndex === 1) return 3
        return 4
    }

    Component.onCompleted: {
        if (!titlebarPopup) {
            showSearch()
            if (window.fade(1) > 0)
                shellUnfoldAnim.restart()
            if (window.motion(1) > 0) {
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
        function onSpotlightShortcutChanged() { spotlightShortcutEditor.syncFromBackend() }
    }

    function switchSubTab(index) {
        stopRecording()
        backend.clearError()
        window.confirmRemoveOmagami = false
        if (pages.currentIndex === 1 && index >= 0 && index <= 1) {
            window.settingsTab = index
            if (index === 0) mainShortcutEditor.focusInput()
        } else if (pages.currentIndex === 4 && index >= 0 && index <= 6) {
            window.themesTab = index
            if (index === 0 || index >= 4) {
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

    // The F-keys follow the folio rail, top to bottom: F1 Spaces, F2 Displays,
    // F3 Themes, F4 Settings. Pressing the open page's key again goes back.
    Shortcut {
        sequence: "F1"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 0 && workspacePicker.activeFocus ? window.showSearch() : window.showWorkspaces()
    }
    Shortcut {
        sequence: "F2"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 3 ? window.showSearch() : window.showDisplays()
    }
    Shortcut {
        sequence: "F3"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 4 ? window.showSearch() : window.showThemes()
    }
    Shortcut {
        sequence: "F4"
        enabled: !window.titlebarPopup && !help.opened && !window.recordingShortcut
        onActivated: pages.currentIndex === 1 ? window.showSearch() : window.showSettings()
    }
    Shortcut {
        sequence: "F5"
        enabled: !window.titlebarPopup && !help.opened && pages.currentIndex === 0 && window.canSnap && !window.recordingShortcut
        onActivated: window.showSnap(results.currentIndex)
    }
    Shortcut { sequence: "F6"; enabled: !window.titlebarPopup && !window.recordingShortcut; onActivated: { if (help.opened) { help.close(); return } if (window.hudMode) window.openSearch(); help.open() } }
    Shortcut {
        sequence: "Escape"
        enabled: !help.opened && !window.recordingShortcut
        onActivated: {
            if (window.safeApply) {
                window.finishUndo(false)
            } else if (backend.previewActive) {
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
    Shortcut { sequence: "Ctrl+Q"; enabled: !window.recordingShortcut; onActivated: window.close() }
    Shortcut { sequence: "Ctrl+W"; enabled: !window.recordingShortcut; onActivated: window.close() }
    Shortcut { sequence: "Ctrl+1"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(pages.currentIndex === 4 ? 1 : 0) }
    Shortcut { sequence: "Ctrl+2"; enabled: !window.titlebarPopup && (pages.currentIndex === 1 || pages.currentIndex === 4) && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(pages.currentIndex === 4 ? 0 : 1) }
    // Desktop, in the rail's order: Theme, Bar, Dock, Glass, Behavior.
    Shortcut { sequence: "Ctrl+3"; enabled: !window.titlebarPopup && pages.currentIndex === 4 && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(4) }
    Shortcut { sequence: "Ctrl+4"; enabled: !window.titlebarPopup && pages.currentIndex === 4 && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(5) }
    Shortcut { sequence: "Ctrl+5"; enabled: !window.titlebarPopup && pages.currentIndex === 4 && !window.recordingShortcut && !help.opened; onActivated: window.switchSubTab(6) }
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













    Rectangle {
        id: shell
        anchors.fill: parent
        // Hyprland clips the window to `rounding` with an anti-aliased edge that
        // eats the outermost pixel at each corner. Curving our edge line one
        // pixel tighter keeps it inside that clip so the corners stay unbroken.
        radius: theme.radius > 0 ? theme.radius + 1 : 0
        color: theme.background
        gradient: backend.glass ? frost : null
        // With a border, Hyprland draws it outside the window, as it does for
        // every app; without one, a hairline keeps the edge readable.
        border.color: Qt.alpha(theme.foreground, window.titlebarPopup ? 0.24 : (theme.light ? 0.18 : 0.24))
        border.width: theme.borderSize > 0 ? 0 : 1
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
                from: window.fade(1) > 0 ? 0.0 : 1.0
                to: 1.0
                duration: window.fade(Ix.short)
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
                    property real glassPhase: 0.0 // the glass mark turns at the wallpaper's pace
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
                            // The glass turns with the wallpaper: not at all while theme animations are paused or past the boot intro
                            const glassIdle = backend.themeAnimationMode === "all" ? 0.22 : 0.0
                            origamiEmblem.glassPhase = (origamiEmblem.glassPhase + (glassIdle + origamiEmblem.spinBoost) * dt) % (Math.PI * 2.0)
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

                    // Under the Omagami Prism theme the mark is the wallpaper's
                    // glass in the light it is showing (GlassMark.qml), fading
                    // over when the light changes, as the wallpaper does.
                    readonly property string markLight: Ml.lightName(theme.markLight)
                    property string markFrom: ""
                    property string markTo: ""
                    property real markMix: 1
                    readonly property real opal: Ml.opalShare(markFrom, markTo, markMix)
                    onMarkLightChanged: {
                        markFrom = markMix < 0.5 ? markFrom : markTo
                        markTo = markLight
                        markMix = 0
                        markFade.restart()
                    }
                    Component.onCompleted: {
                        markFade.stop()
                        markFrom = markLight
                        markTo = markLight
                        markMix = 1
                    }
                    onOpalChanged: emblemCanvas.requestPaint()
                    NumberAnimation {
                        id: markFade
                        target: origamiEmblem
                        property: "markMix"
                        from: 0
                        to: 1
                        duration: window.motion(Ix.lightFade)
                    }

                    readonly property color accentCol: theme.accent
                    readonly property color fgCol: theme.foreground
                    readonly property color bgCol: theme.background
                    onAccentColChanged: emblemCanvas.requestPaint()
                    onFgColChanged: emblemCanvas.requestPaint()
                    onBgColChanged: emblemCanvas.requestPaint()

                    GlassMark {
                        anchors.fill: parent
                        light: origamiEmblem.markFrom
                        sheets: theme.markSheets
                        turn: origamiEmblem.glassPhase
                        opacity: origamiEmblem.markFrom === origamiEmblem.markTo ? 0 : 1 - origamiEmblem.markMix
                        scale: 1.0 + origamiEmblem.flashBoost * 0.055
                    }
                    GlassMark {
                        anchors.fill: parent
                        light: origamiEmblem.markTo
                        sheets: theme.markSheets
                        turn: origamiEmblem.glassPhase
                        opacity: origamiEmblem.markMix
                        scale: 1.0 + origamiEmblem.flashBoost * 0.055
                    }

                    Canvas {
                        id: emblemCanvas
                        anchors.fill: parent
                        opacity: origamiEmblem.opal
                        visible: opacity > 0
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

                            // The iridescent opal (MarkLight.js)
                            const iridStops = Ml.iridescent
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
                    Pressable {
                        name: qsTr("Killed")
                        description: qsTr("Omagami is switched off. Open Advanced settings to turn it back on")
                        onActivated: window.showSettingsTab(1)
                    }
                }
                Item { Layout.fillWidth: true }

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

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: window.sectionSpacing

            FolioRail {
                id: folio
                objectName: "folio"
                // Home is its own way in to everything, so it shows without the rail.
                visible: !window.hudMode && !window.titlebarPopup && pages.currentIndex !== 2 && pages.currentIndex !== 5
                Layout.fillHeight: true
                Layout.topMargin: window.sectionSpacing
                currentPage: pages.currentIndex === 5 ? "home"
                           : pages.currentIndex === 0 ? "spaces"
                           : pages.currentIndex === 3 ? "displays"
                           : pages.currentIndex === 4 ? "themes" : "settings"
                currentSection: pages.currentIndex === 1 ? ["shortcuts", "advanced"][window.settingsTab]
                              : pages.currentIndex === 4 ? ["bardock", "theme", "theme", "theme", "bardock", "glass", "behavior"][window.themesTab] : ""
                pages: [
                    { key: "home", label: qsTr("Home") },
                    { key: "spaces", label: qsTr("Spaces"), keys: "F1" },
                    { key: "displays", label: qsTr("Displays"), keys: "F2" },
                    { key: "themes", label: qsTr("Desktop"), keys: "F3", sectionsObjectName: "themesTabBar", sections: [
                        { key: "theme", label: qsTr("Theme"), badge: backend.themes.length, objectName: "themesSectionTheme" },
                        { key: "bardock", label: qsTr("Bar & Dock"), objectName: "themesSectionBarDock" },
                        { key: "glass", label: qsTr("Glass"), objectName: "themesSectionGlass" },
                        { key: "behavior", label: qsTr("Behavior"), objectName: "themesSectionBehavior" }
                    ] },
                    { key: "settings", label: qsTr("Settings"), keys: "F4", sectionsObjectName: "settingsSections", sections: [
                        { key: "shortcuts", label: qsTr("Shortcuts"), objectName: "settingsTabShortcuts" },
                        { key: "advanced", label: qsTr("Advanced"), objectName: "settingsTabAdvanced" }
                    ] }
                ]
                onPagePicked: function(key) {
                    if (key === "home") window.showHome()
                    else if (key === "spaces") window.openSearch()
                    else if (key === "displays") window.showDisplays()
                    else if (key === "themes") window.showThemes()
                    else window.showSettings()
                }
                onSectionPicked: function(page, key) { window.openSection(page, key) }
            }

            // Hairline between the folio and the page.
            Rectangle {
                visible: folio.visible
                Layout.fillHeight: true
                implicitWidth: 1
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
                        from: window.fade(1) > 0 ? 0.72 : 1.0
                        to: 1.0
                        duration: window.fade(Ix.short)
                        easing.type: Easing.OutCubic
                    }
                }

                WorkspacesPage { id: workspacesPage }

                SettingsPage { id: settingsPage }

                // Page 2: Snap Layouts
                SnapLayouts { id: snapPage }

                DisplaysPage { id: displaysPage }

                ThemesPage { id: themesPage }

                // Page 5: Home, where Omagami opens.
                HomePage { id: homePage }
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
                            Keycap { label: "F5"; compact: true; accented: true }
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
                    from: window.fade(1) > 0 ? 0.55 : 1
                    to: 1
                    duration: window.fade(Ix.short)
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
                text: window.safeApply
                    ? qsTr("%1 · reverting in %2 s").arg(window.undoText).arg(window.safeSecondsLeft)
                    : window.undoText
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            ActionButton {
                objectName: "undoButton"
                visible: !window.safeApply
                text: qsTr("Undo")
                hint: "Ctrl+Z"
                active: true
                buttonHeight: 28
                onClicked: window.finishUndo(false)
            }
            ActionButton {
                objectName: "safeRevertButton"
                visible: window.safeApply
                text: qsTr("Revert")
                hint: "Esc"
                buttonHeight: 28
                onClicked: window.finishUndo(false)
            }
            ActionButton {
                objectName: "safeKeepButton"
                visible: window.safeApply
                text: qsTr("Keep")
                primary: true
                buttonHeight: 28
                onClicked: window.finishUndo(true)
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
                duration: undoTimer.interval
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
                NumberAnimation { property: "opacity"; from: window.fade(1) > 0 ? 0.0 : 1.0; to: 1.0; duration: window.fade(Ix.short); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: window.motion(1) > 0 ? Ix.foldFrom : 1.0; to: 1.0; duration: window.motion(Ix.medium); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: window.fade(Ix.exit(Ix.short)); easing.type: Easing.InCubic }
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
                    { keys: backend.spotlightShortcut.length > 0 ? backend.shortcutParts(backend.spotlightShortcut) : [], desc: qsTr("Spotlight"), chord: true },
                    { keys: ["F1"], desc: qsTr("Spaces"), chord: false },
                    { keys: ["F2"], desc: qsTr("Displays"), chord: false },
                    { keys: ["F3"], desc: qsTr("Desktop"), chord: false },
                    { keys: ["F4"], desc: qsTr("Settings"), chord: false },
                    { keys: ["F5"], desc: qsTr("Snap layouts"), chord: false },
                    { keys: ["F6"], desc: qsTr("Help"), chord: false },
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
