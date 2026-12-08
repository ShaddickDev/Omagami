import QtQuick
import "../Interaction.js" as Ix

// A thin progress bar (plan §4.5): value 0..1 fills it; a negative value means
// "working, length unknown" and runs a sliding segment instead. With motion
// reduced or off the unknown case holds still at a third, so it still reads
// as busy without moving.
Rectangle {
    id: strip
    property real value: -1
    readonly property bool indeterminate: value < 0
    implicitHeight: 3
    radius: height / 2
    color: Qt.alpha(theme.foreground, 0.12)
    clip: true
    Accessible.role: Accessible.ProgressBar
    Accessible.name: indeterminate ? qsTr("Working") : Math.round(value * 100) + "%"

    Rectangle {
        id: fill
        height: parent.height
        radius: parent.radius
        color: theme.accent
        width: strip.indeterminate ? parent.width / 3 : parent.width * Math.max(0, Math.min(1, strip.value))
        x: strip.indeterminate && window.motion(1) <= 0 ? parent.width / 3 : 0
        Behavior on width {
            enabled: !strip.indeterminate
            NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
        }
    }

    NumberAnimation {
        target: fill
        property: "x"
        from: -strip.width / 3
        to: strip.width
        duration: Ix.busyLoop
        loops: Animation.Infinite
        easing.type: Easing.InOutCubic
        running: strip.visible && strip.indeterminate && window.motion(1) > 0
    }
}
