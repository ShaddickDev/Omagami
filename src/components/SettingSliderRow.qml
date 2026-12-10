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

        // A plain crease to run along: a hairline, darker up to the value.
        background: Item {
            x: customSlider.leftPadding
            y: customSlider.topPadding + customSlider.availableHeight / 2 - height / 2
            width: customSlider.availableWidth
            height: 3
            Rectangle {
                anchors.fill: parent
                radius: 1.5
                color: Qt.alpha(theme.foreground, 0.14)
            }
            Rectangle {
                width: customSlider.visualPosition * parent.width
                height: parent.height
                radius: 1.5
                color: Qt.alpha(theme.accent, 0.55)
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
            // Pulled along, the tag tips back against the pull, like a card
            // dragged by its foot, and swings upright when it stops. The
            // lean follows the pointer's speed, measured every frame and
            // smoothed, so slow drags tilt a little and fast ones more.
            property real lastX: x
            property real speed: 0
            readonly property bool leaning: window.motion(1) > 0
            FrameAnimation {
                running: tag.leaning && (customSlider.pressed || Math.abs(tag.speed) > 1)
                onTriggered: {
                    const dt = Math.max(frameTime, 0.001)
                    const v = customSlider.pressed ? Math.max(-1500, Math.min(1500, (tag.x - tag.lastX) / dt)) : 0
                    tag.lastX = tag.x
                    tag.speed = tag.speed * 0.75 + v * 0.25
                    if (!customSlider.pressed && Math.abs(tag.speed) <= 1) tag.speed = 0
                }
            }
            onXChanged: if (!customSlider.pressed) lastX = x
            // A click jumps the tag to the pointer: that isn't a pull.
            Connections { target: customSlider; function onPressedChanged() { tag.lastX = tag.x } }
            rotation: leaning ? Math.max(-16, Math.min(16, -speed * 0.025)) : 0
            transformOrigin: Item.Bottom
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
            Behavior on rotation { enabled: tag.leaning; SpringAnimation { spring: 5; damping: 0.32; epsilon: 0.1 } }
        }
    }
}
