import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Page 1: Settings, the admin side: Shortcuts and Advanced
ColumnLayout {
    id: settingsPage
    property alias mainShortcutEditor: mainShortcutEditor
    property alias searchShortcutEditor: searchShortcutEditor
    property alias spotlightShortcutEditor: spotlightShortcutEditor
    spacing: window.cardSpacing

    // A new section starts at its top.
    Connections {
        target: window
        function onSettingsTabChanged() { settingsFlick.contentY = 0 }
    }

    Flickable {
        id: settingsFlick
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: settingsStack.activeTabHeight + 4
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Connections {
            target: window
            function onSettingsTabChanged() { settingsFlick.contentY = 0 }
        }

        StackLayout {
            id: settingsStack
            width: parent.width - 4
            readonly property real activeTabHeight: {
                const cur = currentIndex >= 0 && currentIndex < children.length ? children[currentIndex] : null
                return cur ? cur.implicitHeight : 0
            }
            height: activeTabHeight
            currentIndex: window.settingsTab
            property int lastTab: 0
            property real foldStart: 4.5
            transform: Rotation {
                id: settingsFoldRot
                origin.x: settingsStack.width * 0.5
                origin.y: Math.min(220, settingsStack.height * 0.35)
                axis { x: 0; y: 1; z: 0 }
                angle: 0
            }
            onCurrentIndexChanged: {
                if (window.fade(1) > 0 && currentIndex !== lastTab) {
                    const dir = currentIndex > lastTab ? 1 : -1
                    foldStart = (window.rightToLeft ? -dir : dir) * 4.5
                    settingsFoldAnim.restart()
                    origamiEmblem.flap()
                }
                lastTab = currentIndex
            }
            ParallelAnimation {
                id: settingsFoldAnim
                NumberAnimation { target: settingsFoldRot; property: "angle"; from: settingsStack.foldStart; to: 0; duration: window.motion(Ix.short); easing.type: Easing.OutCubic }
                NumberAnimation { target: settingsStack; property: "opacity"; from: window.fade(1) > 0 ? 0.76 : 1.0; to: 1.0; duration: window.fade(Ix.short); easing.type: Easing.OutCubic }
            }

            // Tab 0: Shortcuts (Record OR Type)
            ColumnLayout {
                spacing: 10

                ShortcutEditorCard {
                    id: mainShortcutEditor
                    recorderId: "main"
                    title: qsTr("Global shortcut")
                    subtitle: qsTr("Open the frame switcher and cycle frames")
                    currentValue: backend.shortcut
                    defaultValue: "Super+Tab"
                    placeholder: "Super+Tab"
                    allowClear: false
                    fieldObjectName: "shortcutField"
                    recordButtonObjectName: "recordShortcutButton"
                    recorderObjectName: "shortcutRecorder"
                    onApplyRequested: function(text) { backend.saveShortcut(text) }
                }

                ShortcutEditorCard {
                    id: searchShortcutEditor
                    recorderId: "search"
                    title: qsTr("Quick search shortcut")
                    subtitle: qsTr("Optional shortcut to open all-space search directly")
                    currentValue: backend.searchShortcut
                    defaultValue: ""
                    placeholder: qsTr("e.g. Super+Shift+Tab")
                    allowClear: true
                    fieldObjectName: "searchShortcutField"
                    recordButtonObjectName: "recordSearchShortcutButton"
                    recorderObjectName: "searchShortcutRecorder"
                    onApplyRequested: function(text) { backend.saveSearchShortcut(text) }
                }

                ShortcutEditorCard {
                    id: spotlightShortcutEditor
                    recorderId: "spotlight"
                    title: qsTr("Spotlight shortcut")
                    subtitle: qsTr("One search for apps and Omarchy, plus files, sums and emoji behind a prefix. On the Island it drops out of the island.")
                    currentValue: backend.spotlightShortcut
                    defaultValue: "Super+Period"
                    placeholder: "Super+Period"
                    allowClear: true
                    fieldObjectName: "spotlightShortcutField"
                    recordButtonObjectName: "recordSpotlightShortcutButton"
                    recorderObjectName: "spotlightShortcutRecorder"
                    onApplyRequested: function(text) { backend.saveSpotlightShortcut(text) }
                }

                // What a Spotlight search starts with to search one thing only.
                SettingsCard {
                    objectName: "spotlightPrefixesCard"

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RelayLabel {
                                Layout.fillWidth: true
                                text: qsTr("Spotlight prefixes")
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                            RelayLabel {
                                Layout.fillWidth: true
                                text: qsTr("Start a search with one of these to search only that. Leave one empty to turn it off.")
                                font.pixelSize: 11
                                color: window.subtleForeground
                                wrapMode: Text.WordWrap
                            }
                        }
                        ActionButton {
                            text: qsTr("Defaults")
                            onClicked: backend.resetSpotlightPrefixes()
                        }
                        ActionButton {
                            text: qsTr("Try it")
                            onClicked: backend.openSpotlight()
                        }
                    }

                    Repeater {
                        model: [
                            { source: "commands", title: qsTr("Omarchy actions"), hint: qsTr("Only the Omarchy menu") },
                            { source: "files", title: qsTr("Files"), hint: qsTr("Files and folders in your home folder") },
                            { source: "calc", title: qsTr("Calculator"), hint: qsTr("Sums and unit conversions") },
                            { source: "emoji", title: qsTr("Emoji"), hint: qsTr("Types the emoji you pick") }
                        ]
                        delegate: RowLayout {
                            id: prefixRow
                            required property var modelData
                            readonly property string saved: String(backend.spotlightPrefixes[modelData.source] || "")
                            Layout.fillWidth: true
                            spacing: 10

                            TextField {
                                id: prefixField
                                objectName: "spotlightPrefix_" + prefixRow.modelData.source
                                Accessible.name: qsTr("Prefix for %1").arg(prefixRow.modelData.title)
                                implicitWidth: 52
                                implicitHeight: 34
                                horizontalAlignment: TextInput.AlignHCenter
                                verticalAlignment: TextInput.AlignVCenter
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                color: theme.foreground
                                maximumLength: 3
                                selectByMouse: true
                                text: prefixRow.saved
                                Connections {
                                    target: backend
                                    function onSpotlightPrefixesChanged() { prefixField.text = prefixRow.saved }
                                }
                                function commit() {
                                    if (text.trim() === prefixRow.saved) return
                                    if (!backend.setSpotlightPrefix(prefixRow.modelData.source, text)) text = prefixRow.saved
                                }
                                onAccepted: commit()
                                onEditingFinished: commit()
                                background: Rectangle {
                                    radius: window.controlRadius
                                    color: Qt.alpha(theme.background, theme.light ? 0.65 : 0.45)
                                    border.width: 1
                                    border.color: prefixField.activeFocus ? theme.accent : window.cardBorder
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: prefixRow.modelData.title
                                    font.pixelSize: 13
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: prefixRow.saved
                                        ? qsTr("%1. Type %2 first, like %2%3").arg(prefixRow.modelData.hint).arg(prefixRow.saved)
                                            .arg(prefixRow.modelData.source === "calc" ? "12*7.5" : prefixRow.modelData.source === "emoji" ? "smile" : prefixRow.modelData.source === "files" ? "notes" : "theme")
                                        : qsTr("%1. Off: no prefix").arg(prefixRow.modelData.hint)
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            // Tab 1: Advanced (Global kill switch & reset)
            ColumnLayout {
                spacing: window.cardSpacing

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: killSwitchCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: backend.enabled
                        ? window.cardFill
                        : Qt.alpha(window.dangerColor, theme.light ? 0.08 : 0.11)
                    border.width: 1
                    border.color: backend.enabled
                        ? window.cardBorder
                        : Qt.alpha(window.dangerColor, 0.42)

                    ColumnLayout {
                        id: killSwitchCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Kill Omagami")
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }

                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Disables Omagami across all workspaces and monitors — Super+Tab HUD, frosted glass, bar integration, snapping, and Hyprland hooks — restoring stock Omarchy until switched off.")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    wrapMode: Text.WordWrap
                                }
                            }

                            TogglePill {
                                id: globalEnableSwitch
                                objectName: "globalEnableSwitch"
                                Accessible.name: qsTr("Kill Omagami")
                                danger: true
                                onToggled: {
                                    if (!checked)
                                        window.confirmRemoveOmagami = false
                                    backend.enabled = !checked
                                }
                                Binding on checked {
                                    value: !backend.enabled
                                }
                            }
                        }

                        Rectangle {
                            visible: !backend.enabled
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: Qt.alpha(window.dangerColor, 0.24)
                        }

                        RelayLabel {
                            visible: !backend.enabled
                            Layout.fillWidth: true
                            text: qsTr("Omagami is killed on all workspaces. Switch off to restore your setup.")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: window.dangerColor
                            wrapMode: Text.WordWrap
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: backend.enabled ? window.hairline : Qt.alpha(window.dangerColor, 0.24)
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                opacity: backend.enabled ? 0.55 : 1.0
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Remove Omagami")
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: backend.enabled
                                        ? qsTr("Turn on Kill Omagami first, then you can remove it.")
                                        : qsTr("Uninstalls Omagami, its Hyprland hooks, bar plugins, and settings.")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    wrapMode: Text.WordWrap
                                }
                            }

                            ActionButton {
                                visible: !backend.enabled && window.confirmRemoveOmagami
                                text: qsTr("Cancel")
                                onClicked: window.confirmRemoveOmagami = false
                            }
                            ActionButton {
                                objectName: "removeOmagamiButton"
                                enabled: !backend.enabled
                                text: (!backend.enabled && window.confirmRemoveOmagami)
                                    ? qsTr("Confirm remove")
                                    : qsTr("Remove Omagami")
                                danger: true
                                onClicked: {
                                    if (!window.confirmRemoveOmagami) {
                                        window.confirmRemoveOmagami = true
                                        return
                                    }
                                    window.confirmRemoveOmagami = false
                                    backend.removeOmagami()
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: resetCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: resetCardCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Reset settings")
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Restore appearance, glass, and behavior preferences to defaults.")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    wrapMode: Text.WordWrap
                                }
                            }

                            // Acts at once; the toast's Undo puts every value back.
                            ActionButton {
                                objectName: "resetSettingsButton"
                                text: qsTr("Reset appearance & behavior")
                                danger: true
                                onClicked: {
                                    window.confirmRemoveOmagami = false
                                    backend.resetSettings()
                                    window.offerUndo(qsTr("Settings reset to defaults"), null,
                                                     () => backend.undoResetSettings())
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
