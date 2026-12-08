import QtQuick
import QtQuick.Controls
import "../Interaction.js" as Ix

// One choice from a longer list (sort orders, time ranges): a quiet button
// naming the current choice; the list folds down from it on demand.
// Same API as SegmentedBar: items [{ key, label }], currentId, picked.
ComboBox {
    id: menu
    property var items: []
    property string currentId: ""
    property string name: ""
    signal picked(string value)

    model: items
    textRole: "label"
    valueRole: "key"
    currentIndex: {
        for (let i = 0; i < items.length; ++i)
            if (items[i] && items[i].key === currentId)
                return i
        return -1
    }
    onActivated: function(index) {
        if (index >= 0 && index < items.length && items[index].key !== currentId)
            picked(items[index].key)
    }
    implicitHeight: 32
    implicitWidth: label.implicitWidth + chevron.width + 30
    hoverEnabled: true
    font.pixelSize: 12
    opacity: enabled ? 1 : Ix.disabledOpacity
    Accessible.name: name

    contentItem: Item {
        RelayLabel {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            text: menu.displayText
            font.pixelSize: 12
            font.weight: Font.Medium
            color: menu.down ? theme.accentText : theme.foreground
        }
    }
    indicator: Canvas {
        id: chevron
        width: 10
        height: 6
        x: menu.width - width - 10
        y: (menu.height - height) / 2
        rotation: menu.popup.visible ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.beginPath(); ctx.moveTo(1, 1); ctx.lineTo(width / 2, height - 1); ctx.lineTo(width - 1, 1)
            ctx.lineWidth = 1.5; ctx.strokeStyle = Qt.alpha(theme.foreground, 0.7); ctx.stroke()
        }
    }
    background: Rectangle {
        radius: window.uiRadius
        color: Qt.alpha(theme.foreground, (menu.popup.visible ? Ix.selected * 0.5 : 0)
            + (menu.pressed ? Ix.pressed : menu.hovered ? Ix.hover : 0))
        border.width: 1
        border.color: menu.popup.visible ? Qt.alpha(theme.accentText, 0.55)
            : Qt.alpha(theme.foreground, menu.hovered ? 0.18 : 0.10)
        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
        FocusRing { controlRadius: parent.radius; shown: menu.visualFocus }
    }
    HoverHandler { cursorShape: menu.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

    delegate: ItemDelegate {
        id: row
        required property var modelData
        required property int index
        readonly property bool chosen: modelData.key === menu.currentId
        width: ListView.view ? ListView.view.width : menu.width
        implicitHeight: 30
        highlighted: menu.highlightedIndex === index
        contentItem: Item {
            RelayLabel {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 4
                text: row.modelData.label
                font.pixelSize: 12
                font.weight: row.chosen ? Font.DemiBold : Font.Normal
                color: row.chosen ? theme.accentText : theme.foreground
            }
            RelayLabel {
                visible: row.chosen
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 4
                text: "✓"
                font.pixelSize: 12
                color: theme.accentText
            }
        }
        background: Rectangle {
            radius: window.uiRadius - 1
            color: row.highlighted || row.hovered ? Qt.alpha(theme.foreground, Ix.hover * 1.6) : "transparent"
        }
    }

    popup: Popup {
        y: menu.height + 4
        width: Math.max(menu.width, 168)
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 320)
        padding: 4
        transformOrigin: Item.Top
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: menu.delegateModel
            currentIndex: menu.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
        }
        background: Rectangle {
            radius: window.uiRadius + 2
            color: theme.background
            border.width: 1
            border.color: Qt.alpha(theme.foreground, 0.18)
        }
        // The list folds down from the button it belongs to (plan §6, Fold).
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: window.fade(1) > 0 ? 0.0 : 1.0; to: 1.0; duration: window.fade(Ix.medium); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: window.motion(1) > 0 ? Ix.foldFrom : 1.0; to: 1.0; duration: window.motion(Ix.long); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: window.fade(Ix.exit(Ix.medium)); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: window.motion(1) > 0 ? Ix.foldFrom : 1.0; duration: window.motion(Ix.exit(Ix.medium)); easing.type: Easing.InCubic }
            }
        }
    }
}
