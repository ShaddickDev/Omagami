import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Switch {
    id: sw
    property bool danger: false
    readonly property color activeColor: danger ? window.dangerColor : theme.accent
    implicitWidth: 42
    implicitHeight: 24
    padding: 0
    hoverEnabled: true
    opacity: enabled ? 1.0 : Ix.disabledOpacity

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
