import QtQuick
import QtQuick.Layouts
import "../Interaction.js" as Ix

// Graded levels (more motion, less motion, none) as a pleated strip of
// paper: every option is a panel folded back along its creases, and the one
// chosen lies flat, lit, with its corner dog-eared. Picking another unfolds
// it and folds the old one away; hovering lifts a panel part-way. The order
// still reads as a scale. Same API as SegmentedBar: items, currentId, picked.
Item {
    id: detent
    property var items: []
    property string currentId: ""
    property string name: ""
    signal picked(string value)

    readonly property int count: items.length
    readonly property int activeIndex: {
        for (let i = 0; i < items.length; ++i)
            if (items[i] && items[i].key === currentId)
                return i
        return 0
    }

    implicitWidth: Math.max(220, count * 84)
    implicitHeight: 38
    opacity: enabled ? 1 : Ix.disabledOpacity
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Slider
    Accessible.name: name
    Accessible.description: items[activeIndex] ? items[activeIndex].label : ""
    Accessible.focusable: true

    Keys.onPressed: function(event) {
        const forward = window.rightToLeft ? Qt.Key_Left : Qt.Key_Right
        const back = window.rightToLeft ? Qt.Key_Right : Qt.Key_Left
        let next = -1
        if (event.key === forward || event.key === Qt.Key_Up) next = Math.min(count - 1, activeIndex + 1)
        else if (event.key === back || event.key === Qt.Key_Down) next = Math.max(0, activeIndex - 1)
        else if (event.key === Qt.Key_Home) next = 0
        else if (event.key === Qt.Key_End) next = count - 1
        if (next < 0)
            return
        event.accepted = true
        if (next !== activeIndex)
            picked(items[next].key)
    }

    Row {
        id: strip
        anchors.fill: parent
        layoutDirection: window.rightToLeft ? Qt.RightToLeft : Qt.LeftToRight
        spacing: 0

        Repeater {
            model: detent.items
            delegate: Item {
                id: panel
                required property var modelData
                required property int index
                readonly property bool chosen: index === detent.activeIndex
                // Panels fold away from the chosen one, like paper pleated
                // on either side of the page you're reading.
                readonly property int side: index < detent.activeIndex ? -1 : 1
                width: detent.width / Math.max(1, detent.count)
                height: detent.height
                z: chosen ? 2 : hit.containsMouse ? 1 : 0

                Rectangle {
                    id: paper
                    anchors.fill: parent
                    anchors.leftMargin: 1
                    anchors.rightMargin: 1
                    radius: window.uiRadius
                    antialiasing: true
                    color: panel.chosen ? Qt.alpha(theme.accent, Ix.selected * 0.75)
                        : Qt.alpha(theme.foreground, hit.containsMouse ? 0.08 : 0.045)
                    border.width: 1
                    border.color: panel.chosen ? Qt.alpha(theme.accentText, 0.7) : window.cardBorder
                    Behavior on color { ColorAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }

                    // The shade a fold casts: darker towards the crease it
                    // turns away on.
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        opacity: panel.chosen ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: window.motion(Ix.short) } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: panel.side < 0 ? Qt.rgba(0, 0, 0, hit.containsMouse ? 0.10 : 0.26) : Qt.alpha(theme.foreground, 0.04) }
                            GradientStop { position: 1.0; color: panel.side > 0 ? Qt.rgba(0, 0, 0, hit.containsMouse ? 0.10 : 0.26) : Qt.alpha(theme.foreground, 0.04) }
                        }
                    }

                    RelayLabel {
                        anchors.centerIn: parent
                        width: parent.width - 12
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: panel.modelData.label
                        font.pixelSize: 12
                        font.weight: panel.chosen ? Font.DemiBold : Font.Medium
                        color: panel.chosen ? theme.accentText
                            : hit.containsMouse ? theme.foreground : Qt.alpha(theme.foreground, 0.62)
                        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro) } }
                    }

                    // The dog-ear on the page lying open.
                    Canvas {
                        id: ear
                        readonly property real size: 11
                        anchors.top: parent.top
                        anchors.right: window.rightToLeft ? undefined : parent.right
                        anchors.left: window.rightToLeft ? parent.left : undefined
                        width: size
                        height: size
                        opacity: panel.chosen ? 1 : 0
                        scale: panel.chosen ? 1 : 0.4
                        transformOrigin: window.rightToLeft ? Item.TopLeft : Item.TopRight
                        Behavior on opacity { NumberAnimation { duration: window.fade(Ix.short); easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot } }
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            const s = size
                            if (window.rightToLeft) { ctx.translate(s, 0); ctx.scale(-1, 1) }
                            ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(s, s); ctx.lineTo(0, s); ctx.closePath()
                            ctx.fillStyle = theme.accent; ctx.fill()
                        }
                        Connections { target: theme; function onChanged() { ear.requestPaint() } }
                    }
                }

                // Folded back, a panel sits a little lower than the page
                // lying open; hovering lifts it part-way.
                transform: Scale {
                    origin.x: panel.width / 2
                    origin.y: panel.height / 2
                    yScale: panel.chosen ? 1 : hit.containsMouse ? 0.94 : 0.86
                    Behavior on yScale { NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot } }
                }

                MouseArea {
                    id: hit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: detent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (!panel.chosen) detent.picked(panel.modelData.key)
                    // Held and pulled sideways, the open page follows the
                    // pointer from panel to panel.
                    onPositionChanged: function(mouse) {
                        if (!pressed || detent.count < 2)
                            return
                        const p = mapToItem(strip, mouse.x, mouse.y)
                        let i = Math.floor(p.x / (strip.width / detent.count))
                        if (window.rightToLeft)
                            i = detent.count - 1 - i
                        i = Math.max(0, Math.min(detent.count - 1, i))
                        if (i !== detent.activeIndex)
                            detent.picked(detent.items[i].key)
                    }
                }
            }
        }
    }

    FocusRing { controlRadius: window.uiRadius; shown: detent.activeFocus }
}
