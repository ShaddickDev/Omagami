import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


ColumnLayout {
    id: snapChoices
    spacing: window.titlebarPopup ? 4 : 10

    RowLayout {
        Layout.fillWidth: true
        visible: !window.titlebarPopup
        spacing: 8

        Rectangle {
            implicitWidth: 28
            implicitHeight: 28
            radius: window.chipRadius
            color: Qt.alpha(theme.accent, 0.16)
            border.color: Qt.alpha(theme.accent, 0.4)
            RelayLabel {
                anchors.centerIn: parent
                text: "▣"
                color: theme.accentText
                font.pixelSize: 14
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            RelayLabel {
                Layout.fillWidth: true
                text: window.snapTarget?.title || window.snapTarget?.app || ""
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            RelayLabel {
                Layout.fillWidth: true
                visible: (window.snapTarget?.app || "").length > 0
                text: window.snapTarget?.app || ""
                font.pixelSize: 11
                color: window.subtleForeground
            }
        }
        Rectangle {
            visible: window.snapCompanionCount > 0
            radius: window.chipRadius
            color: Qt.alpha(theme.accent, 0.14)
            border.color: Qt.alpha(theme.accent, 0.35)
            implicitWidth: companionLabel.implicitWidth + 12
            implicitHeight: 22
            RelayLabel {
                id: companionLabel
                anchors.centerIn: parent
                text: qsTr("+%1 auto-placed").arg(window.snapCompanionCount)
                font.pixelSize: 11
                font.weight: Font.Medium
                color: theme.accentText
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: !window.titlebarPopup || width >= 280 ? 3 : width >= 155 ? 2 : 1
        columnSpacing: window.titlebarPopup ? 8 : 10
        rowSpacing: window.titlebarPopup ? 5 : 10

        Repeater {
            model: window.layouts
            delegate: ColumnLayout {
                id: preset
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: 1
                spacing: window.titlebarPopup ? 3 : 5

                Item {
                    id: diagram
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    readonly property int activeSlot: {
                        let found = -1
                        for (let i = 0; i < zones.count; ++i) {
                            const candidate = zones.itemAt(i) as Button
                            const active = !!candidate && (candidate.hovered || candidate.activeFocus)
                            if (active && found < 0)
                                found = i
                        }
                        return found
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -2
                        radius: Math.min(10, theme.radius)
                        color: Qt.alpha(theme.background, 0.32)
                        border.color: Qt.alpha(theme.foreground, 0.12)
                    }
                    Repeater {
                        id: zones
                        model: preset.modelData.slots
                        delegate: Button {
                            id: zone
                            required property var modelData
                            required property int index
                            readonly property bool companionPreview: !preset.modelData.tile
                                && diagram.activeSlot >= 0
                                && index !== diagram.activeSlot
                                && (index < diagram.activeSlot ? index : index - 1) < window.snapCompanionCount
                            x: diagram.width * modelData[0] / preset.modelData.columns
                            y: diagram.height * modelData[1] / preset.modelData.rows
                            width: Math.max(0, diagram.width * modelData[2] / preset.modelData.columns - 3)
                            height: Math.max(0, diagram.height / preset.modelData.rows - 3)
                            // Not held back until the frame list has loaded: the
                            // snap acts on the address it was opened for, and the
                            // boxes light up under the pointer from the start.
                            enabled: !backend.busy
                            hoverEnabled: true
                            background: Rectangle {
                                radius: Math.min(7, theme.radius)
                                color: Qt.alpha(theme.accent, zone.down ? 0.55
                                    : zone.hovered || zone.activeFocus ? 0.36
                                    : zone.companionPreview ? 0.22 : 0.115)
                                border.color: Qt.alpha(theme.accent, zone.hovered || zone.activeFocus ? 0.94
                                    : zone.companionPreview ? 0.60 : 0.34)
                                scale: zone.down ? 0.96 : (zone.hovered || zone.activeFocus ? 1.02 : 1.0)
                                clip: true
                                transform: Rotation {
                                    origin.x: width / 2
                                    origin.y: height
                                    axis { x: 1; y: 0; z: 0 }
                                    angle: zone.down ? 6 : (zone.hovered || zone.activeFocus ? -5 : 0)
                                    Behavior on angle {
                                        NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                                    }
                                }
                                // Crisp origami corner-fold crease on the hovered/active snap zone
                                Canvas {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    width: 11
                                    height: 11
                                    opacity: zone.hovered || zone.activeFocus ? 0.95 : 0.0
                                    Behavior on opacity {
                                        NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                    }
                                    readonly property color foldColor: theme.accent
                                    onFoldColorChanged: requestPaint()
                                    onOpacityChanged: if (opacity > 0) requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.beginPath()
                                        ctx.moveTo(0, 0)
                                        ctx.lineTo(width, 0)
                                        ctx.lineTo(width, height)
                                        ctx.closePath()
                                        ctx.fillStyle = Qt.alpha(foldColor, 0.72)
                                        ctx.fill()
                                    }
                                }
                                Behavior on color {
                                    ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                }
                                Behavior on border.color {
                                    ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                }
                                Behavior on scale {
                                    NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic }
                                }
                            }
                            objectName: preset.modelData.tile ? "tileAction"
                                : preset.index === 0 && index === 0 ? "firstSnapAction" : ""
                            Accessible.name: preset.modelData.tile ? preset.modelData.name
                                : qsTr("%1, zone %2").arg(preset.modelData.name).arg(index + 1)
                            contentItem: Text {
                                text: preset.modelData.tile ? "▦" : ""
                                color: theme.accentText
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: 20
                            }
                            padding: 0
                            onClicked: {
                                if (preset.modelData.tile)
                                    backend.tileWindow(window.snapAddress)
                                else
                                    backend.snapWindow(window.snapAddress, preset.modelData.columns,
                                                       preset.modelData.rows, preset.modelData.slots, index)
                            }
                        }
                    }
                }
                RelayLabel {
                    Layout.fillWidth: true
                    text: preset.modelData.name
                    font.pixelSize: window.titlebarPopup ? 11 : 12
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }
}
