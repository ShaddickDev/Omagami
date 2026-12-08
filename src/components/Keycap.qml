import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Rectangle {
    id: cap
    property string label: ""
    property bool accented: false
    property bool compact: false
    implicitWidth: Math.max(compact ? 20 : 24, capText.implicitWidth + (compact ? 10 : 14))
    implicitHeight: compact ? 20 : 24
    radius: Math.min(5, theme.radius)
    color: accented
        ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
        : Qt.alpha(theme.foreground, theme.light ? 0.08 : 0.11)
    border.color: accented
        ? Qt.alpha(theme.accent, 0.55)
        : Qt.alpha(theme.foreground, theme.light ? 0.20 : 0.22)
    border.width: 1

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        height: 2
        radius: Math.min(4, theme.radius)
        color: Qt.alpha(cap.accented ? theme.accent : theme.foreground, 0.16)
    }

    RelayLabel {
        id: capText
        anchors.centerIn: parent
        text: cap.label
        font.pixelSize: cap.compact ? 10 : 11
        font.weight: Font.DemiBold
        color: cap.accented ? theme.accentText : theme.foreground
    }
}
