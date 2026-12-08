import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Rectangle {
    default property alias content: cardCol.data
    Layout.fillWidth: true
    implicitHeight: cardCol.implicitHeight + window.cardPadding * 2
    radius: window.cardRadius
    color: window.cardFill
    border.color: window.cardBorder
    border.width: 1

    ColumnLayout {
        id: cardCol
        anchors.fill: parent
        anchors.margins: window.cardPadding
        spacing: window.cardSpacing
    }
}
