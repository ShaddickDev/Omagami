import QtQuick
import "../Interaction.js" as Ix

// How big a gallery draws its tiles, the way a file manager offers it: three
// small buttons, each drawn as the grid it gives (2, 3 or 4 across). Arrow
// keys step between them. Bound to backend.galleryView.
Item {
    id: picker
    readonly property var sizes: [
        { key: "large", across: 2, label: qsTr("Large tiles") },
        { key: "medium", across: 3, label: qsTr("Medium tiles") },
        { key: "small", across: 4, label: qsTr("Small tiles") }
    ]
    readonly property int activeIndex: Math.max(0, sizes.findIndex(s => s.key === backend.galleryView))

    implicitWidth: row.implicitWidth
    implicitHeight: 34
    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Tile size")

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        layoutDirection: window.rightToLeft ? Qt.RightToLeft : Qt.LeftToRight

        Repeater {
            model: picker.sizes
            delegate: Rectangle {
                id: button
                required property var modelData
                required property int index
                readonly property bool chosen: index === picker.activeIndex
                width: 32
                height: 32
                radius: window.uiRadius
                color: chosen ? Qt.alpha(theme.accent, Ix.selected * 0.7)
                    : Qt.alpha(theme.foreground, press.stateLayer)
                border.width: chosen ? 1 : 0
                border.color: Qt.alpha(theme.accentText, 0.6)
                scale: press.pressed ? Ix.pressScale : 1
                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                // The grid this size gives, in miniature.
                Grid {
                    anchors.centerIn: parent
                    readonly property int across: button.modelData.across
                    readonly property real cell: (16 - (across - 1) * 1.5) / across
                    columns: across
                    spacing: 1.5
                    Repeater {
                        model: parent.across * parent.across
                        delegate: Rectangle {
                            width: parent.cell
                            height: parent.cell
                            radius: Math.min(1.5, width / 3)
                            color: button.chosen ? theme.accentText
                                : press.hovered ? theme.foreground : Qt.alpha(theme.foreground, 0.55)
                        }
                    }
                }

                Pressable {
                    id: press
                    name: button.modelData.label
                    group: "gallerySize"
                    onActivated: backend.galleryView = button.modelData.key
                }
            }
        }
    }
}
