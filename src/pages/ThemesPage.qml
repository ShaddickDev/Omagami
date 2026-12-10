import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Page 4: Theme Manager, Theme Animations & Bar
ColumnLayout {
    property alias themeSearchField: themeSearchField
    property alias discoverSearchField: discoverSearchField
    property alias wallhavenSearchField: wallhavenSearchField
    id: themesPage
    objectName: "themesPage"
    spacing: window.cardSpacing

    // Which Bar title card is open (one at a time); "" = all folded.
    property string openFold: "style"

    readonly property var selectedLive: window.selectedLiveMonitor()
    readonly property var selectedBar: selectedLive ? selectedLive.bar : null
    // Omagami bar, Default bar, or the Omagami bar running as the Island.
    readonly property string barMode: backend.activeBarId === "omagami.bar"
        ? (backend.barVariant === "island" ? "island" : "omagami") : "default"

    // A theme install runs in the background; it shows here, on every tab,
    // with a way out (plan §4.5).
    Rectangle {
        objectName: "themeInstallBar"
        visible: backend.themeInstalling
        Layout.fillWidth: true
        implicitHeight: installBarRow.implicitHeight + 16
        radius: window.cardRadius
        color: window.cardFill
        border.width: 1
        border.color: window.cardBorder
        RowLayout {
            id: installBarRow
            anchors.fill: parent
            anchors.margins: 8
            anchors.leftMargin: 12
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RelayLabel {
                    Layout.fillWidth: true
                    text: backend.themeBusySlug.length > 0 && backend.themeBusySlug !== "__install__"
                        ? qsTr("Installing %1…").arg(backend.themeBusySlug) : qsTr("Installing theme…")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                ProgressStrip { Layout.fillWidth: true }
            }
            ActionButton {
                objectName: "cancelThemeInstallButton"
                text: qsTr("Cancel")
                buttonHeight: 28
                onClicked: backend.cancelThemeInstall()
            }
        }
    }

    // Theme has three views (your themes, more from omarchytheme.com, and
    // wallpapers from wallhaven.cc), switched here rather than in the rail.
    SegmentedBar {
        id: themeViews
        objectName: "themeViewsBar"
        visible: window.themesTab >= 1 && window.themesTab <= 3
        Layout.fillWidth: true
        variant: "tabs"
        currentId: ["", "installed", "discover", "wallhaven"][window.themesTab] || ""
        items: [
            { key: "installed", label: qsTr("Installed") },
            { key: "discover", label: qsTr("Discover") },
            { key: "wallhaven", label: qsTr("Wallpapers") }
        ]
        onPicked: function(value) { window.openSection("themes", value) }
    }

    // Bar and Dock share one rail entry, and switch here.
    SegmentedBar {
        id: barDockViews
        objectName: "barDockViewsBar"
        visible: window.themesTab === 0 || window.themesTab === 4
        Layout.fillWidth: true
        variant: "tabs"
        currentId: window.themesTab === 4 ? "dock" : "bar"
        items: [
            { key: "bar", label: qsTr("Bar") },
            { key: "dock", label: qsTr("Dock") }
        ]
        onPicked: function(value) { window.openSection("themes", value) }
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
            if (window.fade(1) > 0 && currentIndex !== lastTab) {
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
            NumberAnimation { target: themesStack; property: "opacity"; from: window.fade(1) > 0 ? 0.76 : 1.0; to: 1.0; duration: window.fade(Ix.short); easing.type: Easing.OutCubic }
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

                // The bar's state, shared by the sections below.
                QtObject {
                    id: barState
                    readonly property bool omagami: backend.activeBarId === "omagami.bar" && !!themesPage.selectedLive
                    readonly property bool multi: backend.monitors.length > 1
                    readonly property bool synced: window.applyBarToAll && backend.barsSynced
                    readonly property bool barOn: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true
                    readonly property bool island: themesPage.barMode === "island"
                    // The slider's value while it is being dragged; -1 when not.
                    property int dragWidth: -1
                    readonly property string widthKey: island ? "islandWidth" : "width"
                    readonly property int savedWidth: !themesPage.selectedBar ? (island ? 0 : 100)
                        : island ? (Number(themesPage.selectedBar.islandWidth) || 0)
                        : (Number(themesPage.selectedBar.width) || 100)

                    function commitWidth() {
                        if (dragWidth < 0 || !themesPage.selectedLive)
                            return
                        const name = themesPage.selectedLive.name
                        backend.setMonitorBarSetting(name, widthKey, dragWidth, synced)
                        backend.previewBarWidth(name, synced, -1)
                        dragWidth = -1
                    }
                }

                // Page title, then the one choice everything else depends on,
                // always open.
                SettingsCard {
                    RelayLabel {
                        text: qsTr("Bar")
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                    }
                    SpecimenPicker {
                        name: qsTr("Status bar")
                        objectName: "barModeSelector"
                        Layout.fillWidth: true
                        currentId: themesPage.barMode === "default" ? "default" : "omagami"
                        items: [
                            { key: "default", label: qsTr("Default"), glyph: "bar-default" },
                            { key: "omagami", label: qsTr("Omagami"), glyph: "bar-omagami" }
                        ]
                        onPicked: function(value) {
                            if (value === "default" && themesPage.barMode !== "default")
                                backend.activateDefaultBar()
                            else if (value === "omagami" && themesPage.barMode === "default")
                                backend.activateOmagamiBar()
                        }
                    }
                }

                // The Omagami bar's menus, and the Island's sub-menu under Style.

                FoldCard {
                    visible: barState.omagami
                    title: qsTr("Style")
                    glyph: barState.island ? "bar-island" : "style-pill"
                    summary: barState.island ? qsTr("Island") : qsTr("Pill")
                    expanded: themesPage.openFold === "style"
                    onToggled: function(open) { themesPage.openFold = open ? "style" : "" }
                        SpecimenPicker {
                            name: qsTr("Style")
                            objectName: "barStyleSelector"
                            dense: true
                            Layout.fillWidth: true
                            currentId: barState.island ? "island" : "pill"
                            items: [
                                { key: "island", label: qsTr("Island"), glyph: "bar-island" },
                                { key: "pill", label: qsTr("Pill"), glyph: "style-pill" }
                            ]
                            onPicked: function(value) {
                                if (value === "island" && !barState.island)
                                    backend.activateIslandBar()
                                else if (value === "pill" && barState.island)
                                    backend.activateOmagamiBar()
                            }
                        }
                }

                FoldCard {
                    visible: barState.omagami && barState.island
                    objectName: "islandOptions"
                    depth: 1
                    title: qsTr("Control centre")
                    readonly property string unfold: backend.islandOptions.unfold || "hover"
                    summary: ({ hover: qsTr("On hover"), click: qsTr("On click"), off: qsTr("Never") })[unfold]
                    expanded: themesPage.openFold === "island"
                    onToggled: function(open) { themesPage.openFold = open ? "island" : "" }
                        DetentPicker {
                            name: qsTr("Control centre")
                            objectName: "islandUnfold"
                            Layout.fillWidth: true
                            currentId: backend.islandOptions.unfold || "hover"
                            items: [
                                { key: "hover", label: qsTr("On hover") },
                                { key: "click", label: qsTr("On click") },
                                { key: "off", label: qsTr("Never") }
                            ]
                            onPicked: function(value) { backend.setIslandOption("unfold", value) }
                        }
                    SettingToggleRow {
                        title: qsTr("Live activity")
                        checked: backend.islandOptions.activity !== false
                        onToggled: function(v) { backend.setIslandOption("activity", v) }
                    }
                }

                FoldCard {
                    visible: barState.omagami
                    enabled: barState.barOn
                    title: qsTr("Position")
                    readonly property string pos: themesPage.selectedBar ? (themesPage.selectedBar.position || "top") : "top"
                    glyph: "edge-" + pos
                    summary: ({ top: qsTr("Top"), bottom: qsTr("Bottom"), left: qsTr("Left"), right: qsTr("Right") })[pos]
                    expanded: themesPage.openFold === "position"
                    onToggled: function(open) { themesPage.openFold = open ? "position" : "" }
                        SpecimenPicker {
                            name: qsTr("Bar position")
                            dense: true
                            Layout.fillWidth: true
                            currentId: themesPage.selectedBar ? (themesPage.selectedBar.position || "top") : "top"
                            items: [
                                { key: "top", label: qsTr("Top"), glyph: "edge-top" },
                                { key: "bottom", label: qsTr("Bottom"), glyph: "edge-bottom" },
                                { key: "left", label: qsTr("Left"), glyph: "edge-left" },
                                { key: "right", label: qsTr("Right"), glyph: "edge-right" }
                            ]
                            onPicked: function(value) {
                                if (themesPage.selectedLive)
                                    backend.setMonitorBarSetting(themesPage.selectedLive.name, "position", value, barState.synced)
                            }
                        }
                }

                FoldCard {
                    visible: barState.omagami
                    enabled: barState.barOn
                    title: qsTr("Background")
                    readonly property string bg: themesPage.selectedBar ? (themesPage.selectedBar.background || "solid") : "solid"
                    glyph: "surface-" + bg
                    summary: ({ solid: qsTr("Solid"), blur: qsTr("Glassy"), transparent: qsTr("Clear") })[bg]
                    expanded: themesPage.openFold === "background"
                    onToggled: function(open) { themesPage.openFold = open ? "background" : "" }
                        SpecimenPicker {
                            name: qsTr("Background")
                            dense: true
                            Layout.fillWidth: true
                            currentId: themesPage.selectedBar ? (themesPage.selectedBar.background || "solid") : "solid"
                            items: [
                                { key: "solid", label: qsTr("Solid"), glyph: "surface-solid" },
                                { key: "blur", label: qsTr("Glassy"), glyph: "surface-blur" },
                                { key: "transparent", label: qsTr("Clear"), glyph: "surface-transparent" }
                            ]
                            onPicked: function(value) {
                                if (themesPage.selectedLive)
                                    backend.setMonitorBarSetting(themesPage.selectedLive.name, "background", value, barState.synced)
                            }
                        }
                }

                FoldCard {
                    visible: barState.omagami
                    enabled: barState.barOn
                    title: (themesPage.selectedBar && (themesPage.selectedBar.position === "left" || themesPage.selectedBar.position === "right"))
                        ? qsTr("Length") : qsTr("Width")
                    readonly property int shown: barState.dragWidth >= 0 ? barState.dragWidth : barState.savedWidth
                    summary: barState.island && shown <= 0 ? qsTr("Fit") : qsTr("%1%").arg(shown)
                    expanded: themesPage.openFold === "width"
                    onToggled: function(open) { themesPage.openFold = open ? "width" : "" }
                    SettingSliderRow {
                        objectName: "barWidthSlider"
                        sliderEnabled: barState.barOn
                        title: (themesPage.selectedBar && (themesPage.selectedBar.position === "left" || themesPage.selectedBar.position === "right"))
                            ? qsTr("Length") : qsTr("Width")
                        showHeader: false
                        readonly property int shown: barState.dragWidth >= 0 ? barState.dragWidth : barState.savedWidth
                        valueText: barState.island && shown <= 0 ? qsTr("Fit") : qsTr("%1%").arg(shown)
                        from: barState.island ? 0 : 15
                        to: 100
                        stepSize: 1
                        value: barState.savedWidth
                        onMoved: function(v) {
                            if (!themesPage.selectedLive)
                                return
                            barState.dragWidth = Math.round(v)
                            backend.previewBarWidth(themesPage.selectedLive.name, barState.synced, barState.dragWidth)
                            // Keys step it: nothing to wait for.
                            if (!pressed)
                                barState.commitWidth()
                        }
                        onPressedChanged: if (!pressed) barState.commitWidth()
                    }
                }

                // Which displays all of the above applies to.
                SettingsCard {
                    visible: barState.omagami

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
                        visible: barState.multi && !barState.synced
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
                        SpecimenPicker {
                            name: qsTr("Display")
                            objectName: "barDisplaySelector"
                            Layout.fillWidth: true
                            currentId: themesPage.selectedLive ? themesPage.selectedLive.name : ""
                            items: backend.monitors.map(m => ({ key: m.name, label: m.name, glyph: "monitor" }))
                            onPicked: function(value) { window.selectedMonitorName = value }
                        }
                    }

                    SettingToggleRow {
                        visible: !(window.applyBarToAll && backend.barsSynced && backend.monitors.length > 1)
                        title: themesPage.selectedLive ? qsTr("Bar on %1").arg(themesPage.selectedLive.name) : qsTr("Bar")
                        subtitle: qsTr("Omagami bar settings apply live per display")
                        checked: themesPage.selectedBar ? themesPage.selectedBar.enabled !== false : true
                        onToggled: function(v) {
                            if (!themesPage.selectedLive)
                                return
                            backend.setMonitorBarSetting(themesPage.selectedLive.name, "enabled", v, false)
                        }
                    }
                }
            }
        }

        // Themes Tab 1: Installed themes & wallpapers
        ColumnLayout {
            spacing: window.cardSpacing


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
                        model: (!window.titlebarPopup && pages.currentIndex === 4)
                            ? backend.currentThemeBackgrounds.filter(b => b.path !== window.pendingRemoveBackgroundPath) : []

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
                                    : (bgThumbMouse.hovered || bgThumbMouse.activeFocus) ? Qt.alpha(theme.foreground, 0.35)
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

                            Pressable {
                                id: bgThumbMouse
                                name: bgThumb.modelData.name
                                description: qsTr("Set as background")
                                group: "themeBackgrounds"
                                onActivated: backend.setBackground(bgThumb.modelData.path)
                            }

                            // Remove, on hover: only wallpapers in your own folders.
                            ActionButton {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.margins: 4
                                visible: bgThumb.modelData.removable === true && wallpaperStrip.itemCount > 1
                                    && (bgThumbMouse.hovered || bgThumbMouse.activeFocus || hovered || visualFocus)
                                text: "✕"
                                ToolTip.visible: hovered || visualFocus
                                ToolTip.delay: Ix.tooltipDelay
                                ToolTip.text: qsTr("Remove wallpaper")
                                danger: true
                                buttonHeight: 20
                                leftPadding: 4
                                rightPadding: 4
                                implicitWidth: 22
                                onClicked: window.removeBackgroundWithUndo(bgThumb.modelData.path)
                            }
                        }
                    }

                    // Colours from the wallpaper, made by Matugen: one quiet
                    // menu, with a line only while something is happening.
                    RowLayout {
                        objectName: "wallpaperColorsRow"
                        Layout.fillWidth: true
                        spacing: 10

                        RelayLabel {
                            text: qsTr("Colours")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: window.subtleForeground
                        }
                        FoldMenu {
                            name: qsTr("Wallpaper colours")
                            objectName: "wallpaperColorsPicker"
                            implicitWidth: 250
                            enabled: backend.wallpaperColorsPending.length === 0
                            currentId: backend.wallpaperColorsPending.length > 0 ? backend.wallpaperColorsPending : backend.wallpaperColors
                            items: [
                                { key: "off", label: qsTr("From the theme") },
                                { key: "omagami", label: qsTr("From the wallpaper, Omagami only") },
                                { key: "system", label: qsTr("From the wallpaper, everything") }
                            ]
                            onPicked: function(value) { backend.setWallpaperColors(value) }
                        }
                        RelayLabel {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            font.pixelSize: 11
                            color: window.subtleForeground
                            text: {
                                const p = backend.wallpaperColorsPending
                                if (p.length > 0 && p !== "off" && !backend.matugenInstalled)
                                    return qsTr("Installing Matugen in the terminal. It asks for your password.")
                                if (p === "off" && backend.matugenInstalled)
                                    return qsTr("Removing Matugen in the terminal. It asks for your password.")
                                if (p.length > 0)
                                    return qsTr("Making colours from the wallpaper…")
                                return ""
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
                            Accessible.name: qsTr("Search themes…")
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
                            Pressable {
                                id: themeClearHover
                                name: qsTr("Clear search")
                                onActivated: { themeSearchField.clear(); themeSearchField.forceActiveFocus() }
                            }
                        }
                    }
                }

                FoldMenu {
                    name: qsTr("Show")
                    objectName: "themeFilterMenu"
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 150
                    currentId: window.themeFilter
                    items: [
                        { key: "all", label: qsTr("All themes") },
                        { key: "dark", label: qsTr("Dark") },
                        { key: "light", label: qsTr("Light") },
                        { key: "animated", label: qsTr("Animated") },
                        { key: "custom", label: qsTr("Custom") }
                    ]
                    onPicked: function(value) { window.themeFilter = value }
                }

                ViewSizePicker { Layout.alignment: Qt.AlignVCenter }
            }

            // One theme's card, shared by the galleries below.
            Component {
                id: themeCardComponent

                        Rectangle {
                            id: themeCard
                            required property var modelData
                            readonly property bool isApplying: backend.themeBusySlug === modelData.slug
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            // The preview keeps its shape at every tile size.
                            implicitHeight: parent ? Math.round((parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns * 0.48) + 56 : 160
                            radius: window.cardRadius
                            color: modelData.active
                                ? Qt.alpha(theme.accent, 0.14)
                                : cardHoverArea.hovered ? window.cardHoverFill : window.cardFill
                            border.width: modelData.active ? 2 : 1
                            border.color: modelData.active ? theme.accent
                                : cardHoverArea.hovered ? Qt.alpha(theme.foreground, 0.28)
                                : window.cardBorder
                            clip: true

                            Pressable {
                                id: cardHoverArea
                                name: themeCard.modelData.name
                                description: themeCard.modelData.active ? qsTr("Current theme") : qsTr("Apply theme")
                                role: Accessible.RadioButton
                                checkable: true
                                checked: themeCard.modelData.active
                                group: "installedThemes"
                                cursorShape: (!themeCard.modelData.active && backend.themeBusySlug.length === 0)
                                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onActivated: {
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

                                        // Removes at once; the toast's Undo brings it back.
                                        Rectangle {
                                            id: removeChip
                                            objectName: "removeTheme-" + themeCard.modelData.slug
                                            visible: themeCard.modelData.removable && !themeCard.modelData.active
                                            radius: 4
                                            color: removeBtnArea.pressed
                                                ? Qt.alpha(window.dangerColor, 0.32)
                                                : (removeBtnArea.containsMouse || removeChip.activeFocus)
                                                    ? Qt.alpha(window.dangerColor, 0.22)
                                                    : Qt.alpha(theme.foreground, 0.08)
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            activeFocusOnTab: true
                                            Accessible.role: Accessible.Button
                                            Accessible.name: qsTr("Remove %1").arg(themeCard.modelData.name)
                                            Accessible.onPressAction: removeChip.remove()
                                            Keys.onReturnPressed: removeChip.remove()
                                            Keys.onEnterPressed: removeChip.remove()
                                            Keys.onSpacePressed: removeChip.remove()
                                            function remove() {
                                                window.removeThemeWithUndo(themeCard.modelData.slug, themeCard.modelData.name)
                                            }
                                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro) } }

                                            RelayLabel {
                                                anchors.centerIn: parent
                                                text: "×"
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: window.dangerColor
                                            }

                                            FocusRing {
                                                controlRadius: removeChip.radius
                                                shown: removeChip.activeFocus
                                            }

                                            // A 28 px target around the 20 px chip (WCAG 2.5.8).
                                            MouseArea {
                                                id: removeBtnArea
                                                anchors.centerIn: parent
                                                width: 28
                                                height: 28
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: function(mouse) {
                                                    mouse.accepted = true
                                                    removeChip.remove()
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

            // Installed themes, in groups: yours, then the ones Omarchy
            // ships, then any built-in ones set aside, ready to put back.
            Flickable {
                id: installedGallery
                objectName: "installedGallery"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: galleryCol.implicitHeight + 6
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                readonly property bool shown: !window.titlebarPopup && pages.currentIndex === 4
                readonly property var yours: shown ? window.filteredThemes.filter(t => t.source !== "stock") : []
                readonly property var builtIn: shown ? window.filteredThemes.filter(t => t.source === "stock") : []
                readonly property var setAside: shown ? backend.themes.filter(t => t.hidden) : []

                ColumnLayout {
                    id: galleryCol
                    width: parent.width - 4
                    spacing: 10

                    RelayLabel {
                        visible: installedGallery.yours.length > 0
                        text: qsTr("Your themes")
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: window.subtleForeground
                    }
                    GridLayout {
                        id: themeGrid
                        objectName: "yourThemesGrid"
                        Layout.fillWidth: true
                        columns: window.galleryColumns
                        columnSpacing: 10
                        rowSpacing: 10
                        Repeater { model: installedGallery.yours; delegate: themeCardComponent }
                    }

                    RelayLabel {
                        visible: installedGallery.builtIn.length > 0
                        Layout.topMargin: installedGallery.yours.length > 0 ? 8 : 0
                        text: qsTr("Omarchy Themes")
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: window.subtleForeground
                    }
                    GridLayout {
                        objectName: "builtInThemesGrid"
                        Layout.fillWidth: true
                        columns: window.galleryColumns
                        columnSpacing: 10
                        rowSpacing: 10
                        Repeater { model: installedGallery.builtIn; delegate: themeCardComponent }
                    }

                    RelayLabel {
                        visible: installedGallery.setAside.length > 0
                        Layout.topMargin: 8
                        text: qsTr("Removed")
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: window.subtleForeground
                    }
                    Flow {
                        objectName: "removedThemes"
                        Layout.fillWidth: true
                        spacing: 8
                        Repeater {
                            model: installedGallery.setAside
                            delegate: Rectangle {
                                required property var modelData
                                width: removedRow.implicitWidth + 16
                                height: 40
                                radius: window.uiRadius
                                color: window.cardFill
                                border.width: 1
                                border.color: window.cardBorder
                                RowLayout {
                                    id: removedRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 8
                                    spacing: 8
                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 7
                                        color: modelData.accent
                                        border.width: 2
                                        border.color: modelData.background
                                    }
                                    RelayLabel {
                                        text: modelData.name
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    ActionButton {
                                        ghost: true
                                        text: qsTr("Install again")
                                        buttonHeight: 26
                                        leftPadding: 8
                                        rightPadding: 8
                                        onClicked: backend.restoreTheme(modelData.slug)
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
                            Accessible.name: qsTr("Search omarchytheme.com by name or author…")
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
                            Pressable {
                                id: discoverClearHover
                                name: qsTr("Clear search")
                                onActivated: { discoverSearchField.clear(); discoverSearchField.forceActiveFocus() }
                            }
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
                        Accessible.name: qsTr("Paste a Git repo or omarchytheme.com/themes/… URL")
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

                FoldMenu {
                    name: qsTr("Sort order")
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
                    readonly property int cols: window.galleryColumns
                    cellWidth: Math.max(1, Math.floor((width - 4) / cols))
                    cellHeight: Math.round(cellWidth * 0.48) + 76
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
                                : dHover.hovered ? window.cardHoverFill : window.cardFill
                            border.width: dSlot.modelData.active ? 2 : 1
                            border.color: dSlot.modelData.active ? theme.accent
                                : dHover.hovered ? Qt.alpha(theme.foreground, 0.28)
                                : window.cardBorder
                            clip: true

                            Pressable {
                                id: dHover
                                name: dSlot.modelData.name
                                description: dSlot.modelData.active ? qsTr("Current theme")
                                    : dSlot.modelData.installed ? qsTr("Apply theme") : qsTr("Install and apply")
                                group: "discoverThemes"
                                cursorShape: (!dSlot.modelData.active && backend.themeBusySlug.length === 0)
                                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onActivated: {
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
                            Accessible.name: qsTr("Search wallhaven.cc: mountains, +tag, -tag, @uploader…")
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
                            Pressable {
                                id: wallhavenClearHover
                                name: qsTr("Clear search")
                                onActivated: { wallhavenSearchField.clear(); wallhavenSearchField.forceActiveFocus() }
                            }
                        }
                    }
                }

                SegmentedBar {
                    variant: "pills"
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
                    objectName: "wallhavenRefreshButton"
                    // While a search runs this is its way out.
                    text: backend.wallhavenLoading ? qsTr("Cancel") : qsTr("Refresh")
                    buttonHeight: 36
                    leftPadding: 12
                    rightPadding: 12
                    onClicked: {
                        if (backend.wallhavenLoading)
                            backend.cancelWallhavenSearch()
                        else if (window.wallhavenView === "library")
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

                FoldMenu {
                    name: qsTr("Sort order")
                    objectName: "wallhavenSortBar"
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

                FoldMenu {
                    name: qsTr("Time range")
                    visible: window.wallhavenSorting === "toplist"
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

                FoldMenu {
                    name: qsTr("Minimum size")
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

                FoldMenu {
                    name: qsTr("Aspect ratio")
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
                        Pressable {
                            id: anyColorHover
                            name: qsTr("Any color")
                            role: Accessible.RadioButton
                            checkable: true
                            checked: window.wallhavenColor === ""
                            group: "wallhavenColors"
                            onActivated: { window.wallhavenColor = ""; window.searchWallhaven(1) }
                        }
                        ToolTip.visible: anyColorHover.hovered || anyColorHover.activeFocus
                        ToolTip.delay: Ix.tooltipDelay
                        ToolTip.text: qsTr("Any color")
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
                            Pressable {
                                id: swatchPress
                                name: "#" + modelData
                                role: Accessible.RadioButton
                                checkable: true
                                checked: window.wallhavenColor === modelData
                                group: "wallhavenColors"
                                onActivated: {
                                    window.wallhavenColor = window.wallhavenColor === modelData ? "" : modelData
                                    window.searchWallhaven(1)
                                }
                            }
                            ToolTip.visible: swatchPress.hovered || swatchPress.activeFocus
                            ToolTip.delay: Ix.tooltipDelay
                            ToolTip.text: "#" + modelData
                        }
                    }
                }
            }

            // Downloaded: how to sort, and where they live
            RowLayout {
                visible: window.wallhavenView === "library"
                Layout.fillWidth: true
                spacing: 10

                FoldMenu {
                    name: qsTr("Sort order")
                    objectName: "wallhavenLibrarySortBar"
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
                    readonly property int cols: window.galleryColumns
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
                        readonly property real progress: backend.wallhavenProgress[modelData.id] ?? -1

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

                                    Pressable {
                                        enabled: !wSlot.downloading
                                        name: qsTr("Wallpaper %1").arg(wSlot.modelData.resolution || wSlot.modelData.id)
                                        description: wSlot.modelData.downloaded ? qsTr("Set as background") : qsTr("Download and set as background")
                                        group: "wallhavenResults"
                                        onActivated: backend.downloadWallhaven(wSlot.modelData.id, true)
                                    }

                                    ProgressStrip {
                                        visible: wSlot.downloading
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        value: wSlot.progress
                                        radius: 0
                                    }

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
                                            text: !wSlot.downloading ? qsTr("Downloaded")
                                                : wSlot.progress >= 0 ? qsTr("Downloading %1%").arg(Math.round(wSlot.progress * 100))
                                                : qsTr("Downloading…")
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
                                        ToolTip.visible: hovered || visualFocus
                                        ToolTip.delay: Ix.tooltipDelay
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
                                        ToolTip.visible: hovered || visualFocus
                                        ToolTip.delay: Ix.tooltipDelay
                                        ToolTip.text: qsTr("Download")
                                        buttonHeight: 24
                                        leftPadding: 6
                                        rightPadding: 6
                                        implicitWidth: 28
                                        enabled: !wSlot.downloading
                                        onClicked: backend.downloadWallhaven(wSlot.modelData.id, false)
                                    }

                                    ActionButton {
                                        text: wSlot.downloading ? qsTr("Cancel") : qsTr("Set")
                                        primary: !wSlot.downloading
                                        buttonHeight: 24
                                        leftPadding: 8
                                        rightPadding: 8
                                        implicitWidth: wSlot.downloading ? 56 : 44
                                        onClicked: wSlot.downloading
                                            ? backend.cancelWallhavenDownload(wSlot.modelData.id)
                                            : backend.downloadWallhaven(wSlot.modelData.id, true)
                                    }
                                }
                            }
                        }
                    }

                    footer: Item {
                        width: wallhavenGrid.width
                        // From the model, not the view: the view recounts while laying out this footer.
                        height: backend.wallhavenLoading && backend.wallhavenResults.length > 0 ? 36 : 0
                        RelayLabel {
                            anchors.centerIn: parent
                            visible: parent.height > 0
                            text: qsTr("Loading more…")
                            font.pixelSize: 11
                            color: window.subtleForeground
                        }
                        ProgressStrip {
                            visible: parent.height > 0
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 4
                            width: 120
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
                    readonly property int cols: window.galleryColumns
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

                                    Pressable {
                                        name: qsTr("Wallpaper %1").arg(lSlot.modelData.resolution || lSlot.modelData.id)
                                        description: lSlot.modelData.active ? qsTr("Current background") : qsTr("Set as background")
                                        role: Accessible.RadioButton
                                        checkable: true
                                        checked: lSlot.modelData.active
                                        group: "wallhavenLibrary"
                                        cursorShape: lSlot.modelData.active ? Qt.ArrowCursor : Qt.PointingHandCursor
                                        onActivated: if (!lSlot.modelData.active) backend.setBackground(lSlot.modelData.path)
                                    }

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
                                        ToolTip.visible: hovered || visualFocus
                                        ToolTip.delay: Ix.tooltipDelay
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
                                        ToolTip.visible: hovered || visualFocus
                                        ToolTip.delay: Ix.tooltipDelay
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
                    ProgressStrip {
                        visible: window.wallhavenView === "browse" && backend.wallhavenLoading
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 160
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

        // Themes Tab 4: the dock, the same choices as its own right-click
        // menu, for every display at once or one at a time.
        Flickable {
            id: themeDockTab
            objectName: "themeDockTab"
            clip: true
            contentWidth: width
            contentHeight: dockTabCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: dockTabCol
                width: parent.width
                spacing: window.cardSpacing

                QtObject {
                    id: dockState
                    readonly property bool multi: backend.monitors.length > 1
                    // Every display together, or the one picked below.
                    readonly property bool shared: !multi || (window.applyDockToAll && backend.dock.synced !== false)
                    readonly property string display: themesPage.selectedLive ? themesPage.selectedLive.name : ""
                    readonly property var settings: {
                        const own = backend.dock.monitors || ({})
                        return !shared && own[display] ? own[display] : backend.dock
                    }
                    readonly property string position: settings.position || "bottom"
                    readonly property string visibility: settings.visibility || "first-app"
                    readonly property string background: settings.background || "auto"
                    readonly property bool on: visibility !== "off"
                    function set(key, value) {
                        backend.setDockSetting(key, value, shared ? "" : display)
                    }
                }

                SettingsCard {
                    RelayLabel {
                        text: qsTr("Dock")
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                    }
                    SettingToggleRow {
                        visible: dockState.multi
                        title: qsTr("Same dock on all displays")
                        subtitle: backend.dock.synced !== false
                            ? qsTr("Changes apply to every display together")
                            : qsTr("Displays currently have different dock settings")
                        checked: dockState.shared
                        onToggled: function(v) {
                            window.applyDockToAll = v
                            if (v && dockState.display)
                                backend.syncDockToAll(dockState.display)
                        }
                    }
                    ColumnLayout {
                        visible: !dockState.shared
                        Layout.fillWidth: true
                        spacing: 4
                        RelayLabel {
                            text: qsTr("Display")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        SpecimenPicker {
                            name: qsTr("Display")
                            objectName: "dockDisplaySelector"
                            Layout.fillWidth: true
                            currentId: dockState.display
                            items: backend.monitors.map(m => ({ key: m.name, label: m.name, glyph: "monitor" }))
                            onPicked: function(value) { window.selectedMonitorName = value }
                        }
                    }
                }

                FoldCard {
                    objectName: "dockVisibility"
                    title: qsTr("Show")
                    summary: ({ always: qsTr("Always"), "first-app": qsTr("Until a window opens"),
                                hidden: qsTr("At the screen edge"), off: qsTr("Off") })[dockState.visibility]
                    expanded: themesPage.openFold === "dockVisibility"
                    onToggled: function(open) { themesPage.openFold = open ? "dockVisibility" : "" }
                    DetentPicker {
                        name: qsTr("Show the dock")
                        Layout.fillWidth: true
                        currentId: dockState.visibility
                        items: [
                            { key: "always", label: qsTr("Always") },
                            { key: "first-app", label: qsTr("Until a window opens") },
                            { key: "hidden", label: qsTr("At the screen edge") },
                            { key: "off", label: qsTr("Off") }
                        ]
                        onPicked: function(value) { dockState.set("visibility", value) }
                    }
                }

                FoldCard {
                    objectName: "dockPosition"
                    enabled: dockState.on
                    title: qsTr("Position")
                    glyph: "edge-" + dockState.position
                    summary: ({ top: qsTr("Top"), bottom: qsTr("Bottom"), left: qsTr("Left"), right: qsTr("Right") })[dockState.position]
                    expanded: themesPage.openFold === "dockPosition"
                    onToggled: function(open) { themesPage.openFold = open ? "dockPosition" : "" }
                    SpecimenPicker {
                        name: qsTr("Dock position")
                        dense: true
                        Layout.fillWidth: true
                        currentId: dockState.position
                        // Not the bar's edge: the two would sit on top of each other.
                        readonly property string barEdge: backend.activeBarId === "omagami.bar" && themesPage.selectedBar
                            && themesPage.selectedBar.enabled !== false ? (themesPage.selectedBar.position || "top") : ""
                        items: [
                            { key: "top", label: qsTr("Top"), glyph: "edge-top" },
                            { key: "bottom", label: qsTr("Bottom"), glyph: "edge-bottom" },
                            { key: "left", label: qsTr("Left"), glyph: "edge-left" },
                            { key: "right", label: qsTr("Right"), glyph: "edge-right" }
                        ].filter(item => item.key !== barEdge || item.key === currentId)
                        onPicked: function(value) { dockState.set("position", value) }
                    }
                }

                FoldCard {
                    objectName: "dockBackground"
                    enabled: dockState.on
                    title: qsTr("Background")
                    glyph: dockState.background === "glassy" ? "surface-blur" : "surface-transparent"
                    summary: ({ auto: qsTr("Glassy once a window opens"), glassy: qsTr("Glassy"), none: qsTr("Clear") })[dockState.background]
                    expanded: themesPage.openFold === "dockBackground"
                    onToggled: function(open) { themesPage.openFold = open ? "dockBackground" : "" }
                    SpecimenPicker {
                        name: qsTr("Dock background")
                        dense: true
                        Layout.fillWidth: true
                        currentId: dockState.background
                        items: [
                            { key: "auto", label: qsTr("Auto"), glyph: "surface-transparent" },
                            { key: "glassy", label: qsTr("Glassy"), glyph: "surface-blur" },
                            { key: "none", label: qsTr("Clear"), glyph: "surface-transparent" }
                        ]
                        onPicked: function(value) { dockState.set("background", value) }
                    }
                }
            }
        }

        // Themes Tab 5: Glass: frosted glass, window shape, density and motion.
        Flickable {
            id: themeGlassTab
            objectName: "themeGlassTab"
            clip: true
            contentWidth: width
            contentHeight: glassTabCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: glassTabCol
                width: parent.width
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
                                opacity: enabled ? 1.0 : Ix.disabledOpacity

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
                                    Accessible.name: qsTr("Window glass shortcut")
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
                                                Accessible.name: modelData.label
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
                                        Accessible.name: qsTr("Add app class (e.g. folio, obsidian)…")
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
                        SpecimenPicker {
                            name: qsTr("Layout density")
                            Layout.fillWidth: true
                            currentId: backend.windowSize
                            items: [
                                { key: "compact", label: qsTr("Compact"), glyph: "density-compact" },
                                { key: "standard", label: qsTr("Standard"), glyph: "density-standard" },
                                { key: "spacious", label: qsTr("Spacious"), glyph: "density-spacious" }
                            ]
                            onPicked: function(value) { backend.windowSize = value }
                        }

                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Motion")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        DetentPicker {
                            name: qsTr("Motion")
                            objectName: "motionSelector"
                            Layout.fillWidth: true
                            currentId: backend.motion
                            items: [
                                { key: "full", label: qsTr("Full") },
                                { key: "reduced", label: qsTr("Reduced") },
                                { key: "off", label: qsTr("Off") }
                            ]
                            onPicked: function(value) { backend.motion = value }
                        }
                        RelayLabel {
                            Layout.fillWidth: true
                            text: backend.motion === "full" ? qsTr("Panels fold open and selections slide")
                                : backend.motion === "reduced" ? qsTr("Nothing moves; panels fade in so changes stay visible")
                                : qsTr("Every change is instant")
                            color: window.subtleForeground
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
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
                        DetentPicker {
                            name: qsTr("Theme animations")
                            objectName: "themeAnimModeBar"
                            Layout.fillWidth: true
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
        }

        // Themes Tab 6: Behavior: search and window arranging.
        Flickable {
            id: themeBehaviorTab
            objectName: "themeBehaviorTab"
            clip: true
            contentWidth: width
            contentHeight: behaviorTabCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: behaviorTabCol
                width: parent.width
                spacing: window.cardSpacing

                // Omagami's desktop or Omarchy's stock tiling, for every
                // workspace. The layouts kept from one come back with it.
                SettingsCard {
                    objectName: "desktopStyleCard"
                    RelayLabel {
                        text: qsTr("Desktop style")
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                    SpecimenPicker {
                        name: qsTr("Desktop style")
                        objectName: "desktopStylePicker"
                        Layout.fillWidth: true
                        enabled: !backend.desktopStylePending
                        currentId: backend.desktopStyle
                        items: [
                            { key: "omagami", label: qsTr("Omagami desktop"), glyph: "layout-floating" },
                            { key: "stock", label: qsTr("Stock tiling"), glyph: "layout-tiling" }
                        ]
                        onPicked: function(value) { backend.setDesktopStyle(value) }
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: 11
                        color: window.subtleForeground
                        text: backend.desktopStylePending ? qsTr("Switching…")
                            : backend.desktopStyle === "stock"
                                ? qsTr("Omarchy's tiling on every workspace. Snap layouts, edge tiling and floating workspaces are off; the HUD, bar, dock and glass stay.")
                                : qsTr("Floating windows with titlebars, snap layouts and edge tiling. Switching to stock tiling keeps your layouts for when you come back.")
                    }
                }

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
                        FoldMenu {
                            name: qsTr("Sort order")
                            Layout.fillWidth: true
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
        }
    }
}
