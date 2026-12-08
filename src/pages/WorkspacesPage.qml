import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Page 0: Compact Super+Tab Desktop Switcher HUD  OR  Unified Spaces & Frames overview
Item {
    id: workspacesPage
    property alias hudStrip: hudStrip
    property alias searchField: searchField
    property alias workspacePicker: workspacePicker
    property alias results: results
    Layout.fillWidth: true
    Layout.fillHeight: true

    // --- A. Minimalist Desktop Switcher HUD (Super+Tab) ---
    ColumnLayout {
        id: cycleHud
        objectName: "cycleHud"
        anchors.fill: parent
        visible: window.hudMode
        spacing: 10

        // Top micro-strip: workspace pills + current space mode + expand-to-search icon
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Row {
                spacing: 5
                Repeater {
                    model: window.hudMode ? backend.workspaces : []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isCurrent: modelData.id === window.cycleWorkspace
                        radius: height / 2
                        implicitWidth: hudWsChip.implicitWidth + 16
                        implicitHeight: 24
                        color: isCurrent
                            ? Qt.alpha(theme.accent, theme.light ? 0.22 : 0.28)
                            : hudWsHover.hovered ? Qt.alpha(theme.foreground, 0.11) : Qt.alpha(theme.foreground, 0.06)
                        border.width: isCurrent ? 1 : 0
                        border.color: Qt.alpha(theme.accentText, 0.50)

                        RelayLabel {
                            id: hudWsChip
                            anchors.centerIn: parent
                            text: window.workspaceShortBadge(modelData)
                            font.pixelSize: 11
                            font.weight: isCurrent ? Font.DemiBold : Font.Medium
                            color: isCurrent ? theme.accentText : Qt.alpha(theme.foreground, 0.72)
                        }
                        TapHandler {
                            onTapped: {
                                window.cycleWorkspace = modelData.id
                                window.pendingCycleSteps = 0
                                results.currentIndex = window.visibleResults.length ? 0 : -1
                                hudStrip.positionViewAtBeginning()
                            }
                        }
                        HoverHandler { id: hudWsHover; cursorShape: Qt.PointingHandCursor }
                    }
                }
            }

            RelayLabel {
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.pixelSize: 11
                color: window.subtleForeground
                text: window.cycleWorkspaceDetails
                    ? window.workspaceLabel(window.cycleWorkspaceDetails) + " · " + window.modeLabel(window.cycleWorkspaceDetails.mode)
                    : qsTr("Space %1").arg(window.cycleWorkspace)
            }

            ActionButton {
                ghost: true
                text: "⌕"
                buttonHeight: 24
                leftPadding: 8
                rightPadding: 8
                implicitWidth: 28
                onClicked: window.openSearch()
            }
        }

        // Center horizontal frame switcher strip
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Empty workspace state — pressing Enter switches right to it
            ColumnLayout {
                anchors.centerIn: parent
                visible: hudStrip.count === 0 && backend.error.length === 0
                spacing: 4

                RelayLabel {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("No frames on this space")
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: theme.foreground
                }
                RelayLabel {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Press Enter to switch here")
                    font.pixelSize: 11
                    color: window.subtleForeground
                }
            }

            ListView {
                id: hudStrip
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Frames")
                objectName: "hudStrip"
                anchors.fill: parent
                orientation: ListView.Horizontal
                model: window.hudMode ? window.visibleResults : []
                currentIndex: results.currentIndex
                spacing: 10
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationEnabled: false

                Keys.onPressed: function(event) {
                    if (!window.cycling)
                        return
                    if (event.key === Qt.Key_Tab) {
                        window.moveSelection(1)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Backtab) {
                        window.moveSelection(-1)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (window.visibleResults.length > 0 && results.currentIndex >= 0)
                            window.activateResult(results.currentIndex)
                        else if (window.cycleWorkspace > 0)
                            backend.focusWorkspace(window.cycleWorkspace)
                        event.accepted = true
                    } else if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
                               && (event.key === Qt.Key_Backspace || (event.text.length > 0 && event.text >= " "))) {
                        const typed = event.key === Qt.Key_Backspace ? "" : event.text
                        window.openSearch()
                        if (typed.length > 0) {
                            searchField.text = typed
                            searchField.cursorPosition = typed.length
                        }
                        event.accepted = true
                    }
                }

                delegate: Rectangle {
                    id: hudCard
                    required property var modelData
                    required property int index
                    Accessible.role: Accessible.ListItem
                    Accessible.name: (modelData.title || modelData.app || "") + (modelData.app && modelData.title ? " — " + modelData.app : "")
                    Accessible.selected: selected
                    readonly property bool selected: index === results.currentIndex
                    readonly property string iconUrl: window.appIconUrl(modelData.app, modelData.title)
                    width: Math.max(126, Math.min(156, Math.floor((hudStrip.width - hudStrip.spacing * Math.max(0, Math.min(5, hudStrip.count) - 1)) / Math.max(1, Math.min(5, hudStrip.count)))))
                    height: hudStrip.height
                    radius: window.uiRadius + 3
                    color: selected
                        ? Qt.alpha(theme.accent, theme.light ? 0.20 : 0.26)
                        : hudCardHover.hovered ? Qt.alpha(theme.foreground, 0.10) : Qt.alpha(theme.foreground, 0.05)
                    border.width: selected ? 1.5 : 1
                    border.color: selected
                        ? theme.accentText
                        : hudCardHover.hovered ? Qt.alpha(theme.foreground, 0.22) : Qt.alpha(theme.foreground, 0.08)
                    scale: selected ? 1.0 : 0.985
                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        // App icon / fallback emblem
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 42
                            implicitHeight: 42

                            Rectangle {
                                anchors.fill: parent
                                radius: 10
                                visible: hudAppIcon.status !== Image.Ready
                                color: hudCard.selected
                                    ? Qt.alpha(theme.accent, 0.24)
                                    : Qt.alpha(theme.foreground, 0.09)
                                border.width: 1
                                border.color: hudCard.selected
                                    ? Qt.alpha(theme.accentText, 0.50)
                                    : Qt.alpha(theme.foreground, 0.10)

                                RelayLabel {
                                    anchors.centerIn: parent
                                    text: hudCard.modelData.floating ? "❐" : "▣"
                                    font.pixelSize: 19
                                    color: hudCard.selected ? theme.accentText : theme.foreground
                                }
                            }

                            Image {
                                id: hudAppIcon
                                anchors.centerIn: parent
                                width: 40
                                height: 40
                                sourceSize: Qt.size(80, 80)
                                source: hudCard.iconUrl
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                visible: status === Image.Ready
                            }
                        }

                        RelayLabel {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            font.pixelSize: 12
                            font.weight: hudCard.selected ? Font.DemiBold : Font.Medium
                            color: hudCard.selected ? theme.foreground : Qt.alpha(theme.foreground, 0.85)
                            text: hudCard.modelData.title || hudCard.modelData.app
                        }

                        RelayLabel {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            font.pixelSize: 10
                            color: hudCard.selected ? theme.accentText : window.subtleForeground
                            text: hudCard.modelData.app || ""
                        }
                    }

                    TapHandler {
                        onTapped: {
                            results.currentIndex = hudCard.index
                            window.activateResult(hudCard.index)
                        }
                    }
                    HoverHandler {
                        id: hudCardHover
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) results.currentIndex = hudCard.index
                    }
                }
            }
        }

        // Quiet micro-hints row
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            RelayLabel {
                font.pixelSize: 10
                color: Qt.alpha(theme.foreground, 0.56)
                text: qsTr("Tab switch · ← → space · Enter focus · Type to search")
            }
            Item { Layout.fillWidth: true }
            RelayLabel {
                font.pixelSize: 10
                color: Qt.alpha(theme.foreground, 0.56)
                text: qsTr("Esc close")
            }
        }
    }

    // --- B. Unified Spaces & Frames Overview ---
    ColumnLayout {
        anchors.fill: parent
        visible: !window.hudMode
        spacing: window.cardSpacing

        // Command-palette Search Input
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: window.searchHeight
            radius: window.uiRadius
            color: searchField.activeFocus
                ? Qt.alpha(theme.background, theme.light ? 0.85 : 0.62)
                : mainSearchHover.hovered
                    ? Qt.alpha(theme.background, theme.light ? 0.74 : 0.50)
                    : Qt.alpha(theme.background, theme.light ? 0.62 : 0.42)
            border.width: searchField.activeFocus ? 1.5 : 1
            border.color: searchField.activeFocus
                ? theme.accentText
                : mainSearchHover.hovered
                    ? Qt.alpha(theme.foreground, 0.24)
                    : Qt.alpha(theme.foreground, theme.light ? 0.15 : 0.14)
            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
            HoverHandler { id: mainSearchHover }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                RelayLabel {
                    text: "⌕"
                    font.pixelSize: 17
                    color: searchField.activeFocus ? theme.accentText : window.subtleForeground
                }

                TextField {
                    id: searchField
                    Accessible.name: qsTr("Search spaces and frames")
                    objectName: "searchField"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    leftPadding: 0
                    rightPadding: 0
                    topPadding: 0
                    bottomPadding: 0
                    verticalAlignment: TextInput.AlignVCenter
                    font.pixelSize: 14
                    color: theme.foreground
                    selectByMouse: true
                    background: Item {}
                    onTextChanged: { backend.search(text); results.currentIndex = results.count ? 0 : -1 }
                    onAccepted: window.activateResult(results.currentIndex)

                    RelayLabel {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: searchField.text.length === 0 && searchField.preeditText.length === 0
                        text: qsTr("Search spaces and frames")
                        font.pixelSize: 14
                        color: window.subtleForeground
                    }
                }

                Rectangle {
                    visible: searchField.text.length > 0
                    implicitWidth: 22
                    implicitHeight: 22
                    radius: window.uiRadius
                    color: clearHover.hovered ? Qt.alpha(theme.foreground, 0.14) : Qt.alpha(theme.foreground, 0.07)
                    RelayLabel {
                        anchors.centerIn: parent
                        text: "✕"
                        font.pixelSize: 10
                        color: window.subtleForeground
                    }
                    Pressable {
                        id: clearHover
                        name: qsTr("Clear search")
                        onActivated: { searchField.clear(); searchField.forceActiveFocus() }
                    }
                }

                Rectangle {
                    visible: results.count > 0
                    radius: height / 2
                    color: Qt.alpha(theme.foreground, 0.07)
                    implicitWidth: countBadge.implicitWidth + 12
                    implicitHeight: 20
                    RelayLabel {
                        id: countBadge
                        anchors.centerIn: parent
                        text: String(results.count)
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: window.subtleForeground
                    }
                }
            }
        }

        // Master-detail split: Spaces rail on left + Space controls & Frames on right
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: window.sectionSpacing

            // Left rail: "All spaces" + grouped workspaces
            Rectangle {
                visible: window.organizedWorkspaces.length > 0
                Layout.fillHeight: true
                Layout.preferredWidth: window.isCompact ? 186 : 214
                radius: window.cardRadius
                color: window.cardFill
                border.width: 1
                border.color: window.cardBorder
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    // "All spaces" overview filter row
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: window.uiRadius
                        readonly property bool allSelected: window.selectedSpaceFilter === 0
                        color: allSelected
                            ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
                            : allSpacesHover.hovered ? window.cardHoverFill : "transparent"
                        border.width: allSelected ? 1 : 0
                        border.color: Qt.alpha(theme.accentText, 0.45)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            RelayLabel {
                                Layout.fillWidth: true
                                text: qsTr("All spaces")
                                font.pixelSize: 12
                                font.weight: parent.parent.allSelected ? Font.DemiBold : Font.Medium
                                color: parent.parent.allSelected ? theme.accentText : theme.foreground
                            }
                            RelayLabel {
                                text: String(window.totalOpenFrames)
                                font.pixelSize: 11
                                color: parent.parent.allSelected ? theme.accentText : window.subtleForeground
                            }
                        }
                        Pressable {
                            id: allSpacesHover
                            name: qsTr("All spaces")
                            description: window.windowCountLabel(window.totalOpenFrames)
                            role: Accessible.RadioButton
                            checkable: true
                            checked: window.selectedSpaceFilter === 0
                            onActivated: {
                                window.selectedSpaceFilter = 0
                                searchField.forceActiveFocus()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: window.hairline
                    }

                    ListView {
                        id: workspacePicker
                        Accessible.role: Accessible.List
                        Accessible.name: qsTr("Spaces")
                        objectName: "workspacePicker"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: window.organizedWorkspaces
                        clip: true
                        spacing: 4
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        function stepWorkspace(delta) {
                            const list = window.organizedWorkspaces
                            if (!list || list.length === 0) return
                            let idx = list.findIndex(w => w.id === window.selectedWorkspaceId)
                            if (idx < 0) idx = 0
                            const next = (idx + delta + list.length) % list.length
                            window.selectedWorkspaceId = list[next].id
                            window.selectedSpaceFilter = list[next].id
                            positionViewAtIndex(next, ListView.Contain)
                        }

                        Keys.onUpPressed: function(event) { stepWorkspace(-1); event.accepted = true }
                        Keys.onDownPressed: function(event) { stepWorkspace(1); event.accepted = true }
                        Keys.onReturnPressed: function(event) {
                            if (window.selectedWorkspaceId > 0) backend.focusWorkspace(window.selectedWorkspaceId)
                            event.accepted = true
                        }
                        Keys.onEnterPressed: function(event) {
                            if (window.selectedWorkspaceId > 0) backend.focusWorkspace(window.selectedWorkspaceId)
                            event.accepted = true
                        }
                        Keys.onPressed: function(event) {
                            if (event.modifiers !== Qt.NoModifier || !window.workspaceSettings) return
                            if (event.key === Qt.Key_1) { backend.setWorkspaceMode(window.workspaceSettings.id, "dwindle"); event.accepted = true }
                            else if (event.key === Qt.Key_2) { backend.setWorkspaceMode(window.workspaceSettings.id, "scrolling"); event.accepted = true }
                            else if (event.key === Qt.Key_3) { backend.setWorkspaceMode(window.workspaceSettings.id, "floating"); event.accepted = true }
                        }

                        section.property: "groupLabel"
                        section.criteria: ViewSection.FullString
                        section.delegate: Item {
                            required property string section
                            width: ListView.view ? ListView.view.width : workspacePicker.width
                            height: 22

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 6

                                RelayLabel {
                                    text: section
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: window.subtleForeground
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 1
                                    color: window.hairline
                                }
                            }
                        }

                        delegate: Rectangle {
                            id: wsItem
                            required property var modelData
                            Accessible.role: Accessible.ListItem
                            Accessible.name: qsTr("Space %1").arg((modelData.displayNumber ?? 0) > 0 ? modelData.displayNumber : modelData.name)
                            Accessible.description: window.windowCountLabel(modelData.windowCount ?? 0) + " · " + window.modeLabel(modelData.mode)
                            Accessible.selected: selected
                            readonly property bool selected: window.selectedSpaceFilter === modelData.id
                            readonly property bool isActive: modelData.id === backend.activeWorkspace
                            width: ListView.view ? ListView.view.width : workspacePicker.width
                            height: 44
                            radius: window.uiRadius
                            color: selected
                                ? Qt.alpha(theme.accent, theme.light ? 0.18 : 0.22)
                                : wsHover.hovered ? window.cardHoverFill : "transparent"
                            border.width: selected ? 1 : 0
                            border.color: Qt.alpha(theme.accentText, 0.55)
                            Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                spacing: 7

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5

                                        Rectangle {
                                            visible: wsItem.isActive
                                            implicitWidth: 6
                                            implicitHeight: 6
                                            radius: 3
                                            color: theme.accentText
                                        }
                                        RelayLabel {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                            font.weight: wsItem.selected || wsItem.isActive ? Font.DemiBold : Font.Medium
                                            color: wsItem.selected ? theme.accentText : theme.foreground
                                            text: wsItem.modelData.groupedByStation && (wsItem.modelData.monitor || "").length > 0
                                                ? wsItem.modelData.monitor + " · #" + wsItem.modelData.id
                                                : qsTr("Space %1").arg(
                                                    (wsItem.modelData.displayNumber ?? 0) > 0
                                                        ? wsItem.modelData.displayNumber
                                                        : wsItem.modelData.name)
                                        }
                                    }

                                    RelayLabel {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        font.pixelSize: 10
                                        color: wsItem.modelData.mode === "floating" ? theme.accentText : window.subtleForeground
                                        text: window.windowCountLabel(wsItem.modelData.windowCount ?? 0)
                                            + " · " + window.modeLabel(wsItem.modelData.mode)
                                    }
                                }
                            }

                            TapHandler {
                                onTapped: {
                                    window.selectedWorkspaceId = wsItem.modelData.id
                                    window.selectedSpaceFilter = wsItem.modelData.id
                                    searchField.clear()
                                    workspacePicker.forceActiveFocus()
                                }
                                onDoubleTapped: backend.focusWorkspace(wsItem.modelData.id)
                            }
                            HoverHandler { id: wsHover; cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }
            }

            // Right pane: Compact inline Space Controls + Frames list
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: window.cardSpacing

                // Compact inline Space layout & floating bar (shown only when a specific space is selected)
                Rectangle {
                    objectName: "spaceControlsCard"
                    Layout.fillWidth: true
                    visible: window.selectedSpaceFilter > 0 && !!window.workspaceSettings && searchField.text.trim().length === 0
                    implicitHeight: spaceBarCol.implicitHeight + 18
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: spaceBarCol
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                RelayLabel {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    text: window.workspaceSettings ? window.workspaceLabel(window.workspaceSettings) : ""
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    text: window.windowCountLabel(window.workspaceSettings?.windowCount ?? 0)
                                        + (window.workspaceSettings?.id === backend.activeWorkspace
                                           ? " · " + qsTr("Active") : "")
                                }
                            }

                            ActionButton {
                                visible: !!window.workspaceSettings && window.workspaceSettings.id !== backend.activeWorkspace
                                ghost: true
                                text: qsTr("Switch")
                                buttonHeight: 28
                                leftPadding: 10
                                rightPadding: 10
                                enabled: !backend.busy
                                onClicked: backend.focusWorkspace(window.workspaceSettings.id)
                            }

                            SpecimenPicker {
                                name: qsTr("Layout")
                                implicitWidth: 218
                                enabled: !backend.busy && !!window.workspaceSettings
                                currentId: window.workspaceSettings ? (window.workspaceSettings.mode || "dwindle") : "dwindle"
                                items: [
                                    { key: "dwindle", label: qsTr("Tiling"), glyph: "layout-tiling" },
                                    { key: "scrolling", label: qsTr("Scrolling"), glyph: "layout-scrolling" },
                                    { key: "floating", label: qsTr("Floating"), glyph: "layout-floating" }
                                ]
                                onPicked: function(value) {
                                    if (window.workspaceSettings && value !== window.workspaceSettings.mode)
                                        backend.setWorkspaceMode(window.workspaceSettings.id, value)
                                }
                            }
                        }

                        // Compact floating controls row (only when Floating mode is active)
                        Rectangle {
                            visible: window.workspaceSettings?.mode === "floating"
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: window.hairline
                        }

                        RowLayout {
                            visible: window.workspaceSettings?.mode === "floating"
                            Layout.fillWidth: true
                            spacing: 12

                            RowLayout {
                                spacing: 6
                                RelayLabel {
                                    text: qsTr("Edge tile")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                }
                                TogglePill {
                                    onToggled: backend.edgeTileOnDrag = checked
                                    Accessible.name: qsTr("Edge tile")
                                    Binding on checked { value: backend.edgeTileOnDrag }
                                }
                            }

                            RowLayout {
                                spacing: 6
                                RelayLabel {
                                    text: qsTr("Snap")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                }
                                TogglePill {
                                    onToggled: if (window.workspaceSettings) backend.setEdgeSnap(window.workspaceSettings.id, checked)
                                    Accessible.name: qsTr("Snap")
                                    Binding on checked { value: window.workspaceSettings?.edgeSnap ?? false }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                RelayLabel {
                                    text: qsTr("Gap")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                }
                                Slider {
                                    id: inlineGapSlider
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    from: 0
                                    to: 32
                                    stepSize: 1
                                    onMoved: if (window.workspaceSettings) backend.setSnapGap(window.workspaceSettings.id, Math.round(value))
                                    Binding on value {
                                        when: !inlineGapSlider.pressed
                                        value: window.workspaceSettings?.gap ?? 8
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        x: inlineGapSlider.leftPadding
                                        y: inlineGapSlider.topPadding + inlineGapSlider.availableHeight / 2 - height / 2
                                        width: inlineGapSlider.availableWidth
                                        height: 4
                                        radius: 2
                                        color: Qt.alpha(theme.foreground, 0.16)
                                        Rectangle {
                                            width: inlineGapSlider.visualPosition * parent.width
                                            height: parent.height
                                            radius: 2
                                            color: theme.accentText
                                        }
                                    }
                                    handle: Rectangle {
                                        x: inlineGapSlider.leftPadding + inlineGapSlider.visualPosition * (inlineGapSlider.availableWidth - width)
                                        y: inlineGapSlider.topPadding + inlineGapSlider.availableHeight / 2 - height / 2
                                        width: 13
                                        height: 13
                                        radius: 6.5
                                        color: theme.accentText
                                        border.width: 2
                                        border.color: theme.background
                                        scale: inlineGapSlider.pressed ? 1.15 : 1.0
                                        Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                    }
                                }
                                RelayLabel {
                                    text: qsTr("%1 px").arg(window.workspaceSettings?.gap ?? 8)
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    Layout.preferredWidth: 34
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }

                // Open Frames & Spaces List
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: results.count === 0 && backend.error.length === 0
                        spacing: 8
                        RelayLabel {
                            Layout.alignment: Qt.AlignHCenter
                            text: "◎"
                            font.pixelSize: 24
                            color: Qt.alpha(theme.accentText, 0.72)
                        }
                        RelayLabel {
                            Layout.alignment: Qt.AlignHCenter
                            text: window.selectedSpaceFilter > 0 && searchField.text.trim().length === 0
                                ? qsTr("No frames on this space")
                                : qsTr("No matching spaces or frames")
                            font.pixelSize: 13
                            color: window.subtleForeground
                        }
                        ActionButton {
                            Layout.alignment: Qt.AlignHCenter
                            visible: window.selectedSpaceFilter > 0 && searchField.text.trim().length === 0
                                && window.selectedSpaceFilter !== backend.activeWorkspace
                            ghost: true
                            text: qsTr("Switch")
                            onClicked: backend.focusWorkspace(window.selectedSpaceFilter)
                        }
                    }

                    ListView {
                        id: results
                        Accessible.role: Accessible.List
                        Accessible.name: qsTr("Frames")
                        objectName: "results"
                        anchors.fill: parent
                        model: window.visibleResults
                        clip: true
                        keyNavigationEnabled: false
                        spacing: window.listSpacing
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Column {
                            id: rowWrap
                            required property var modelData
                            required property int index
                            Accessible.role: Accessible.ListItem
                            Accessible.name: modelData.title || modelData.name || ""
                            Accessible.description: modelData.app || ""
                            Accessible.selected: selected
                            readonly property bool selected: ListView.isCurrentItem
                            readonly property bool workspace: modelData.address.length === 0
                            readonly property string wsName: modelData.workspaceName || ""
                            readonly property bool isSpecial: !workspace && ((modelData.workspace ?? 0) <= 0 || wsName.indexOf("special:") === 0)
                            readonly property string specialName: wsName.indexOf("special:") === 0 ? wsName.slice(8) : ""
                            readonly property bool isMinimized: isSpecial && specialName === "minimized"
                            readonly property bool showSection: {
                                if (window.cycling || searchField.text.trim().length === 0)
                                    return false
                                if (index === 0)
                                    return true
                                const prev = index > 0 && index - 1 < window.visibleResults.length
                                    ? window.visibleResults[index - 1] : null
                                return !prev || workspace !== (prev.address.length === 0)
                            }
                            readonly property int sectionCount: workspace ? window.visibleWorkspaceCount : window.visibleFrameCount
                            readonly property bool snappable: !workspace && !isSpecial
                                && (modelData.floating || !!window.floatingWorkspaceIds[modelData.workspace])
                            readonly property string iconUrl: workspace ? "" : window.appIconUrl(modelData.app, modelData.title)
                            width: Math.max(0, (ListView.view ? ListView.view.width : results.width) - 6)
                            spacing: 4

                            // Section header separating open Frames from Workspaces (spaces)
                            RowLayout {
                                visible: rowWrap.showSection
                                width: parent.width
                                height: rowWrap.index > 0 ? 24 : 16
                                spacing: 8

                                RelayLabel {
                                    Layout.alignment: Qt.AlignBottom
                                    text: rowWrap.workspace ? qsTr("Spaces") : qsTr("Frames")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.7
                                    color: rowWrap.workspace ? Qt.alpha(theme.accentText, 0.9) : window.subtleForeground
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignBottom
                                    Layout.bottomMargin: 5
                                    implicitHeight: 1
                                    color: rowWrap.workspace ? Qt.alpha(theme.accent, 0.22) : window.hairline
                                }

                                RelayLabel {
                                    Layout.alignment: Qt.AlignBottom
                                    text: String(rowWrap.sectionCount)
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: rowWrap.workspace ? Qt.alpha(theme.accentText, 0.82) : Qt.alpha(theme.foreground, 0.56)
                                }
                            }

                            Rectangle {
                                id: row
                                objectName: rowWrap.workspace ? ("workspaceResult_" + rowWrap.modelData.workspace)
                                                              : ("frameResult_" + rowWrap.index)
                                width: parent.width
                                height: rowWrap.workspace ? Math.max(window.resultRowHeight, 44) : window.resultRowHeight
                                radius: window.uiRadius
                                opacity: rowWrap.isMinimized && !rowWrap.selected ? 0.78 : 1.0
                                color: rowWrap.selected
                                    ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.20)
                                    : rowHover.hovered ? window.cardHoverFill
                                    : rowWrap.workspace ? Qt.alpha(theme.background, theme.light ? 0.46 : 0.34)
                                    : window.cardFill
                                border.width: 1
                                border.color: rowWrap.selected
                                    ? Qt.alpha(theme.accentText, 0.65)
                                    : rowHover.hovered ? window.cardBorder
                                    : rowWrap.workspace ? Qt.alpha(theme.accent, 0.24)
                                    : "transparent"
                                Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                                // Left accent indicator pill on selected row
                                Rectangle {
                                    visible: rowWrap.selected
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 4
                                    width: 3
                                    height: parent.height - 18
                                    radius: 1.5
                                    color: theme.accentText
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 13
                                    anchors.rightMargin: 12
                                    spacing: 11

                                    // Real app icon (when available) or distinct Space/Dropdown/Frame emblem
                                    Item {
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        readonly property bool isScratchTerm: !rowWrap.workspace && window.isScratchTerminal(rowWrap.modelData)

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: parent.isScratchTerm
                                            radius: window.uiRadius
                                            clip: true
                                            color: Qt.alpha(theme.background, theme.light ? 0.82 : 0.72)
                                            border.width: 1
                                            border.color: rowWrap.selected
                                                ? Qt.alpha(theme.accentText, 0.72)
                                                : Qt.alpha(theme.foreground, 0.24)

                                            Canvas {
                                                anchors.fill: parent
                                                readonly property bool sel: rowWrap.selected
                                                readonly property color acc: theme.accent
                                                readonly property color accText: theme.accentText
                                                readonly property color fg: theme.foreground
                                                onSelChanged: requestPaint()
                                                onAccChanged: requestPaint()
                                                onAccTextChanged: requestPaint()
                                                onFgChanged: requestPaint()
                                                Component.onCompleted: requestPaint()
                                                onPaint: {
                                                    const ctx = getContext("2d")
                                                    ctx.clearRect(0, 0, width, height)
                                                    ctx.fillStyle = Qt.alpha(acc, sel ? 0.42 : 0.28)
                                                    ctx.fillRect(0, 0, width, 5)
                                                    ctx.fillStyle = Qt.alpha(acc, sel ? 0.22 : 0.14)
                                                    ctx.fillRect(3, 5, width - 6, 16)
                                                    ctx.strokeStyle = sel ? accText : fg
                                                    ctx.lineWidth = 1.4
                                                    ctx.lineCap = "round"
                                                    ctx.lineJoin = "round"
                                                    ctx.beginPath()
                                                    ctx.moveTo(8, 10)
                                                    ctx.lineTo(12, 13)
                                                    ctx.lineTo(8, 16)
                                                    ctx.stroke()
                                                    ctx.beginPath()
                                                    ctx.moveTo(14.5, 16)
                                                    ctx.lineTo(20.5, 16)
                                                    ctx.stroke()
                                                    ctx.strokeStyle = accText
                                                    ctx.beginPath()
                                                    ctx.moveTo(width * 0.5 - 3.5, 23.5)
                                                    ctx.lineTo(width * 0.5, 26.5)
                                                    ctx.lineTo(width * 0.5 + 3.5, 23.5)
                                                    ctx.stroke()
                                                }
                                            }
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !parent.isScratchTerm && rowAppIcon.status !== Image.Ready
                                            radius: rowWrap.workspace ? 15 : window.uiRadius
                                            color: rowWrap.selected
                                                ? Qt.alpha(theme.accent, 0.24)
                                                : rowWrap.workspace ? Qt.alpha(theme.accent, theme.light ? 0.12 : 0.15)
                                                : Qt.alpha(theme.foreground, 0.08)
                                            border.width: 1
                                            border.color: rowWrap.selected
                                                ? Qt.alpha(theme.accentText, 0.50)
                                                : rowWrap.workspace ? Qt.alpha(theme.accent, 0.38)
                                                : Qt.alpha(theme.foreground, 0.09)

                                            RelayLabel {
                                                anchors.centerIn: parent
                                                text: rowWrap.workspace ? "▦"
                                                    : rowWrap.isSpecial ? "◌"
                                                    : rowWrap.modelData.floating ? "❐" : "▣"
                                                color: rowWrap.selected || rowWrap.workspace
                                                    ? theme.accentText
                                                    : rowWrap.isSpecial ? window.subtleForeground : Qt.alpha(theme.foreground, 0.82)
                                                font.pixelSize: 15
                                            }
                                        }

                                        Image {
                                            id: rowAppIcon
                                            anchors.centerIn: parent
                                            width: 26
                                            height: 26
                                            sourceSize: Qt.size(52, 52)
                                            source: parent.isScratchTerm ? "" : rowWrap.iconUrl
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                            mipmap: true
                                            visible: !parent.isScratchTerm && status === Image.Ready
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        RelayLabel {
                                            objectName: rowWrap.workspace ? ("workspaceTitle_" + rowWrap.modelData.workspace)
                                                                          : ("frameTitle_" + rowWrap.index)
                                            Layout.fillWidth: true
                                            font.pixelSize: 13
                                            font.weight: rowWrap.selected || rowWrap.workspace ? Font.DemiBold : Font.Medium
                                            text: {
                                                if (rowWrap.workspace && rowWrap.modelData.title === String(rowWrap.modelData.workspace)) {
                                                    if ((rowWrap.modelData.station ?? 0) > 0)
                                                        return qsTr("Station %1 · %2").arg(rowWrap.modelData.station).arg(rowWrap.modelData.monitor)
                                                    const num = (rowWrap.modelData.displayNumber ?? 0) > 0
                                                        ? rowWrap.modelData.displayNumber : rowWrap.modelData.workspace
                                                    return (rowWrap.modelData.monitor || "").length > 0
                                                        ? qsTr("Space %1 · %2").arg(num).arg(rowWrap.modelData.monitor)
                                                        : qsTr("Space %1").arg(num)
                                                }
                                                return rowWrap.modelData.title || rowWrap.modelData.app
                                            }
                                        }
                                        RelayLabel {
                                            objectName: rowWrap.workspace ? ("workspaceSubtitle_" + rowWrap.modelData.workspace)
                                                                          : ("frameSubtitle_" + rowWrap.index)
                                            Layout.fillWidth: true
                                            visible: (rowWrap.workspace || backend.showAppSubtitle) && text.length > 0
                                            text: {
                                                if (rowWrap.workspace) {
                                                    const countLabel = window.windowCountLabel(rowWrap.modelData.frameCount ?? 0)
                                                    const modeText = window.modeLabel(rowWrap.modelData.workspaceMode || "dwindle")
                                                    return qsTr("%1 · %2").arg(countLabel).arg(modeText)
                                                }
                                                const appName = rowWrap.modelData.app || ""
                                                const stateLabel = rowWrap.isMinimized ? qsTr("Minimized")
                                                    : rowWrap.isSpecial ? qsTr("Special (%1)").arg(rowWrap.specialName || "hidden")
                                                    : rowWrap.modelData.floating ? qsTr("Floating") : qsTr("Tiled")
                                                return appName.length > 0 ? qsTr("%1 · %2").arg(appName).arg(stateLabel) : stateLabel
                                            }
                                            color: rowWrap.workspace ? Qt.alpha(theme.foreground, 0.72) : window.subtleForeground
                                            font.pixelSize: 11
                                        }
                                    }

                                    // Quick Snap action on hover/selection for snappable frames
                                    Rectangle {
                                        visible: rowWrap.snappable && (rowWrap.selected || rowHover.hovered)
                                        radius: height / 2
                                        implicitWidth: rowSnapLabel.implicitWidth + 14
                                        implicitHeight: 22
                                        color: rowSnapHover.hovered
                                            ? Qt.alpha(theme.accent, 0.28)
                                            : Qt.alpha(theme.accent, 0.16)
                                        border.width: 1
                                        border.color: Qt.alpha(theme.accentText, 0.45)

                                        RelayLabel {
                                            id: rowSnapLabel
                                            anchors.centerIn: parent
                                            text: qsTr("Snap")
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            color: theme.accentText
                                        }
                                        TapHandler {
                                            gesturePolicy: TapHandler.WithinBounds
                                            onTapped: window.showSnapForAddress(rowWrap.modelData.address)
                                        }
                                        HoverHandler { id: rowSnapHover; cursorShape: Qt.PointingHandCursor }
                                    }

                                    // Location / Space pill (hidden when already filtered to that single space)
                                    Rectangle {
                                        visible: rowWrap.workspace || window.selectedSpaceFilter === 0 || searchField.text.trim().length > 0 || rowWrap.isSpecial
                                        radius: height / 2
                                        implicitWidth: wsBadge.implicitWidth + 14
                                        implicitHeight: 22
                                        color: rowWrap.selected
                                            ? Qt.alpha(theme.accent, 0.22)
                                            : rowWrap.workspace ? Qt.alpha(theme.accent, theme.light ? 0.12 : 0.14)
                                            : Qt.alpha(theme.foreground, 0.07)
                                        border.width: 1
                                        border.color: rowWrap.selected
                                            ? Qt.alpha(theme.accentText, 0.45)
                                            : rowWrap.workspace ? Qt.alpha(theme.accent, 0.36)
                                            : Qt.alpha(theme.foreground, 0.08)

                                        RelayLabel {
                                            id: wsBadge
                                            objectName: rowWrap.workspace ? ("workspaceBadge_" + rowWrap.modelData.workspace)
                                                                          : ("frameBadge_" + rowWrap.index)
                                            anchors.centerIn: parent
                                            text: {
                                                if (rowWrap.isMinimized)
                                                    return qsTr("Minimized")
                                                if (rowWrap.isSpecial)
                                                    return rowWrap.specialName.length > 0 ? rowWrap.specialName : qsTr("Special")
                                                const tag = (rowWrap.modelData.station ?? 0) > 0
                                                    ? "S" + rowWrap.modelData.station
                                                    : "#" + ((rowWrap.modelData.displayNumber ?? 0) > 0
                                                             ? rowWrap.modelData.displayNumber : rowWrap.modelData.workspace)
                                                if (rowWrap.workspace)
                                                    return qsTr("Space %1").arg(tag)
                                                return (rowWrap.modelData.monitor || "").length > 0
                                                    ? tag + " · " + rowWrap.modelData.monitor
                                                    : tag
                                            }
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: rowWrap.selected || rowWrap.workspace ? theme.accentText : window.subtleForeground
                                        }
                                    }
                                }
                                TapHandler { onTapped: window.activateResult(rowWrap.index) }
                                HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                            }
                        }
                    }
                }
            }
        }
    }
}
