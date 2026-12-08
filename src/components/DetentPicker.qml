import QtQuick
import QtQuick.Layouts
import "../Interaction.js" as Ix

// Graded levels (more motion, less motion, none) as notches on one track:
// the knob clicks into a detent, so the options read as a scale, not as
// unrelated tabs. Same API as SegmentedBar: items, currentId, picked.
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
    // Notch centres sit inside a margin so the first and last labels fit.
    readonly property real inset: 28
    function notchX(i) {
        if (count < 2) return width / 2
        const t = i / (count - 1)
        return inset + (window.rightToLeft ? 1 - t : t) * (width - inset * 2)
    }

    implicitWidth: Math.max(220, count * 80)
    implicitHeight: 46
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

    // The track and the stretch already travelled.
    Rectangle {
        id: track
        y: 9
        x: detent.inset
        width: detent.width - detent.inset * 2
        height: 3
        radius: 1.5
        color: Qt.alpha(theme.foreground, 0.16)
    }
    Rectangle {
        y: track.y
        height: track.height
        radius: 1.5
        color: Qt.alpha(theme.accent, 0.7)
        x: window.rightToLeft ? knob.x + knob.width / 2 : track.x
        width: window.rightToLeft ? track.x + track.width - x : knob.x + knob.width / 2 - track.x
    }

    Repeater {
        id: notches
        model: detent.items
        delegate: Item {
            id: stop
            required property var modelData
            required property int index
            readonly property bool chosen: index === detent.activeIndex
            x: detent.notchX(index) - width / 2
            y: 0
            width: Math.max(label.implicitWidth + 12, 44)
            height: detent.height

            Rectangle {
                x: (parent.width - width) / 2
                y: track.y - 2
                width: 7
                height: 7
                radius: 3.5
                color: stop.index <= detent.activeIndex ? theme.accent : Qt.alpha(theme.foreground, 0.30)
            }
            RelayLabel {
                id: label
                anchors.horizontalCenter: parent.horizontalCenter
                y: 22
                text: stop.modelData.label
                font.pixelSize: 11
                font.weight: stop.chosen ? Font.DemiBold : Font.Medium
                color: stop.chosen ? theme.accentText
                    : hit.containsMouse ? theme.foreground : Qt.alpha(theme.foreground, 0.66)
                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro) } }
            }
            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: detent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (!stop.chosen) detent.picked(stop.modelData.key)
            }
        }
    }

    // The knob clicks from notch to notch.
    Rectangle {
        id: knob
        width: 15
        height: 15
        radius: 7.5
        y: track.y + track.height / 2 - height / 2
        x: detent.notchX(detent.activeIndex) - width / 2
        color: theme.accent
        border.width: 2
        border.color: theme.background
        Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        FocusRing { controlRadius: knob.radius; shown: detent.activeFocus }
    }
}
