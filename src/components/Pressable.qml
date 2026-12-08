import QtQuick
import "../Interaction.js" as Ix

// Makes its parent a complete control (docs/interaction-language-plan.md §5):
// a hit area of at least Ix.minTarget around it, hover and press state, a
// click that lands on release and cancels if the pointer leaves, Tab focus
// with the ring, Return/Enter/Space to activate, and an accessible role and
// name. The parent styles itself from hovered / pressed / stateLayer.
//
// Put it in an Item or Rectangle (not a layout), before any nested control
// that should stay clickable on its own.
Item {
    id: p
    property string name: ""
    property string description: ""
    property int role: Accessible.Button
    property bool checkable: false
    property bool checked: false
    // False for rows a list already walks with the arrow keys, so the whole
    // list is one Tab stop.
    property bool focusable: true
    // Pressables sharing a group (a grid of thumbnails, a row of chips) also
    // move focus between each other with the arrow keys.
    property string group: ""
    property real ringRadius: parent && parent.radius !== undefined ? parent.radius : 0
    property int acceptedButtons: Qt.LeftButton
    property int cursorShape: Qt.PointingHandCursor
    readonly property bool hovered: area.containsMouse && enabled
    readonly property bool pressed: area.pressed && area.containsMouse
    readonly property real stateLayer: !enabled ? 0 : pressed ? Ix.pressed : hovered ? Ix.hover : 0
    readonly property bool keyboardFocus: activeFocus
    signal activated()
    signal secondaryActivated()
    // A key the control itself doesn't use, for the group around it to handle.
    signal unhandledKey(var event)

    anchors.centerIn: parent
    width: Math.max(parent ? parent.width : 0, Ix.minTarget)
    height: Math.max(parent ? parent.height : 0, Ix.minTarget)
    activeFocusOnTab: focusable && (enabled || activeFocus)

    Accessible.role: role
    Accessible.name: name
    Accessible.description: description
    Accessible.checkable: checkable
    Accessible.checked: checked
    Accessible.focusable: focusable
    Accessible.onPressAction: if (p.enabled) p.activated()
    Accessible.onToggleAction: if (p.enabled) p.activated()

    Keys.onPressed: function(event) {
        if (!p.enabled)
            return
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            event.accepted = true
            if (!event.isAutoRepeat)
                p.activated()
        } else if (p.group.length > 0 && (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                                            || event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
            const forward = event.key === Qt.Key_Down
                || event.key === (window.rightToLeft ? Qt.Key_Left : Qt.Key_Right)
            const next = p.nextItemInFocusChain(forward)
            if (next && next.group === p.group) {
                event.accepted = true
                next.forceActiveFocus(Qt.TabFocusReason)
            }
        } else if (event.key === Qt.Key_Menu && (p.acceptedButtons & Qt.RightButton)) {
            event.accepted = true
            p.secondaryActivated()
        }
        if (!event.accepted)
            p.unhandledKey(event)
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: p.enabled
        acceptedButtons: p.acceptedButtons
        cursorShape: p.enabled ? p.cursorShape : Qt.ArrowCursor
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton)
                p.secondaryActivated()
            else
                p.activated()
        }
    }

    // The ring hugs the visible parent, not the (possibly larger) hit area.
    Item {
        x: (p.width - (p.parent ? p.parent.width : 0)) / 2
        y: (p.height - (p.parent ? p.parent.height : 0)) / 2
        width: p.parent ? p.parent.width : 0
        height: p.parent ? p.parent.height : 0
        FocusRing { controlRadius: p.ringRadius; shown: p.activeFocus }
    }
}
