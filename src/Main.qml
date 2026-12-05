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
    title: "OmaView"
    color: "transparent"
    property bool receivedFocus: false
    property int selectedWorkspaceId: 0
    property string snapAddress: ""
    property string snapTitle: ""
    readonly property var workspaceSettings: backend.workspaces.find(ws => ws.id === selectedWorkspaceId)
    readonly property var selectedWindow: backend.results[results.currentIndex]
    readonly property var snapWorkspace: selectedWindow
        ? backend.workspaces.find(ws => ws.id === selectedWindow.workspace && ws.mode === "floating") : null
    readonly property bool canSnap: !!selectedWindow && selectedWindow.address.length > 0 && !!snapWorkspace
    readonly property var layouts: [
        { name: qsTr("Halves"), columns: 2, rows: 1, slots: [[0, 0, 1], [1, 0, 1]] },
        { name: qsTr("Wide left"), columns: 3, rows: 1, slots: [[0, 0, 2], [2, 0, 1]] },
        { name: qsTr("Wide right"), columns: 3, rows: 1, slots: [[0, 0, 1], [1, 0, 2]] },
        { name: qsTr("Thirds"), columns: 3, rows: 1, slots: [[0, 0, 1], [1, 0, 1], [2, 0, 1]] },
        { name: qsTr("Quarters"), columns: 2, rows: 2, slots: [[0, 0, 1], [1, 0, 1], [0, 1, 1], [1, 1, 1]] },
        { name: qsTr("Full work area"), columns: 1, rows: 1, slots: [[0, 0, 1]] }
    ]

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

    function workspaceLabel(workspace) {
        return workspace.station > 0
            ? qsTr("Station %1 · %2 (#%3)").arg(workspace.station).arg(workspace.monitor).arg(workspace.id)
            : qsTr("Workspace %1 · %2").arg(workspace.name).arg(workspace.monitor)
    }

    function showWorkspaces() {
        if (!workspaceSettings)
            selectedWorkspaceId = backend.activeWorkspace || (backend.workspaces[0]?.id ?? 0)
        pages.currentIndex = 2
        workspacePicker.forceActiveFocus()
    }

    function showSnap(index) {
        snapAddress = backend.results[index].address
        snapTitle = backend.results[index].title
        pages.currentIndex = 3
        snapPage.forceActiveFocus()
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
        function onResultsChanged() {
            if (results.currentIndex < 0 || results.currentIndex >= results.count)
                results.currentIndex = results.count ? 0 : -1
        }
        function onWorkspacesChanged() {
            if (pages.currentIndex === 2 && !window.workspaceSettings && backend.workspaces.length && backend.activeWorkspace !== 0)
                window.selectedWorkspaceId = backend.activeWorkspace > 0 ? backend.activeWorkspace : backend.workspaces[0].id
        }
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
    Shortcut {
        sequence: "F3"
        onActivated: pages.currentIndex === 2 ? window.showSearch() : window.showWorkspaces()
    }
    Shortcut {
        sequence: "F4"
        enabled: pages.currentIndex === 0 && window.canSnap
        onActivated: window.showSnap(results.currentIndex)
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
                    text: ["OmaView", qsTr("Settings"), qsTr("Workspaces"), qsTr("Snap layouts")][pages.currentIndex]
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                Button {
                    visible: pages.currentIndex === 0 && window.canSnap
                    text: qsTr("Snap")
                    onClicked: window.showSnap(results.currentIndex)
                }
                Button {
                    visible: pages.currentIndex === 0
                    text: qsTr("Workspaces")
                    onClicked: window.showWorkspaces()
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
                        onTextChanged: { backend.search(text); results.currentIndex = results.count ? 0 : -1 }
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

                ColumnLayout {
                    spacing: 10

                    ComboBox {
                        id: workspacePicker
                        objectName: "workspacePicker"
                        Layout.fillWidth: true
                        model: backend.workspaces
                        textRole: "name"
                        valueRole: "id"
                        delegate: ItemDelegate {
                            required property var modelData
                            required property int index
                            width: workspacePicker.width
                            text: window.workspaceLabel(modelData)
                            highlighted: workspacePicker.highlightedIndex === index
                        }
                        currentIndex: backend.workspaces.findIndex(ws => ws.id === window.selectedWorkspaceId)
                        displayText: window.workspaceSettings
                            ? window.workspaceLabel(window.workspaceSettings)
                            : qsTr("Select workspace")
                        onActivated: window.selectedWorkspaceId = currentValue
                    }

                    RelayLabel {
                        text: qsTr("Window layout")
                        font.weight: Font.DemiBold
                        visible: !!window.workspaceSettings
                    }
                    RowLayout {
                        visible: !!window.workspaceSettings
                        Repeater {
                            model: [
                                { id: "dwindle", label: qsTr("Tiling") },
                                { id: "scrolling", label: qsTr("Scrolling") },
                                { id: "floating", label: qsTr("Floating") }
                            ]
                            Button {
                                required property var modelData
                                Layout.fillWidth: true
                                text: modelData.label
                                highlighted: window.workspaceSettings?.mode === modelData.id
                                enabled: !backend.busy
                                background: Rectangle {
                                    radius: Math.min(10, theme.radius)
                                    color: Qt.alpha(theme.accent, parent.highlighted ? 0.25 : parent.hovered ? 0.14 : 0.06)
                                    border.color: Qt.alpha(theme.accent, parent.highlighted || parent.activeFocus ? 0.95 : 0.35)
                                }
                                onClicked: if (!highlighted) backend.setWorkspaceMode(window.selectedWorkspaceId, modelData.id)
                            }
                        }
                    }

                    Switch {
                        visible: window.workspaceSettings?.mode === "floating"
                        text: qsTr("Snap to screen edges and nearby windows")
                        checked: window.workspaceSettings?.edgeSnap ?? false
                        onToggled: backend.setEdgeSnap(window.selectedWorkspaceId, checked)
                    }
                    RowLayout {
                        visible: window.workspaceSettings?.mode === "floating"
                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Snap gap")
                        }
                        SpinBox {
                            from: 0
                            to: 32
                            value: window.workspaceSettings?.gap ?? 8
                            onValueModified: backend.setSnapGap(window.selectedWorkspaceId, value)
                        }
                    }
                    RelayLabel {
                        Layout.fillWidth: true
                        visible: window.workspaceSettings?.mode === "floating"
                        text: qsTr("Select a window in search, then press F4 to choose a snap layout.")
                        wrapMode: Text.WordWrap
                        opacity: 0.8
                    }
                    Item { Layout.fillHeight: true }
                }

                ColumnLayout {
                    id: snapPage
                    spacing: 8

                    RelayLabel {
                        Layout.fillWidth: true
                        text: window.snapTitle
                        opacity: 0.8
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 8

                        Repeater {
                            model: window.layouts
                            delegate: ColumnLayout {
                                id: preset
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                Layout.preferredHeight: 1

                                Item {
                                    id: diagram
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Repeater {
                                        model: preset.modelData.slots
                                        delegate: Button {
                                            required property var modelData
                                            required property int index
                                            x: diagram.width * modelData[0] / preset.modelData.columns
                                            y: diagram.height * modelData[1] / preset.modelData.rows
                                            width: diagram.width * modelData[2] / preset.modelData.columns - 3
                                            height: diagram.height / preset.modelData.rows - 3
                                            enabled: !backend.busy
                                            background: Rectangle {
                                                radius: Math.min(8, theme.radius)
                                                color: Qt.alpha(theme.accent, parent.hovered || parent.activeFocus ? 0.35 : 0.13)
                                                border.color: Qt.alpha(theme.accent, parent.hovered || parent.activeFocus ? 1 : 0.52)
                                            }
                                            Accessible.name: qsTr("%1, zone %2").arg(preset.modelData.name).arg(index + 1)
                                            onClicked: backend.snapWindow(window.snapAddress, modelData[0], modelData[1],
                                                                          preset.modelData.columns, preset.modelData.rows, modelData[2])
                                        }
                                    }
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: preset.modelData.name
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }
                    }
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
                visible: pages.currentIndex <= 1
                text: pages.currentIndex === 0 ? qsTr("↑ ↓ Select    ↵ Switch    F3 Workspaces    Esc Close")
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
            text: qsTr("F2 Settings    F3 Workspaces    F4 Snap layouts") + "\n" + qsTr("Current shortcut: %1").arg(backend.shortcut)
        }
    }
}
