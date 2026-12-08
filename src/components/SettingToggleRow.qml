import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


RowLayout {
    id: toggleRow
    property string title: ""
    property string subtitle: ""
    property bool checked: false
    signal toggled(bool value)

    Layout.fillWidth: true
    spacing: 12
    opacity: enabled ? 1.0 : Ix.disabledOpacity

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 1
        // The label is part of the target (Fitts): clicking it toggles too.
        TapHandler { onTapped: toggleRow.toggled(!toggleRow.checked) }
        HoverHandler { cursorShape: toggleRow.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        RelayLabel {
            Layout.fillWidth: true
            text: toggleRow.title
            font.pixelSize: 13
            font.weight: Font.Medium
        }
        RelayLabel {
            Layout.fillWidth: true
            visible: toggleRow.subtitle.length > 0
            text: toggleRow.subtitle
            font.pixelSize: 11
            color: window.subtleForeground
            wrapMode: Text.WordWrap
        }
    }
    TogglePill {
        id: rowSwitch
        Accessible.name: toggleRow.title
        Accessible.description: toggleRow.subtitle
        onToggled: toggleRow.toggled(checked)
        Binding on checked {
            value: toggleRow.checked
        }
    }
}
