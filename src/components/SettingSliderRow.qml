import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


ColumnLayout {
    id: sliderRow
    property string title: ""
    // False when a card around it already names it and shows its value.
    property bool showHeader: true
    property int titleSize: 13
    property color titleColor: theme.foreground
    property string valueText: ""
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property bool sliderEnabled: true
    property bool resettable: false
    // True while the value comes from the theme rather than the user.
    property bool followsTheme: false
    property string resetLabel: qsTr("Use theme")
    readonly property bool effectiveEnabled: enabled && sliderEnabled
    // Held down by the pointer: a drag is still going on.
    readonly property bool pressed: customSlider.pressed
    signal moved(real newValue)
    signal resetRequested()

    Layout.fillWidth: true
    spacing: 4
    opacity: effectiveEnabled ? 1.0 : Ix.disabledOpacity

    RowLayout {
        visible: sliderRow.showHeader
        Layout.fillWidth: true
        spacing: 6
        RelayLabel {
            Layout.fillWidth: true
            text: sliderRow.title
            font.pixelSize: sliderRow.titleSize
            color: sliderRow.titleColor
            font.weight: Font.Medium
        }
        Rectangle {
            visible: sliderRow.resettable
            radius: window.chipRadius
            color: Qt.alpha(theme.foreground, 0.07 + resetPress.stateLayer * 1.4)
            border.width: 1
            border.color: Qt.alpha(theme.foreground, 0.18)
            implicitWidth: resetChipLabel.implicitWidth + 12
            implicitHeight: 20
            RelayLabel {
                id: resetChipLabel
                anchors.centerIn: parent
                text: "↺ " + sliderRow.resetLabel
                font.pixelSize: 10
                font.weight: Font.Medium
                color: resetPress.hovered ? theme.foreground : window.subtleForeground
            }
            Pressable {
                id: resetPress
                name: sliderRow.resetLabel
                description: sliderRow.title
                onActivated: sliderRow.resetRequested()
            }
        }
        Rectangle {
            radius: window.chipRadius
            color: sliderRow.followsTheme ? Qt.alpha(theme.foreground, 0.06) : Qt.alpha(theme.accent, 0.14)
            border.color: sliderRow.followsTheme ? Qt.alpha(theme.foreground, 0.14) : Qt.alpha(theme.accent, 0.35)
            implicitWidth: sliderBadge.implicitWidth + 12
            implicitHeight: 20
            RelayLabel {
                id: sliderBadge
                anchors.centerIn: parent
                text: sliderRow.valueText
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: sliderRow.followsTheme ? window.subtleForeground : theme.accentText
            }
        }
    }
    Slider {
        id: customSlider
        Layout.fillWidth: true
        implicitHeight: 24
        enabled: sliderRow.effectiveEnabled
        from: sliderRow.from
        to: sliderRow.to
        stepSize: sliderRow.stepSize
        onMoved: sliderRow.moved(value)
        Accessible.name: sliderRow.title
        Accessible.description: sliderRow.valueText
        Binding on value {
            when: !customSlider.pressed
            value: sliderRow.value
        }
        HoverHandler { cursorShape: customSlider.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

        // A strip of pleated paper: every pleat is a fold, alternately facing
        // the light and away. The stretch up to the value is unfolded flat in
        // the accent; the rest stays pleated.
        background: Item {
            id: pleats
            x: customSlider.leftPadding
            y: customSlider.topPadding + customSlider.availableHeight / 2 - height / 2
            width: customSlider.availableWidth
            height: 10
            readonly property int count: Math.max(6, Math.floor(width / 9))
            readonly property real reach: customSlider.visualPosition * width
            Row {
                anchors.fill: parent
                Repeater {
                    model: pleats.count
                    delegate: Rectangle {
                        required property int index
                        readonly property bool flat: (index + 0.5) * width <= pleats.reach
                        width: pleats.width / pleats.count
                        height: pleats.height
                        color: flat ? Qt.alpha(theme.accent, index % 2 ? 0.78 : 0.92)
                            : Qt.alpha(theme.foreground, index % 2 ? 0.08 : 0.17)
                        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro) } }
                    }
                }
            }
            // Rounded ends without clipping every pleat.
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                radius: 3
                border.width: 1
                border.color: Qt.alpha(theme.foreground, 0.12)
            }
        }
        // A paper tag pinned at the value, its corner folded over.
        handle: Rectangle {
            id: tag
            x: customSlider.leftPadding + customSlider.visualPosition * (customSlider.availableWidth - width)
            y: customSlider.topPadding + customSlider.availableHeight / 2 - height / 2
            width: 14
            height: 20
            radius: 3
            color: theme.accent
            border.width: 1.5
            border.color: theme.background
            rotation: customSlider.pressed ? -6 : 0
            scale: customSlider.pressed ? 1.1 : 1.0
            Canvas {
                id: tagEar
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 1.5
                width: 6
                height: 6
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(6, 6); ctx.lineTo(0, 6); ctx.closePath()
                    ctx.fillStyle = Qt.alpha(theme.background, 0.45); ctx.fill()
                }
                Connections { target: theme; function onChanged() { tagEar.requestPaint() } }
            }
            FocusRing { controlRadius: parent.radius; shown: customSlider.visualFocus }
            Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            Behavior on rotation { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutBack; easing.overshoot: Ix.foldOvershoot } }
        }
    }
}
