import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: window
    width: Math.min(600, Screen.width * 0.85)
    height: Math.min(460, Screen.height * 0.80)
    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint
    title: "Night Relay"
    color: "transparent"
    property bool receivedFocus: false

    onActiveChanged: {
        if (active)
            receivedFocus = true
        else if (receivedFocus && !backend.busy)
            close()
    }
    onClosing: function(event) { event.accepted = !backend.busy }

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    function showSettings() {
        shortcutField.text = backend.shortcut
        pages.currentIndex = 1
        shortcutField.forceActiveFocus()
        shortcutField.selectAll()
    }

    function showSearch() {
        pages.currentIndex = 0
        searchField.forceActiveFocus()
    }

    function moveSelection(step) {
        if (results.count === 0)
            return
        results.currentIndex = (results.currentIndex + step + results.count) % results.count
        results.positionViewAtIndex(results.currentIndex, ListView.Contain)
    }

    Component.onCompleted: showSearch()
    Connections {
        target: backend
        function onSwitched() { window.close() }
        function onResultsChanged() { results.currentIndex = results.count ? 0 : -1 }
        function onShortcutChanged() { shortcutField.text = backend.shortcut }
    }

    Shortcut { sequence: "F1"; onActivated: help.open() }
    Shortcut {
        sequence: "F2"
        onActivated: pages.currentIndex === 0 ? window.showSettings() : window.showSearch()
    }
    Shortcut {
        sequence: "Escape"
        enabled: !help.opened
        onActivated: pages.currentIndex === 0 ? window.close() : window.showSearch()
    }
    Shortcut { sequence: "Ctrl+Q"; onActivated: window.close() }
    Shortcut { sequence: "Ctrl+W"; onActivated: window.close() }
    Shortcut {
        sequence: "Up"
        enabled: pages.currentIndex === 0 && !help.opened
        onActivated: window.moveSelection(-1)
    }
    Shortcut {
        sequence: "Down"
        enabled: pages.currentIndex === 0 && !help.opened
        onActivated: window.moveSelection(1)
    }

    component RelayLabel: Label {
        textFormat: Text.PlainText
        color: theme.foreground
        elide: Text.ElideRight
    }

    Rectangle {
        anchors.fill: parent
        radius: theme.radius
        color: theme.background
        gradient: backend.glass ? frost : null
        border.color: Qt.alpha(theme.foreground, 0.34)
        border.width: 1

        Gradient {
            id: frost
            GradientStop {
                position: 0
                color: Qt.alpha(Qt.tint(theme.background, Qt.alpha(theme.accent, 0.15)), 0.68)
            }
            GradientStop { position: 1; color: Qt.alpha(theme.background, 0.79) }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                Layout.fillWidth: true
                RelayLabel {
                    Layout.fillWidth: true
                    text: pages.currentIndex === 0 ? "Night Relay" : qsTr("Settings")
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                Button {
                    text: pages.currentIndex === 0 ? qsTr("Settings") : qsTr("Back")
                    onClicked: pages.currentIndex === 0 ? window.showSettings() : window.showSearch()
                }
            }

            StackLayout {
                id: pages
                objectName: "pages"
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    spacing: 10

                    TextField {
                        id: searchField
                        objectName: "searchField"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Search windows and workspaces")
                        selectByMouse: true
                        onTextChanged: backend.search(text)
                        onAccepted: backend.activate(results.currentIndex)
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        RelayLabel {
                            anchors.centerIn: parent
                            visible: results.count === 0 && backend.error.length === 0
                            text: qsTr("No matching windows or workspaces")
                        }

                        ListView {
                            id: results
                            objectName: "results"
                            anchors.fill: parent
                            model: backend.results
                            clip: true
                            keyNavigationEnabled: false
                            spacing: 4
                            ScrollBar.vertical: ScrollBar {}

                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool selected: ListView.isCurrentItem
                                readonly property bool workspace: modelData.address.length === 0
                                width: ListView.view.width - 8
                                height: 51
                                radius: Math.min(theme.radius, 12)
                                color: selected ? Qt.alpha(theme.accent, 0.23) : Qt.alpha(theme.background, 0.26)
                                border.color: selected ? Qt.alpha(theme.accent, 0.75) : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    RelayLabel {
                                        text: row.workspace ? "▦" : "▣"
                                        color: theme.accent
                                        font.pixelSize: 18
                                        Layout.preferredWidth: 21
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        RelayLabel {
                                            Layout.fillWidth: true
                                            font.weight: row.selected ? Font.DemiBold : Font.Normal
                                            text: row.workspace && row.modelData.title === String(row.modelData.workspace)
                                                  ? qsTr("Workspace %1").arg(row.modelData.workspace)
                                                  : row.modelData.title || row.modelData.app
                                        }
                                        RelayLabel {
                                            Layout.fillWidth: true
                                            visible: text.length > 0
                                            text: row.modelData.app
                                            opacity: 0.75
                                            font.pixelSize: 11
                                        }
                                    }
                                    RelayLabel {
                                        text: "#" + row.modelData.workspace
                                        color: theme.accent
                                    }
                                }
                                TapHandler { onTapped: backend.activate(row.index) }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                            }
                        }
                    }
                }

                ColumnLayout {
                    spacing: 8

                    RelayLabel { text: qsTr("Global shortcut"); font.weight: Font.DemiBold }
                    RowLayout {
                        Layout.fillWidth: true
                        TextField {
                            id: shortcutField
                            objectName: "shortcutField"
                            Layout.fillWidth: true
                            selectByMouse: true
                            maximumLength: 40
                            enabled: !backend.busy
                            onAccepted: backend.saveShortcut(text)
                        }
                        Button {
                            text: qsTr("Apply")
                            enabled: !backend.busy && shortcutField.text !== backend.shortcut
                            onClicked: backend.saveShortcut(shortcutField.text)
                        }
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        text: qsTr("Use a combination such as Super+Tab or Ctrl+Alt+J.")
                        wrapMode: Text.WordWrap
                        opacity: 0.80
                    }
                    Button {
                        text: qsTr("Restore Super+Tab")
                        enabled: !backend.busy && backend.shortcut !== "Super+Tab"
                        onClicked: backend.saveShortcut("Super+Tab")
                    }
                    Switch {
                        text: qsTr("Frosted glass")
                        checked: backend.glass
                        onToggled: backend.glass = checked
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            RelayLabel {
                Layout.fillWidth: true
                visible: backend.error.length > 0
                text: backend.error
                wrapMode: Text.WordWrap
            }
            RelayLabel {
                Layout.fillWidth: true
                text: pages.currentIndex === 0 ? qsTr("↑ ↓ Select    ↵ Switch    F2 Settings    Esc Close")
                                              : qsTr("Current shortcut: %1").arg(backend.shortcut)
                opacity: 0.75
            }
        }
    }

    Dialog {
        id: help
        implicitWidth: 430
        width: Math.min(430, window.width - 32)
        objectName: "help"
        anchors.centerIn: parent
        title: qsTr("Keyboard shortcuts")
        modal: true
        focus: true
        background: Rectangle {
            radius: theme.radius
            color: theme.background
            border.color: Qt.alpha(theme.foreground, 0.34)
        }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.42) }
        footer: DialogButtonBox {
            alignment: Qt.AlignRight
            background: Item {}
            Button { text: qsTr("Close"); onClicked: help.close() }
        }
        contentItem: RelayLabel {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            padding: 12
            wrapMode: Text.WordWrap
            text: qsTr("↑ ↓ Select    ↵ Switch    F2 Settings    Esc Close") + "\n" + qsTr("Current shortcut: %1").arg(backend.shortcut)
        }
    }
}
