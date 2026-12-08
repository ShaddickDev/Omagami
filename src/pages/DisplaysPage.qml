import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Page 3: Displays Management (matrix dot-grid canvas + display settings)
ColumnLayout {
    property alias arrangementCanvas: arrangementCanvas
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
    // A display moved from the keyboard takes focus back once its tile is rebuilt.
    property string refocusMonitor: ""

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

        SpecimenPicker {
            name: qsTr("Display mode")
            Layout.preferredWidth: 230
            enabled: !backend.busy && !backend.previewActive
            currentId: window.draftDisplayMode
            items: [
                { key: "extend", label: qsTr("Extend"), glyph: "display-extend" },
                { key: "mirror", label: qsTr("Mirror"), glyph: "display-mirror" },
                { key: "single", label: qsTr("Single"), glyph: "display-single" }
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
            enabled: window.motion(1) > 0 && !arrangementCanvas.dragActive
            NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.InOutCubic }
        }
        Behavior on gridPanY {
            enabled: window.motion(1) > 0 && !arrangementCanvas.dragActive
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

                // Ruler guides when a gentle snap engages: a dashed hairline,
                // and at each edge it meets a caret over a few fading ticks.
                if (dragging && (arrangementCanvas.hasSnapGuideX || arrangementCanvas.hasSnapGuideY)) {
                    const ruler = function(px, py, dx, dy) {
                        // (px, py) on the edge; (dx, dy) points into the canvas.
                        const ax = -dy, ay = dx
                        for (let i = -4; i <= 4; ++i) {
                            if (i === 0) continue
                            const len = i % 4 === 0 ? 6 : 3.5
                            ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.6 * (1 - Math.abs(i) / 5.5))
                            ctx.beginPath()
                            ctx.moveTo(px + ax * i * 5, py + ay * i * 5)
                            ctx.lineTo(px + ax * i * 5 + dx * len, py + ay * i * 5 + dy * len)
                            ctx.stroke()
                        }
                        ctx.fillStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.95)
                        ctx.beginPath()
                        ctx.moveTo(px + ax * 4, py + ay * 4)
                        ctx.lineTo(px - ax * 4, py - ay * 4)
                        ctx.lineTo(px + dx * 7, py + dy * 7)
                        ctx.closePath()
                        ctx.fill()
                    }
                    ctx.lineWidth = 1
                    ctx.setLineDash([4, 3])
                    ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.7)
                    ctx.beginPath()
                    if (arrangementCanvas.hasSnapGuideX) {
                        const sx = Math.round(arrangementCanvas.snapGuideX) + 0.5
                        ctx.moveTo(sx, 1)
                        ctx.lineTo(sx, height - 1)
                    }
                    if (arrangementCanvas.hasSnapGuideY) {
                        const sy = Math.round(arrangementCanvas.snapGuideY) + 0.5
                        ctx.moveTo(1, sy)
                        ctx.lineTo(width - 1, sy)
                    }
                    ctx.stroke()
                    ctx.setLineDash([])
                    if (arrangementCanvas.hasSnapGuideX) {
                        const sx = Math.round(arrangementCanvas.snapGuideX) + 0.5
                        ruler(sx, 0, 0, 1)
                        ruler(sx, height, 0, -1)
                    }
                    if (arrangementCanvas.hasSnapGuideY) {
                        const sy = Math.round(arrangementCanvas.snapGuideY) + 0.5
                        ruler(0, sy, 1, 0)
                        ruler(width, sy, -1, 0)
                    }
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

                // Keyboard stand-in for dragging (WCAG 2.5.7): arrows move the
                // display a whole display over, Shift+arrows nudge it 10 px, and
                // the same snap-and-pack as a drop tidies the result.
                activeFocusOnTab: !backend.previewActive
                Accessible.role: Accessible.Button
                Accessible.name: modelData.description || modelData.name
                Accessible.description: qsTr("Arrow keys move this display; Shift moves it 10 px")
                Accessible.selected: selected
                onActiveFocusChanged: if (activeFocus) window.selectedMonitorName = modelData.name
                Keys.onPressed: function(event) {
                    const fine = event.modifiers & Qt.ShiftModifier
                    const w = modelData.logicalWidth || 1920
                    const h = modelData.logicalHeight || 1080
                    let dx = 0, dy = 0
                    if (event.key === Qt.Key_Left) dx = fine ? -10 : -w
                    else if (event.key === Qt.Key_Right) dx = fine ? 10 : w
                    else if (event.key === Qt.Key_Up) dy = fine ? -10 : -h
                    else if (event.key === Qt.Key_Down) dy = fine ? 10 : h
                    else return
                    event.accepted = true
                    const name = modelData.name
                    window.draftMonitors = backend.snapMonitorDrop(window.draftMonitors, name,
                        (modelData.x || 0) + dx, (modelData.y || 0) + dy, fine ? 0 : 20)
                    window.draftDirty = true
                    window.selectedMonitorName = name
                    displaysPage.refocusMonitor = name
                }
                Component.onCompleted: {
                    if (displaysPage.refocusMonitor === modelData.name) {
                        displaysPage.refocusMonitor = ""
                        Qt.callLater(() => monTile.forceActiveFocus(Qt.TabFocusReason))
                    }
                }
                FocusRing { controlRadius: monTile.radius; shown: monTile.activeFocus }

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
                            Accessible.name: qsTr("Enabled")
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
                        opacity: enabled ? 1.0 : Ix.disabledOpacity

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
                            Accessible.name: qsTr("Resolution and refresh rate")
                            background: Rectangle {
                                radius: window.controlRadius
                                color: Qt.alpha(theme.foreground, 0.06 + (modeCombo.pressed ? Ix.pressed : modeCombo.hovered ? Ix.hover : 0))
                                border.width: 1
                                border.color: modeCombo.activeFocus ? theme.accent : window.cardBorder
                                FocusRing { controlRadius: parent.radius; shown: modeCombo.visualFocus }
                                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                            }
                            // The list folds down from the box it belongs to (plan §6, Fold).
                            popup.transformOrigin: Item.Top
                            popup.enter: Transition {
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; from: window.fade(1) > 0 ? 0.0 : 1.0; to: 1.0; duration: window.fade(Ix.medium); easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; from: window.motion(1) > 0 ? Ix.foldFrom : 1.0; to: 1.0; duration: window.motion(Ix.long); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot }
                                }
                            }
                            popup.exit: Transition {
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: window.fade(Ix.exit(Ix.medium)); easing.type: Easing.InCubic }
                                    NumberAnimation { property: "scale"; from: 1.0; to: window.motion(1) > 0 ? Ix.foldFrom : 1.0; duration: window.motion(Ix.exit(Ix.medium)); easing.type: Easing.InCubic }
                                }
                            }
                        }
                    }

                    // Rich Scale selector with logical resolution, percentage, pixel-division quality & effective PPI
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        enabled: !!displaysPage.selectedDraft && !displaysPage.selectedDraft.disabled && !backend.previewActive
                        opacity: enabled ? 1.0 : Ix.disabledOpacity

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
                            Accessible.role: Accessible.Slider
                            Accessible.name: qsTr("Scale")
                            Accessible.description: currentScale.toFixed(2).replace(/\.?0+$/, "") + "×"
                            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro) } }
                            FocusRing { controlRadius: parent.radius; shown: parent.activeFocus }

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

                            Keys.onLeftPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) + (window.rightToLeft ? 1 : -1))
                            Keys.onRightPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) + (window.rightToLeft ? -1 : 1))
                            Keys.onDownPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) - 1)
                            Keys.onUpPressed: commitScaleIndex(displaysPage.nearestScalePresetIndex(currentScale) + 1)
                            Keys.onPressed: function(event) {
                                if (event.key === Qt.Key_Home) { commitScaleIndex(0); event.accepted = true }
                                else if (event.key === Qt.Key_End) { commitScaleIndex(displaysPage.scalePresets.length - 1); event.accepted = true }
                            }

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
                        opacity: enabled ? 1.0 : Ix.disabledOpacity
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
                                Accessible.role: Accessible.Dial
                                Accessible.name: qsTr("Rotation")
                                Accessible.description: displaysPage.activeRotationInfo.label
                                FocusRing { controlRadius: width / 2; shown: rotationDial.activeFocus }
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
