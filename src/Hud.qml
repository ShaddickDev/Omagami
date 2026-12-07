import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: hud
    property bool appIconsEnabled: false
    property bool motionEnabled: true
    property bool hudActive: false
    property bool pendingCommit: false
    property int pendingSteps: 0
    property int activeSession: 0
    property int completedSession: 0
    property int earlyCommitSession: 0
    property int earlyCancelSession: 0
    property string anchorAddress: ""
    property var sessionFrames: []
    property int selectedIndex: 0
    property int lastStepDir: 1
    property int iconRevision: 0

    onHudActiveChanged: {
        if (hudActive && hud.motion(1) > 0) {
            hudUnfoldAnim.restart()
            hudCreaseAnim.restart()
        }
    }
    onSelectedIndexChanged: {
        if (hudActive && hud.motion(1) > 0)
            hudTitleSlipAnim.restart()
    }
    property real lastPointerX: -1
    property real lastPointerY: -1

    function motion(ms) { return motionEnabled && backend.animations ? ms : 0 }

    function collectMruFrames() {
        const list = backend.results.filter(entry => entry.address && entry.address.length > 0)
        list.sort((a, b) => (a.recent ?? 9999) - (b.recent ?? 9999))
        return list
    }

    readonly property var displayFrames: hudActive ? sessionFrames : []
    readonly property var selectedFrame: selectedIndex >= 0 && selectedIndex < displayFrames.length
        ? displayFrames[selectedIndex] : null

    readonly property int tileSize: 84
    readonly property int tileSpacing: 8
    readonly property int maxVisibleTiles: Math.max(1, Math.min(9, Math.floor(((Screen.width > 0 ? Screen.width : 1920) * 0.84 - 40) / (tileSize + tileSpacing))))
    readonly property int visibleTiles: Math.max(1, Math.min(maxVisibleTiles, Math.max(1, displayFrames.length)))
    readonly property int contentRowWidth: visibleTiles * tileSize + Math.max(0, visibleTiles - 1) * tileSpacing
    readonly property int hudWidth: Math.max(260, contentRowWidth + 36)
    readonly property int hudHeight: displayFrames.length > 0 ? 168 : 92
    readonly property int hudRadius: Math.max(0, theme.radius)
    readonly property int tileRadius: hudRadius <= 0 ? 0 : Math.min(18, Math.max(2, Math.round(hudRadius * 0.78)))
    readonly property int badgeRadius: hudRadius <= 0 ? 0 : Math.min(14, Math.max(2, Math.round(hudRadius * 0.62)))
    readonly property int hudBorderWidth: Math.max(0, theme.borderSize)

    width: hudWidth
    height: hudHeight
    visible: false
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: "Omagami Switcher"
    color: "transparent"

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

    function iconUrlFor(entry) {
        if (!appIconsEnabled || !entry || isScratchTerminal(entry))
            return ""
        const app = String(entry.app || "")
        const lower = app.toLowerCase()
        let key = app
        if (!app || lower.indexOf("org.omarchy.") === 0) {
            const title = String(entry.title || "")
            const match = /[A-Za-z][A-Za-z0-9_-]{2,}/.exec(title)
            if (match)
                key = app + "|" + match[0].toLowerCase()
        }
        if (!key)
            return ""
        return "image://appicon/" + encodeURIComponent(key) + "?r=" + iconRevision
    }

    function spaceSubtitle(entry) {
        if (!entry)
            return ""
        const app = String(entry.app || "")
        const wsName = String(entry.workspaceName || "")
        const isSpecial = (entry.workspace ?? 0) <= 0 || wsName.indexOf("special:") === 0
        const specialName = wsName.indexOf("special:") === 0 ? wsName.slice(8) : ""
        let where = ""
        if (isSpecial) {
            where = specialName === "minimized" ? qsTr("Minimized")
                  : specialName === "qconsole" ? qsTr("Dropdown terminal")
                  : specialName === "scratchpad" ? qsTr("Scratchpad")
                  : (specialName.length > 0 ? specialName : qsTr("Special"))
        } else {
            const tag = (entry.station ?? 0) > 0
                ? "S" + entry.station
                : "#" + ((entry.displayNumber ?? 0) > 0 ? entry.displayNumber : entry.workspace)
            where = (entry.monitor || "").length > 0 ? (tag + " · " + entry.monitor) : tag
        }
        if (app.length > 0 && where.length > 0)
            return app + " · " + where
        return app || where
    }

    function appMonogram(entry) {
        if (!entry)
            return "•"
        const raw = String(entry.app || entry.title || "").trim()
        if (!raw)
            return "•"
        const dot = raw.lastIndexOf(".")
        const base = (dot >= 0 && dot + 1 < raw.length) ? raw.slice(dot + 1) : raw
        return base.charAt(0).toUpperCase()
    }

    function applySessionFromMru() {
        const fresh = collectMruFrames()
        if (fresh.length === 0) {
            sessionFrames = []
            selectedIndex = -1
            if (pendingCommit) {
                pendingCommit = false
                hudActive = false
                hud.hide()
            }
            return
        }
        sessionFrames = fresh.slice()
        const steps = pendingSteps !== 0 ? pendingSteps : 1
        pendingSteps = 0
        let found = -1
        if (anchorAddress.length > 0 && anchorAddress !== "-")
            found = sessionFrames.findIndex(e => e.address === anchorAddress)
        const start = found >= 0 ? found : (steps > 0 ? -1 : 0)
        selectedIndex = ((start + steps) % sessionFrames.length + sessionFrames.length) % sessionFrames.length
        Qt.callLater(function() {
            if (hud.selectedIndex >= 0 && hud.selectedIndex < iconList.count)
                iconList.positionViewAtIndex(hud.selectedIndex, ListView.Center)
        })
        if (pendingCommit) {
            commit()
        }
    }

    function step(delta, focusedAddress, session) {
        const d = (delta === 0) ? 1 : delta
        lastStepDir = d >= 0 ? 1 : -1
        const sid = session || 0
        if (sid > 0 && sid <= completedSession)
            return
        if (sid > 0 && sid === earlyCancelSession) {
            earlyCancelSession = 0
            completedSession = Math.max(completedSession, sid)
            return
        }
        pointerArmed = false
        lastPointerX = -1
        lastPointerY = -1
        if (!hudActive || (sid > 0 && sid !== activeSession)) {
            hudActive = true
            activeSession = sid
            pendingCommit = (sid > 0 && sid === earlyCommitSession)
            if (pendingCommit)
                earlyCommitSession = 0
            anchorAddress = focusedAddress || "-"
            pendingSteps = d
            if (collectMruFrames().length > 0) {
                applySessionFromMru()
            } else {
                sessionFrames = []
                selectedIndex = -1
            }
            backend.refresh()
            return
        }
        if (sessionFrames.length === 0) {
            pendingSteps += d
            return
        }
        selectedIndex = ((selectedIndex + d) % sessionFrames.length + sessionFrames.length) % sessionFrames.length
        iconList.positionViewAtIndex(selectedIndex, ListView.Center)
    }

    function commit(session) {
        const sid = session || 0
        if (sid > 0 && sid <= completedSession)
            return
        if (sid > 0 && (!hudActive || sid !== activeSession)) {
            if (!hudActive || sid > activeSession)
                earlyCommitSession = sid
            return
        }
        if (!hudActive) {
            hud.hide()
            return
        }
        if (sessionFrames.length === 0) {
            pendingCommit = true
            return
        }
        const target = selectedIndex >= 0 && selectedIndex < sessionFrames.length
            ? sessionFrames[selectedIndex] : null
        if (sid > 0)
            completedSession = Math.max(completedSession, sid)
        else if (activeSession > 0)
            completedSession = Math.max(completedSession, activeSession)
        hudActive = false
        pendingCommit = false
        pendingSteps = 0
        sessionFrames = []
        hud.hide()
        if (!target)
            return
        const idx = backend.results.findIndex(c => c.address === target.address)
        if (idx >= 0)
            backend.activate(idx)
    }

    function cancel(session) {
        const sid = session || 0
        if (sid > 0 && (!hudActive || sid !== activeSession)) {
            if (!hudActive || sid > activeSession)
                earlyCancelSession = sid
            return
        }
        if (sid > 0)
            completedSession = Math.max(completedSession, sid)
        else if (activeSession > 0)
            completedSession = Math.max(completedSession, activeSession)
        hudActive = false
        pendingCommit = false
        pendingSteps = 0
        sessionFrames = []
        hud.hide()
    }

    property bool pointerArmed: false

    Connections {
        target: theme
        function onPaletteChanged() { hud.iconRevision++ }
    }

    Connections {
        target: backend
        function onResultsChanged() {
            if (!hud.hudActive)
                return
            if (hud.sessionFrames.length === 0) {
                hud.applySessionFromMru()
                return
            }
            // Keep existing session order stable while cycling, dropping any window that closed.
            const fresh = hud.collectMruFrames()
            const alive = {}
            for (let i = 0; i < fresh.length; ++i)
                alive[fresh[i].address] = fresh[i]
            const updated = []
            let changed = false
            for (let j = 0; j < hud.sessionFrames.length; ++j) {
                const prev = hud.sessionFrames[j]
                const next = alive[prev.address]
                if (!next) {
                    changed = true
                    continue
                }
                if (next.title !== prev.title || next.workspace !== prev.workspace || next.workspaceName !== prev.workspaceName)
                    changed = true
                updated.push(next)
            }
            if (updated.length === 0) {
                hud.sessionFrames = []
                hud.selectedIndex = -1
                if (hud.pendingCommit) {
                    hud.pendingCommit = false
                    hud.hudActive = false
                    hud.hide()
                }
                return
            }
            if (changed) {
                hud.sessionFrames = updated
                if (hud.selectedIndex >= updated.length)
                    hud.selectedIndex = updated.length - 1
            }
        }
    }

    // Frosted macOS Cmd+Tab glass pill with crisp origami unfold
    Rectangle {
        id: dockPill
        objectName: "hudPill"
        anchors.fill: parent
        radius: hud.hudRadius
        clip: true
        transformOrigin: Item.Top
        transform: Rotation {
            id: hudFoldRot
            origin.x: dockPill.width * 0.5
            origin.y: 0
            axis { x: 1; y: 0; z: 0 }
            angle: 0
        }

        ParallelAnimation {
            id: hudUnfoldAnim
            NumberAnimation {
                target: hudFoldRot
                property: "angle"
                from: hud.motion(1) > 0 ? -14 : 0
                to: 0
                duration: hud.motion(145)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: dockPill
                property: "scale"
                from: hud.motion(1) > 0 ? 0.955 : 1.0
                to: 1.0
                duration: hud.motion(140)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: dockPill
                property: "opacity"
                from: hud.motion(1) > 0 ? 0.45 : 1.0
                to: 1.0
                duration: hud.motion(115)
                easing.type: Easing.OutCubic
            }
        }

        // Diagonal origami crease shimmer on HUD reveal
        Rectangle {
            id: hudCrease
            visible: opacity > 0.002
            width: 80
            height: dockPill.height * 1.8
            x: -width
            y: -dockPill.height * 0.4
            rotation: 20
            opacity: 0
            z: 5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.alpha(theme.light ? "#ffffff" : theme.accent, theme.light ? 0.34 : 0.18) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        ParallelAnimation {
            id: hudCreaseAnim
            NumberAnimation {
                target: hudCrease
                property: "x"
                from: -hudCrease.width
                to: dockPill.width + hudCrease.width * 0.4
                duration: hud.motion(220)
                easing.type: Easing.OutCubic
            }
            SequentialAnimation {
                NumberAnimation { target: hudCrease; property: "opacity"; from: 0; to: hud.motion(1) > 0 ? 1.0 : 0; duration: hud.motion(65); easing.type: Easing.OutQuad }
                NumberAnimation { target: hudCrease; property: "opacity"; to: 0; duration: hud.motion(155); easing.type: Easing.OutCubic }
            }
        }
        readonly property real tintWeight: Math.max(0.0, Math.min(0.5, backend.accentTint / 100.0))
        readonly property color surfaceBase: Qt.rgba(
            theme.background.r * (1.0 - tintWeight) + theme.accent.r * tintWeight,
            theme.background.g * (1.0 - tintWeight) + theme.accent.g * tintWeight,
            theme.background.b * (1.0 - tintWeight) + theme.accent.b * tintWeight,
            1.0)
        readonly property real baseAlpha: backend.glass
            ? Math.max(0.28, Math.min(0.92, backend.glassOpacity / 100.0 + 0.08))
            : 0.96
        color: Qt.alpha(surfaceBase, baseAlpha)
        border.width: hud.hudBorderWidth
        border.color: hud.hudBorderWidth > 0 ? Qt.alpha(theme.accentText, theme.light ? 0.42 : 0.48) : "transparent"

        // Subtle specular top edge rim
        Rectangle {
            visible: backend.glass
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Math.max(2, Math.min(20, hud.hudRadius))
            anchors.rightMargin: Math.max(2, Math.min(20, hud.hudRadius))
            anchors.topMargin: Math.max(1, hud.hudBorderWidth)
            height: 1
            color: Qt.alpha(theme.light ? "#ffffff" : theme.foreground, theme.light ? 0.48 : 0.18)
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 16
            anchors.bottomMargin: 14
            spacing: 10

            // Horizontal row of crisp app icons
            Item {
                Layout.fillWidth: true
                implicitHeight: hud.tileSize
                visible: hud.displayFrames.length > 0

                ListView {
                    id: iconList
                    objectName: "hudIconList"
                    anchors.centerIn: parent
                    width: Math.min(parent.width, hud.contentRowWidth)
                    height: hud.tileSize
                    orientation: ListView.Horizontal
                    spacing: hud.tileSpacing
                    clip: true
                    interactive: hud.displayFrames.length > hud.maxVisibleTiles
                    boundsBehavior: Flickable.StopAtBounds
                    model: hud.displayFrames
                    currentIndex: hud.selectedIndex
                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: hud.motion(110)

                    WheelHandler {
                        enabled: iconList.interactive
                        onWheel: function(event) {
                            const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                            if (delta === 0)
                                return
                            hud.step(delta > 0 ? -1 : 1, "-")
                        }
                    }

                    // Smoothly sliding origami selection squircle with directional 3D card-flip impulse
                    highlight: Rectangle {
                        id: hudSelectionCard
                        z: 0
                        visible: hud.selectedIndex >= 0 && hud.selectedIndex < iconList.count
                        width: hud.tileSize
                        height: hud.tileSize
                        radius: hud.tileRadius
                        clip: true
                        color: Qt.alpha(theme.foreground, theme.light ? 0.14 : 0.13)
                        border.width: 1.5
                        border.color: Qt.alpha(theme.accentText, 0.58)
                        transform: Rotation {
                            id: hudCardTilt
                            origin.x: hud.tileSize * 0.5
                            origin.y: hud.tileSize * 0.5
                            axis { x: 0; y: 1; z: 0 }
                            angle: 0
                        }
                        NumberAnimation {
                            id: hudCardTiltAnim
                            target: hudCardTilt
                            property: "angle"
                            from: hud.motion(1) > 0 ? (hud.lastStepDir * 10) : 0
                            to: 0
                            duration: hud.motion(145)
                            easing.type: Easing.OutCubic
                        }
                        Connections {
                            target: hud
                            function onSelectedIndexChanged() {
                                if (hud.hudActive && hud.motion(1) > 0)
                                    hudCardTiltAnim.restart()
                            }
                        }

                        // Subtle origami folded corner accent on the active card
                        Canvas {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 5
                            anchors.rightMargin: 5
                            width: 10
                            height: 10
                            readonly property color cornerColor: theme.accentText
                            onCornerColorChanged: requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.beginPath()
                                ctx.moveTo(0, 0)
                                ctx.lineTo(width, 0)
                                ctx.lineTo(width, height)
                                ctx.closePath()
                                ctx.fillStyle = Qt.alpha(cornerColor, 0.65)
                                ctx.fill()
                            }
                        }
                    }

                    delegate: Item {
                        id: iconTile
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === hud.selectedIndex
                        readonly property string wsName: String(modelData.workspaceName || "")
                        readonly property bool isMinimized: wsName === "special:minimized"
                        readonly property bool isScratchTerm: hud.isScratchTerminal(modelData)
                        width: hud.tileSize
                        height: hud.tileSize
                        z: 1

                        // Subtle hover highlight for non-selected icons
                        Rectangle {
                            anchors.fill: parent
                            radius: hud.tileRadius
                            visible: !iconTile.selected && tileMouse.containsMouse && hud.pointerArmed
                            color: Qt.alpha(theme.foreground, 0.07)
                        }

                        Item {
                            anchors.centerIn: parent
                            width: 60
                            height: 60
                            scale: iconTile.selected ? 1.07 : 0.96
                            opacity: iconTile.isMinimized && !iconTile.selected ? 0.55 : (iconTile.selected ? 1.0 : 0.86)
                            Behavior on scale { NumberAnimation { duration: hud.motion(110); easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: hud.motion(110); easing.type: Easing.OutCubic } }

                            // Distinct dropdown-terminal icon for scratch/quake console so it never blends with normal AI instances
                            Rectangle {
                                id: scratchTerminalBadge
                                objectName: iconTile.isScratchTerm ? "hudScratchTerminalIcon" : ""
                                anchors.centerIn: parent
                                width: 54
                                height: 54
                                radius: hud.badgeRadius
                                visible: iconTile.isScratchTerm
                                clip: true
                                color: Qt.alpha(theme.background, theme.light ? 0.84 : 0.78)
                                border.width: 1.25
                                border.color: iconTile.selected
                                    ? Qt.alpha(theme.accentText, 0.78)
                                    : Qt.alpha(theme.foreground, 0.28)

                                Canvas {
                                    id: scratchTerminalCanvas
                                    anchors.fill: parent
                                    readonly property bool sel: iconTile.selected
                                    readonly property color acc: theme.accent
                                    readonly property color accText: theme.accentText
                                    readonly property color fg: theme.foreground
                                    readonly property color bg: theme.background
                                    onSelChanged: requestPaint()
                                    onAccChanged: requestPaint()
                                    onAccTextChanged: requestPaint()
                                    onFgChanged: requestPaint()
                                    onBgChanged: requestPaint()
                                    Component.onCompleted: requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        const w = width
                                        const h = height

                                        // Top screen edge bar
                                        ctx.fillStyle = Qt.alpha(acc, sel ? 0.42 : 0.28)
                                        ctx.fillRect(0, 0, w, 8)

                                        // Dropdown terminal body hanging from the top edge
                                        const padX = 5
                                        const paneY = 8
                                        const paneH = 29
                                        ctx.fillStyle = Qt.alpha(acc, sel ? 0.22 : 0.14)
                                        ctx.fillRect(padX, paneY, w - padX * 2, paneH)

                                        // Crisp terminal pane border (left, bottom, right)
                                        ctx.strokeStyle = Qt.alpha(sel ? accText : fg, sel ? 0.90 : 0.68)
                                        ctx.lineWidth = 1.6
                                        ctx.lineJoin = "round"
                                        ctx.beginPath()
                                        ctx.moveTo(padX, paneY)
                                        ctx.lineTo(padX, paneY + paneH)
                                        ctx.lineTo(w - padX, paneY + paneH)
                                        ctx.lineTo(w - padX, paneY)
                                        ctx.stroke()

                                        // ">_" terminal prompt inside the dropdown pane
                                        ctx.strokeStyle = sel ? accText : fg
                                        ctx.lineWidth = 2.2
                                        ctx.lineCap = "round"
                                        ctx.lineJoin = "round"
                                        ctx.beginPath()
                                        ctx.moveTo(14, 17)
                                        ctx.lineTo(21, 22.5)
                                        ctx.lineTo(14, 28)
                                        ctx.stroke()

                                        ctx.beginPath()
                                        ctx.moveTo(25, 28)
                                        ctx.lineTo(36, 28)
                                        ctx.stroke()

                                        // Downward drop chevron underneath the terminal pane
                                        ctx.strokeStyle = accText
                                        ctx.lineWidth = 2.0
                                        ctx.beginPath()
                                        ctx.moveTo(w * 0.5 - 6, 43)
                                        ctx.lineTo(w * 0.5, 48)
                                        ctx.lineTo(w * 0.5 + 6, 43)
                                        ctx.stroke()
                                    }
                                }
                            }

                            // Crisp themed monogram badge when no icon image is available
                            Rectangle {
                                anchors.centerIn: parent
                                width: 54
                                height: 54
                                radius: hud.badgeRadius
                                visible: !iconTile.isScratchTerm && appImg.status !== Image.Ready
                                color: iconTile.selected
                                    ? Qt.alpha(theme.accent, theme.light ? 0.24 : 0.30)
                                    : Qt.alpha(theme.foreground, 0.11)
                                border.width: 1
                                border.color: iconTile.selected
                                    ? Qt.alpha(theme.accentText, 0.50)
                                    : Qt.alpha(theme.foreground, 0.14)

                                Text {
                                    anchors.centerIn: parent
                                    text: hud.appMonogram(iconTile.modelData)
                                    textFormat: Text.PlainText
                                    font.pixelSize: 24
                                    font.weight: Font.DemiBold
                                    color: iconTile.selected ? theme.accentText : theme.foreground
                                }
                            }

                            Image {
                                id: appImg
                                anchors.centerIn: parent
                                width: 58
                                height: 58
                                sourceSize: Qt.size(128, 128)
                                source: hud.iconUrlFor(iconTile.modelData)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                asynchronous: false
                                visible: !iconTile.isScratchTerm && status === Image.Ready
                            }
                        }

                        // Tiny subtle dot for minimized windows
                        Rectangle {
                            visible: iconTile.isMinimized
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 5
                            width: 5
                            height: 5
                            radius: 2.5
                            color: Qt.alpha(theme.foreground, 0.55)
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: function(mouse) {
                                const pt = mapToItem(hud.contentItem, mouse.x, mouse.y)
                                if (!hud.pointerArmed) {
                                    if (hud.lastPointerX < 0) {
                                        hud.lastPointerX = pt.x
                                        hud.lastPointerY = pt.y
                                        return
                                    }
                                    if (Math.abs(pt.x - hud.lastPointerX) + Math.abs(pt.y - hud.lastPointerY) < 4)
                                        return
                                    hud.pointerArmed = true
                                }
                                hud.lastPointerX = pt.x
                                hud.lastPointerY = pt.y
                                if (hud.selectedIndex !== iconTile.index)
                                    hud.selectedIndex = iconTile.index
                            }
                            onClicked: {
                                hud.selectedIndex = iconTile.index
                                hud.commit()
                            }
                        }
                    }
                }
            }

            // Single active title + subtle app/space subtitle centered below the icon row
            ColumnLayout {
                id: hudTitleBlock
                Layout.fillWidth: true
                visible: hud.displayFrames.length > 0
                spacing: 2
                transformOrigin: Item.Center

                ParallelAnimation {
                    id: hudTitleSlipAnim
                    NumberAnimation {
                        target: hudTitleBlock
                        property: "scale"
                        from: hud.motion(1) > 0 ? 0.965 : 1.0
                        to: 1.0
                        duration: hud.motion(115)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: hudTitleBlock
                        property: "opacity"
                        from: hud.motion(1) > 0 ? 0.62 : 1.0
                        to: 1.0
                        duration: hud.motion(105)
                        easing.type: Easing.OutCubic
                    }
                }

                Text {
                    id: hudActiveTitle
                    objectName: "hudActiveTitle"
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: theme.foreground
                    text: hud.selectedFrame ? (hud.selectedFrame.title || hud.selectedFrame.app || "") : ""
                }

                Text {
                    id: hudActiveSubtitle
                    objectName: "hudActiveSubtitle"
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    color: Qt.alpha(theme.foreground, 0.62)
                    text: hud.spaceSubtitle(hud.selectedFrame)
                }
            }

            // Empty state when no open windows exist anywhere
            Text {
                visible: hud.displayFrames.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                font.pixelSize: 13
                color: Qt.alpha(theme.foreground, 0.68)
                text: qsTr("Empty")
            }
        }
    }
}
