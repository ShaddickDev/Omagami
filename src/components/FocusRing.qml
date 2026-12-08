import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


// Keyboard focus ring: 2 px, 2 px outside its control, so it is never
// confused with a border or hover. Put it inside a control's background.
Rectangle {
    property real controlRadius: 0
    property bool shown: false
    anchors.fill: parent
    anchors.margins: -(Ix.ringWidth + Ix.ringOffset)
    radius: controlRadius > 0 ? controlRadius + Ix.ringWidth + Ix.ringOffset : 0
    color: "transparent"
    border.width: Ix.ringWidth
    border.color: window.focusRingColor
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
}
