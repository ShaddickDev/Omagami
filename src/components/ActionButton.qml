import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


AbstractButton {
    id: btn
    property bool primary: false
    property bool active: false
    property bool danger: false
    property bool ghost: false
    property string hint: ""
    property bool dot: false
    property color dotColor: theme.accent
    property int buttonHeight: 32
    padding: 0
    leftPadding: 12
    rightPadding: 12
    topPadding: 0
    bottomPadding: 0
    implicitWidth: Math.max(btnRow.implicitWidth + leftPadding + rightPadding, 56)
    implicitHeight: buttonHeight
    hoverEnabled: true
    focusPolicy: Qt.TabFocus

    // State layer over the variant's base fill (Ix.hover / Ix.pressed).
    readonly property real stateLayer: !enabled ? 0 : down ? Ix.pressed : hovered ? Ix.hover : 0
    Accessible.role: Accessible.Button
    Accessible.name: ToolTip.text.length > 0 ? ToolTip.text : text
    Accessible.description: hint

    background: Rectangle {
        radius: window.uiRadius
        color: !btn.enabled
            ? Qt.alpha(theme.foreground, btn.ghost ? 0.0 : Ix.disabledFill)
            : btn.primary
                ? (btn.down ? Qt.darker(theme.accent, 1.15)
                   : btn.hovered ? Qt.lighter(theme.accent, theme.light ? 0.94 : 1.08)
                   : theme.accent)
                : btn.danger
                    ? Qt.alpha(window.dangerColor, 0.09 + btn.stateLayer)
                    : btn.active
                        ? Qt.alpha(theme.accent, Ix.selected + btn.stateLayer)
                        : btn.ghost
                            ? Qt.alpha(theme.foreground, btn.stateLayer * 1.5)
                            : Qt.alpha(theme.foreground, 0.07 + btn.stateLayer)
        border.width: btn.primary || btn.ghost ? 0 : 1
        border.color: !btn.enabled
            ? Qt.alpha(theme.foreground, 0.06)
            : btn.danger
                ? Qt.alpha(window.dangerColor, btn.hovered ? 0.72 : 0.34)
                : btn.active
                    ? Qt.alpha(theme.accentText, 0.60)
                    : Qt.alpha(theme.foreground, btn.hovered ? 0.18 : 0.11)
        scale: btn.down ? Ix.pressScale : 1

        FocusRing { controlRadius: window.uiRadius; shown: btn.visualFocus }
        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
    }

    contentItem: Item {
        implicitWidth: btnRow.implicitWidth
        implicitHeight: btnRow.implicitHeight

        RowLayout {
            id: btnRow
            anchors.centerIn: parent
            spacing: 6

            Rectangle {
                visible: btn.dot
                implicitWidth: 7
                implicitHeight: 7
                radius: 3.5
                color: btn.dotColor
                Layout.alignment: Qt.AlignVCenter
            }
            RelayLabel {
                text: btn.text
                font.pixelSize: 12
                font.weight: btn.primary || btn.active ? Font.DemiBold : Font.Medium
                color: !btn.enabled
                    ? Qt.alpha(theme.foreground, Ix.disabledContent)
                    : btn.primary ? theme.accentForeground
                    : btn.danger ? window.dangerColor
                    : btn.active ? theme.accentText
                    : theme.foreground
                Layout.alignment: Qt.AlignVCenter
            }
            Keycap {
                visible: btn.hint.length > 0
                label: btn.hint
                compact: true
                accented: btn.active
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }
    HoverHandler { cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
}
