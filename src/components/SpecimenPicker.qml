import QtQuick
import QtQuick.Layouts
import "../Interaction.js" as Ix

// Choices you can picture, shown as small drawn specimens of their result.
// The chosen one is marked by a dog-ear: its top corner folds over in the
// accent. It's the one place Omagami folds its paper for "chosen".
// Same API as SegmentedBar: items [{ key, label, glyph }], currentId, picked.
Item {
    id: picker
    property var items: []
    property string currentId: ""
    property string name: ""
    // A second-level choice: shorter tiles, specimen beside its label.
    property bool dense: false
    signal picked(string value)

    readonly property int activeIndex: {
        for (let i = 0; i < items.length; ++i)
            if (items[i] && items[i].key === currentId)
                return i
        return -1
    }
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    opacity: enabled ? 1 : Ix.disabledOpacity
    Accessible.role: Accessible.Grouping
    Accessible.name: name

    RowLayout {
        id: row
        anchors.fill: parent
        spacing: 8

        Repeater {
            id: rep
            model: picker.items
            delegate: Rectangle {
                id: tile
                required property var modelData
                required property int index
                readonly property bool chosen: picker.currentId === modelData.key
                property alias pressItem: press
                objectName: modelData.objectName || ""
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.minimumWidth: 64
                implicitHeight: picker.dense ? 44 : (window.isCompact ? 64 : 72)
                radius: window.uiRadius + 2
                color: chosen ? Qt.alpha(theme.accent, Ix.selected * 0.6)
                    : Qt.alpha(theme.foreground, 0.035 + press.stateLayer)
                border.width: chosen ? 1.5 : 1
                border.color: chosen ? Qt.alpha(theme.accentText, 0.75) : window.cardBorder
                scale: press.pressed ? Ix.pressScale : 1
                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                GridLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    anchors.leftMargin: picker.dense ? 12 : 6
                    anchors.topMargin: picker.dense ? 6 : 8
                    columns: picker.dense ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 4
                    SpecimenGlyph {
                        Layout.alignment: picker.dense ? Qt.AlignVCenter : Qt.AlignHCenter
                        Layout.fillHeight: !picker.dense
                        Layout.preferredWidth: picker.dense ? 42 : 56
                        Layout.preferredHeight: picker.dense ? 28 : -1
                        kind: tile.modelData.glyph || ""
                        chosen: tile.chosen
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        horizontalAlignment: picker.dense ? Text.AlignLeft : Text.AlignHCenter
                        Layout.alignment: Qt.AlignVCenter
                        elide: Text.ElideRight
                        text: tile.modelData.label
                        font.pixelSize: 11
                        font.weight: tile.chosen ? Font.DemiBold : Font.Medium
                        color: tile.chosen ? theme.accentText : Qt.alpha(theme.foreground, 0.78)
                    }
                }

                // The dog-ear: a triangle of accent folded over the corner,
                // with the paper's underside showing beneath it.
                Canvas {
                    id: ear
                    readonly property real size: 13
                    anchors.top: parent.top
                    anchors.right: window.rightToLeft ? undefined : parent.right
                    anchors.left: window.rightToLeft ? parent.left : undefined
                    width: size
                    height: size
                    opacity: tile.chosen ? 1 : 0
                    scale: tile.chosen ? 1 : 0.4
                    transformOrigin: window.rightToLeft ? Item.TopLeft : Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: window.fade(Ix.short); easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: window.motion(Ix.medium); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot } }
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        const s = size, r = tile.radius
                        if (window.rightToLeft) { ctx.translate(s, 0); ctx.scale(-1, 1) }
                        // the folded flap
                        ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(s, s); ctx.lineTo(0, s); ctx.closePath()
                        ctx.fillStyle = theme.accent; ctx.fill()
                        ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(s, s)
                        ctx.lineWidth = 1; ctx.strokeStyle = Qt.alpha(theme.accentForeground, 0.35); ctx.stroke()
                    }
                    Connections { target: theme; function onChanged() { ear.requestPaint() } }
                }

                Pressable {
                    id: press
                    name: tile.modelData.label
                    description: picker.name
                    role: Accessible.RadioButton
                    checkable: true
                    checked: tile.chosen
                    focusable: tile.chosen || activeFocus || (picker.activeIndex < 0 && tile.index === 0)
                    onActivated: picker.picked(tile.modelData.key)
                    onUnhandledKey: function(event) { picker.step(event, tile.index) }
                }
            }
        }
    }

    // Arrows move the choice within the group (one Tab stop for all).
    function step(event, from) {
        const forward = window.rightToLeft ? Qt.Key_Left : Qt.Key_Right
        const back = window.rightToLeft ? Qt.Key_Right : Qt.Key_Left
        const n = items.length
        let next = -1
        if (event.key === forward || event.key === Qt.Key_Down) next = (from + 1) % n
        else if (event.key === back || event.key === Qt.Key_Up) next = (from - 1 + n) % n
        else if (event.key === Qt.Key_Home) next = 0
        else if (event.key === Qt.Key_End) next = n - 1
        if (next < 0 || !enabled)
            return
        event.accepted = true
        picked(items[next].key)
        const target = rep.itemAt(next)
        if (target)
            Qt.callLater(() => target.pressItem.forceActiveFocus(Qt.TabFocusReason))
    }
}
