import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Rectangle {
    id: seg
    property var items: []
    property string currentId: ""
    property bool compact: false
    // Unified navigation & control variants:
    //  "nav"       : elevated header pill-dock with sliding accent-tinted thumb
    //  "tabs"      : full-width section tabs on a hairline with soft active wash & sliding bar
    //  "segmented" : recessed option track with sliding accent-tinted thumb
    //  "pills"     : crisp standalone filter chips matching toolbar control geometry
    property string variant: "segmented"
    signal picked(string value)

    readonly property bool isNav: variant === "nav"
    readonly property bool isTabs: variant === "tabs"
    readonly property bool isPills: variant === "pills"
    readonly property bool isSegmented: !isNav && !isTabs && !isPills
    readonly property bool hasTrack: isNav || isSegmented
    readonly property int activeIndex: {
        for (let i = 0; i < items.length; ++i)
            if (items[i] && items[i].key === currentId)
                return i
        return -1
    }
    readonly property Item activeButton: activeIndex >= 0 && activeIndex < segRepeater.count
        ? segRepeater.itemAt(activeIndex) : null

    implicitWidth: isSegmented
        ? Math.max(120, segRow.implicitWidth + 6)
        : isNav
            ? segRow.implicitWidth + 6
            : segRow.implicitWidth
    implicitHeight: isTabs ? 36 : isNav ? 34 : isPills ? 30 : (compact ? 30 : 34)
    radius: isNav ? window.uiRadius + 3 : isSegmented ? window.uiRadius + 2 : 0
    opacity: enabled ? 1.0 : Ix.disabledOpacity
    Accessible.role: isNav || isTabs ? Accessible.PageTabList : Accessible.Grouping
    color: hasTrack
        ? Qt.alpha(theme.foreground, theme.light ? 0.048 : 0.058)
        : "transparent"
    border.color: hasTrack ? Qt.alpha(theme.foreground, theme.light ? 0.11 : 0.11) : "transparent"
    border.width: hasTrack ? 1 : 0

    // Full-width bottom hairline for section tabs
    Rectangle {
        visible: seg.isTabs
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: window.hairline
    }

    // Sliding accent-tinted thumb for primary "nav" dock and "segmented" selectors
    Rectangle {
        visible: seg.hasTrack && !!seg.activeButton && seg.activeButton.width > 0
        x: seg.activeButton ? segRow.x + seg.activeButton.x : 3
        y: 3
        width: seg.activeButton ? seg.activeButton.width : 0
        height: Math.max(0, seg.height - 6)
        radius: seg.isNav ? window.uiRadius : Math.max(5, window.uiRadius - 1)
        color: seg.isNav
            ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
            : Qt.alpha(theme.accent, theme.light ? 0.15 : 0.20)
        border.width: 1
        border.color: seg.isNav
            ? Qt.alpha(theme.accentText, theme.light ? 0.42 : 0.50)
            : Qt.alpha(theme.accentText, theme.light ? 0.36 : 0.44)
        Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }

        // Subtle top specular sheen on the active thumb
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            anchors.topMargin: 1
            height: 1
            color: Qt.alpha(theme.light ? "#ffffff" : theme.accentText, theme.light ? 0.45 : 0.20)
        }
    }

    // Subtle sliding active wash for section "tabs"
    Rectangle {
        visible: seg.isTabs && !!seg.activeButton && seg.activeButton.width > 0
        x: seg.activeButton ? segRow.x + seg.activeButton.x : 0
        y: 2
        width: seg.activeButton ? seg.activeButton.width : 0
        height: Math.max(0, seg.height - 8)
        radius: window.uiRadius
        color: Qt.alpha(theme.accent, theme.light ? 0.08 : 0.10)
        Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
    }

    // Sliding crisp accent indicator flush on the hairline for "tabs"
    Rectangle {
        visible: seg.isTabs && !!seg.activeButton && seg.activeButton.width > 0
        readonly property real inset: 8
        x: seg.activeButton ? segRow.x + seg.activeButton.x + inset : 0
        y: seg.height - 2.5
        width: seg.activeButton ? Math.max(14, seg.activeButton.width - inset * 2) : 0
        height: 2.5
        radius: 1.25
        color: theme.accent
        Behavior on x { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        Behavior on width { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
    }

    RowLayout {
        id: segRow
        anchors.left: parent.left
        anchors.right: seg.isSegmented ? parent.right : undefined
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: seg.hasTrack ? 3 : 0
        anchors.bottomMargin: seg.isTabs ? 3 : (seg.hasTrack ? 3 : 0)
        spacing: seg.isPills ? 6 : seg.isTabs ? 4 : 2

        Repeater {
            id: segRepeater
            model: seg.items
            delegate: AbstractButton {
                id: segItem
                required property var modelData
                readonly property bool selected: seg.currentId === modelData.key
                objectName: modelData.objectName || ""
                Layout.fillWidth: seg.isSegmented
                Layout.fillHeight: true
                Layout.preferredWidth: seg.isSegmented ? 1 : -1
                implicitWidth: segLabel.implicitWidth + (seg.isPills ? 22 : seg.isTabs ? 24 : seg.isNav ? 24 : 18)
                padding: 0
                required property int index
                hoverEnabled: true
                // One Tab stop per group (the chosen item); arrows move within it.
                focusPolicy: (selected || activeFocus || (seg.activeIndex < 0 && index === 0)) ? Qt.TabFocus : Qt.NoFocus
                onClicked: seg.picked(modelData.key)
                Keys.onPressed: function(event) {
                    const forward = window.rightToLeft ? Qt.Key_Left : Qt.Key_Right
                    const back = window.rightToLeft ? Qt.Key_Right : Qt.Key_Left
                    const n = seg.items.length
                    let next = -1
                    if (event.key === forward || event.key === Qt.Key_Down) next = (index + 1) % n
                    else if (event.key === back || event.key === Qt.Key_Up) next = (index - 1 + n) % n
                    else if (event.key === Qt.Key_Home) next = 0
                    else if (event.key === Qt.Key_End) next = n - 1
                    if (next < 0 || !seg.enabled)
                        return
                    event.accepted = true
                    seg.picked(seg.items[next].key)
                    const target = segRepeater.itemAt(next)
                    if (target)
                        target.forceActiveFocus(Qt.TabFocusReason)
                }
                Accessible.role: seg.isNav || seg.isTabs ? Accessible.PageTab : Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checkable: true
                Accessible.checked: selected

                background: Item {
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: seg.isTabs ? 2 : 0
                        anchors.bottomMargin: seg.isTabs ? 3 : 0
                        radius: seg.isPills
                            ? window.uiRadius
                            : seg.isSegmented
                                ? Math.max(5, window.uiRadius - 1)
                                : window.uiRadius
                        color: seg.isPills
                            ? (segItem.selected
                                ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.24)
                                : segItem.hovered
                                    ? Qt.alpha(theme.foreground, theme.light ? 0.10 : 0.11)
                                    : Qt.alpha(theme.foreground, theme.light ? 0.048 : 0.058))
                            : seg.hasTrack
                                ? (segItem.hovered && !segItem.selected ? Qt.alpha(theme.foreground, Ix.hover) : "transparent")
                                : (segItem.hovered && !segItem.selected ? Qt.alpha(theme.foreground, Ix.hover) : "transparent")
                        border.width: seg.isPills ? 1 : 0
                        border.color: seg.isPills
                                ? (segItem.selected
                                    ? Qt.alpha(theme.accentText, theme.light ? 0.48 : 0.54)
                                    : segItem.hovered
                                        ? Qt.alpha(theme.foreground, 0.20)
                                        : Qt.alpha(theme.foreground, theme.light ? 0.11 : 0.11))
                                : "transparent"
                        Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                        FocusRing {
                            controlRadius: parent.radius
                            shown: segItem.visualFocus
                        }
                    }
                }

                contentItem: RelayLabel {
                    id: segLabel
                    text: segItem.modelData.label
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.pixelSize: seg.isNav ? 12 : (seg.compact ? 11 : 12)
                    font.weight: segItem.selected ? Font.DemiBold : Font.Medium
                    color: segItem.selected
                        ? (seg.isTabs ? theme.foreground : theme.accentText)
                        : (segItem.hovered ? theme.foreground : Qt.alpha(theme.foreground, 0.68))
                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                }
                HoverHandler { cursorShape: seg.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }
        }
    }
}
