import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Row {
    id: chord
    property var parts: []
    property bool accented: false
    property bool compact: false
    property bool joinWithPlus: true
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    spacing: 4

    Repeater {
        model: chord.parts
        delegate: Row {
            required property string modelData
            required property int index
            spacing: 4

            RelayLabel {
                visible: index > 0 && chord.joinWithPlus
                text: "+"
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: chord.compact ? 10 : 11
                color: window.subtleForeground
            }
            Keycap {
                label: modelData
                accented: chord.accented
                compact: chord.compact
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
