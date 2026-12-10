import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Page 1: Settings Studio (Shortcuts, Appearance, Behavior)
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

            // Tab 1: Appearance & Glass
            ColumnLayout {
                spacing: window.cardSpacing

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: glassCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: glassCardCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        SettingToggleRow {
                            title: qsTr("Frosted glass")
                            subtitle: qsTr("Applies live blur to Omagami, bar, launcher, and shell popups")
                            checked: backend.glass
                            onToggled: function(v) { backend.glass = v }
                        }

                        ColumnLayout {
                            visible: backend.glass
                            Layout.fillWidth: true
                            spacing: window.cardSpacing

                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                            SettingSliderRow {
                                objectName: "blurOpacitySlider"
                                title: qsTr("Opacity")
                                valueText: qsTr("%1%").arg(backend.glassOpacity)
                                from: 15
                                to: 100
                                stepSize: 1
                                value: backend.glassOpacity
                                sliderEnabled: backend.glass
                                onMoved: function(v) { backend.glassOpacity = Math.round(v) }
                            }

                            SettingSliderRow {
                                objectName: "blurStrengthSlider"
                                title: qsTr("Blur")
                                valueText: backend.blurStrength <= 0
                                    ? qsTr("Off")
                                    : qsTr("%1 px · %2×")
                                        .arg(Math.max(1, Math.round(1 + backend.blurStrength * 0.19)))
                                        .arg(Math.max(1, Math.min(5, Math.round(1 + backend.blurStrength * 0.04))))
                                from: 0
                                to: 100
                                stepSize: 1
                                value: backend.blurStrength
                                sliderEnabled: backend.glass
                                onMoved: function(v) { backend.blurStrength = Math.round(v) }
                            }

                            SettingSliderRow {
                                objectName: "blurTintSlider"
                                title: qsTr("Tinting")
                                valueText: qsTr("%1%").arg(backend.accentTint)
                                from: 0
                                to: 50
                                stepSize: 1
                                value: backend.accentTint
                                sliderEnabled: backend.glass
                                onMoved: function(v) { backend.accentTint = Math.round(v) }
                            }

                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                            SettingSliderRow {
                                objectName: "blurVibrancySlider"
                                title: qsTr("Vibrancy")
                                valueText: qsTr("%1%").arg(backend.blurVibrancy)
                                from: 0
                                to: 100
                                stepSize: 1
                                value: backend.blurVibrancy
                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                onMoved: function(v) { backend.blurVibrancy = Math.round(v) }
                            }

                            SettingSliderRow {
                                objectName: "blurBrightnessSlider"
                                title: qsTr("Brightness")
                                valueText: qsTr("%1%").arg(backend.blurBrightness)
                                from: 40
                                to: 140
                                stepSize: 1
                                value: backend.blurBrightness
                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                onMoved: function(v) { backend.blurBrightness = Math.round(v) }
                            }

                            SettingSliderRow {
                                objectName: "blurNoiseSlider"
                                title: qsTr("Noise")
                                valueText: qsTr("%1%").arg(backend.blurNoise)
                                from: 0
                                to: 10
                                stepSize: 1
                                value: backend.blurNoise
                                sliderEnabled: backend.glass && backend.blurStrength > 0
                                onMoved: function(v) { backend.blurNoise = Math.round(v) }
                            }

                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                            SettingToggleRow {
                                objectName: "glassTerminalsToggle"
                                title: qsTr("Agent & terminals")
                                subtitle: qsTr("Follow Omagami blur and glass settings on Agent and terminals")
                                checked: backend.glassTerminals
                                enabled: backend.glass && !backend.systemBlur
                                onToggled: function(v) { backend.glassTerminals = v }
                            }

                            RowLayout {
                                objectName: "glassWindowToggle"
                                Layout.fillWidth: true
                                spacing: 12
                                enabled: backend.glass
                                opacity: enabled ? 1.0 : Ix.disabledOpacity

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    RowLayout {
                                        spacing: 8
                                        RelayLabel {
                                            text: qsTr("Window glass shortcut")
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                        }
                                        ChordPreview {
                                            parts: ["Super", "Backspace"]
                                            compact: true
                                            accented: backend.glassWindowToggle
                                        }
                                    }
                                    RelayLabel {
                                        Layout.fillWidth: true
                                        text: qsTr("Toggle frosted glass per window with the default opacity keybind")
                                        font.pixelSize: 11
                                        color: window.subtleForeground
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                TogglePill {
                                    onToggled: backend.glassWindowToggle = checked
                                    Accessible.name: qsTr("Window glass shortcut")
                                    Binding on checked {
                                        value: backend.glassWindowToggle
                                    }
                                }
                            }

                            SettingToggleRow {
                                objectName: "systemBlurToggle"
                                title: qsTr("All apps")
                                subtitle: qsTr("Apply translucency and live blur to all open app frames")
                                checked: backend.systemBlur
                                enabled: backend.glass
                                onToggled: function(v) { backend.systemBlur = v }
                            }

                            ColumnLayout {
                                id: appGlassList
                                objectName: "appGlassList"
                                visible: !backend.systemBlur
                                Layout.fillWidth: true
                                spacing: 6

                                RelayLabel {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    text: qsTr("Per-app glass (off by default)")
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: window.subtleForeground
                                }

                                Repeater {
                                    model: backend.glassAppEntries
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: appRowLayout.implicitHeight + 14
                                        radius: window.controlRadius
                                        color: modelData.enabled
                                            ? Qt.alpha(theme.accent, theme.light ? 0.10 : 0.12)
                                            : Qt.alpha(theme.foreground, theme.light ? 0.03 : 0.035)
                                        border.width: 1
                                        border.color: modelData.enabled
                                            ? Qt.alpha(theme.accent, 0.35)
                                            : window.hairline

                                        RowLayout {
                                            id: appRowLayout
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            anchors.topMargin: 7
                                            anchors.bottomMargin: 7
                                            spacing: 10

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1

                                                RowLayout {
                                                    spacing: 6
                                                    RelayLabel {
                                                        text: modelData.label
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                    }
                                                    Rectangle {
                                                        visible: !!modelData.running
                                                        radius: window.chipRadius
                                                        color: Qt.alpha(window.successColor, 0.15)
                                                        border.width: 1
                                                        border.color: Qt.alpha(window.successColor, 0.40)
                                                        implicitWidth: openBadgeText.implicitWidth + 8
                                                        implicitHeight: 16
                                                        RelayLabel {
                                                            id: openBadgeText
                                                            anchors.centerIn: parent
                                                            text: qsTr("Open")
                                                            font.pixelSize: 9
                                                            font.weight: Font.DemiBold
                                                            color: window.successColor
                                                        }
                                                    }
                                                }
                                                RelayLabel {
                                                    Layout.fillWidth: true
                                                    text: modelData.subtitle
                                                    font.pixelSize: 11
                                                    color: window.subtleForeground
                                                }
                                            }

                                            ActionButton {
                                                visible: !!modelData.removable
                                                ghost: true
                                                text: qsTr("Clear")
                                                buttonHeight: 24
                                                leftPadding: 8
                                                rightPadding: 8
                                                onClicked: backend.removeGlassApp(modelData.id)
                                            }

                                            TogglePill {
                                                onToggled: backend.setAppGlassEnabled(modelData.id, checked)
                                                Accessible.name: modelData.label
                                                Binding on checked {
                                                    value: !!modelData.enabled
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    spacing: 8

                                    TextField {
                                        id: addGlassAppField
                                        Accessible.name: qsTr("Add app class (e.g. folio, obsidian)…")
                                        objectName: "addGlassAppField"
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        placeholderText: qsTr("Add app class (e.g. folio, obsidian)…")
                                        font.pixelSize: 12
                                        color: theme.foreground
                                        placeholderTextColor: window.subtleForeground
                                        selectByMouse: true
                                        leftPadding: 10
                                        rightPadding: 10
                                        background: Rectangle {
                                            radius: window.uiRadius
                                            color: Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.07)
                                            border.width: 1
                                            border.color: addGlassAppField.activeFocus ? theme.accent : window.cardBorder
                                        }
                                        onAccepted: {
                                            const value = text.trim()
                                            if (value.length > 0) {
                                                backend.addGlassApp(value)
                                                text = ""
                                            }
                                        }
                                    }

                                    ActionButton {
                                        text: qsTr("Add")
                                        buttonHeight: 32
                                        enabled: addGlassAppField.text.trim().length > 0
                                        onClicked: {
                                            backend.addGlassApp(addGlassAppField.text.trim())
                                            addGlassAppField.text = ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: shapeCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: shapeCardCol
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
                                    text: qsTr("Window shape")
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                RelayLabel {
                                    Layout.fillWidth: true
                                    text: qsTr("Rounding and outline for every window, Omagami and Super+Tab")
                                    font.pixelSize: 11
                                    color: window.subtleForeground
                                    wrapMode: Text.WordWrap
                                }
                            }
                            // Live preview of the current corner radius and border width.
                            Rectangle {
                                id: shapePreview
                                objectName: "windowShapePreview"
                                readonly property int previewRadius: backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                                readonly property int previewBorder: backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                                implicitWidth: 56
                                implicitHeight: 38
                                radius: Math.min(previewRadius, height / 2)
                                color: Qt.alpha(theme.foreground, 0.08)
                                border.width: Math.max(previewBorder, 1)
                                border.color: previewBorder > 0 ? theme.accent : Qt.alpha(theme.foreground, 0.22)
                                Behavior on radius { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                                Rectangle {
                                    x: 8; y: 8
                                    width: parent.width * 0.45; height: 3; radius: 1.5
                                    color: Qt.alpha(theme.foreground, 0.30)
                                }
                                Rectangle {
                                    x: 8; y: 15
                                    width: parent.width * 0.3; height: 3; radius: 1.5
                                    color: Qt.alpha(theme.foreground, 0.18)
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                        SettingSliderRow {
                            objectName: "cornerStrengthSlider"
                            title: qsTr("Corner radius")
                            followsTheme: backend.cornerStrength < 0
                            valueText: {
                                const v = backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                                const shown = v <= 0 ? qsTr("Square") : qsTr("%1 px").arg(v)
                                return followsTheme ? qsTr("Theme · %1").arg(shown) : shown
                            }
                            from: 0
                            to: 24
                            stepSize: 1
                            value: backend.cornerStrength >= 0 ? backend.cornerStrength : theme.radius
                            resettable: backend.cornerStrength >= 0
                            onMoved: function(v) { backend.cornerStrength = Math.round(v) }
                            onResetRequested: backend.cornerStrength = -1
                        }

                        SettingSliderRow {
                            objectName: "borderStrengthSlider"
                            title: qsTr("Border width")
                            followsTheme: backend.borderStrength < 0
                            valueText: {
                                const v = backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                                const shown = v <= 0 ? qsTr("None") : qsTr("%1 px").arg(v)
                                return followsTheme ? qsTr("Theme · %1").arg(shown) : shown
                            }
                            from: 0
                            to: 8
                            stepSize: 1
                            value: backend.borderStrength >= 0 ? backend.borderStrength : theme.borderSize
                            resettable: backend.borderStrength >= 0
                            onMoved: function(v) { backend.borderStrength = Math.round(v) }
                            onResetRequested: backend.borderStrength = -1
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: layoutCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: layoutCardCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Layout density")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        SpecimenPicker {
                            name: qsTr("Layout density")
                            Layout.fillWidth: true
                            currentId: backend.windowSize
                            items: [
                                { key: "compact", label: qsTr("Compact"), glyph: "density-compact" },
                                { key: "standard", label: qsTr("Standard"), glyph: "density-standard" },
                                { key: "spacious", label: qsTr("Spacious"), glyph: "density-spacious" }
                            ]
                            onPicked: function(value) { backend.windowSize = value }
                        }

                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Motion")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        DetentPicker {
                            name: qsTr("Motion")
                            objectName: "motionSelector"
                            Layout.fillWidth: true
                            currentId: backend.motion
                            items: [
                                { key: "full", label: qsTr("Full") },
                                { key: "reduced", label: qsTr("Reduced") },
                                { key: "off", label: qsTr("Off") }
                            ]
                            onPicked: function(value) { backend.motion = value }
                        }
                        RelayLabel {
                            Layout.fillWidth: true
                            text: backend.motion === "full" ? qsTr("Panels fold open and selections slide")
                                : backend.motion === "reduced" ? qsTr("Nothing moves; panels fade in so changes stay visible")
                                : qsTr("Every change is instant")
                            color: window.subtleForeground
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }

                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Theme animations")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        RelayLabel {
                            Layout.fillWidth: true
                            text: window.themeAnimationDescription(backend.themeAnimationMode)
                            font.pixelSize: 11
                            color: window.subtleForeground
                            wrapMode: Text.WordWrap
                        }
                        DetentPicker {
                            name: qsTr("Theme animations")
                            Layout.fillWidth: true
                            currentId: backend.themeAnimationMode
                            items: [
                                { key: "all", label: qsTr("Full") },
                                { key: "boot-only", label: qsTr("Boot only") },
                                { key: "off", label: qsTr("Paused") }
                            ]
                            onPicked: function(value) { backend.themeAnimationMode = value }
                        }
                    }
                }
            }

            // Tab 2: Behavior
            ColumnLayout {
                spacing: window.cardSpacing

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: sortCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: sortCardCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        RelayLabel {
                            Layout.fillWidth: true
                            text: qsTr("Sort frames by")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        FoldMenu {
                            name: qsTr("Sort order")
                            Layout.fillWidth: true
                            currentId: backend.sortOrder
                            items: [
                                { key: "recent", label: qsTr("Recent") },
                                { key: "workspace", label: qsTr("Space") },
                                { key: "title", label: qsTr("Name") }
                            ]
                            onPicked: function(value) { backend.sortOrder = value }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: togglesCardCol.implicitHeight + window.cardPadding * 2
                    radius: window.cardRadius
                    color: window.cardFill
                    border.width: 1
                    border.color: window.cardBorder

                    ColumnLayout {
                        id: togglesCardCol
                        anchors.fill: parent
                        anchors.margins: window.cardPadding
                        spacing: window.cardSpacing

                        SettingToggleRow {
                            title: qsTr("Show spaces in search")
                            subtitle: qsTr("Include space entries alongside open frames")
                            checked: backend.showWorkspacesInSearch
                            onToggled: function(v) { backend.showWorkspacesInSearch = v }
                        }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                        SettingToggleRow {
                            title: qsTr("Show app subtitles")
                            subtitle: qsTr("Display the application class beneath each frame title")
                            checked: backend.showAppSubtitle
                            onToggled: function(v) { backend.showAppSubtitle = v }
                        }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                        SettingToggleRow {
                            title: qsTr("Show keyboard hints")
                            subtitle: qsTr("Display the shortcut bar at the bottom of Omagami")
                            checked: backend.showFooterHints
                            onToggled: function(v) { backend.showFooterHints = v }
                        }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                        SettingToggleRow {
                            title: qsTr("Auto-arrange companion frames")
                            subtitle: qsTr("Place other floating frames into remaining snap zones")
                            checked: backend.autoArrangeCompanions
                            onToggled: function(v) { backend.autoArrangeCompanions = v }
                        }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: window.hairline }
                        SettingToggleRow {
                            title: qsTr("Edge-tile frames on drag")
                            subtitle: qsTr("Push cursor to the left or right display edge to tile half")
                            checked: backend.edgeTileOnDrag
                            onToggled: function(v) { backend.edgeTileOnDrag = v }
                        }
                    }
                }
            }

            // Tab 3: Advanced (Global kill switch & reset)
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
