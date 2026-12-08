import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../Interaction.js" as Ix


Rectangle {
    id: editor
    property string recorderId: ""
    property string title: ""
    property string subtitle: ""
    property string currentValue: ""
    property string defaultValue: ""
    property string placeholder: ""
    property bool allowClear: false
    property string fieldObjectName: ""
    property string recordButtonObjectName: ""
    property string recorderObjectName: ""
    signal applyRequested(string text)

    readonly property bool isRecording: window.activeRecorder === recorderId
    property var heldModifiers: []
    property bool justCaptured: false
    readonly property string draftTrimmed: inputField.text.trim()
    readonly property string draftNormalized: draftTrimmed.length > 0 ? backend.normalizeShortcut(draftTrimmed) : ""
    readonly property bool draftValid: draftTrimmed.length === 0 ? allowClear : draftNormalized.length > 0
    readonly property bool canApply: !backend.busy && draftValid
        && (draftTrimmed.length === 0 ? currentValue.length > 0 : draftNormalized !== currentValue)

    function syncFromBackend() {
        inputField.text = currentValue
        justCaptured = false
        heldModifiers = []
    }

    function focusInput() {
        inputField.forceActiveFocus()
        inputField.selectAll()
    }

    function startRecording() {
        justCaptured = false
        heldModifiers = []
        backend.clearError()
        window.activeRecorder = recorderId
        recorderBox.forceActiveFocus()
    }

    function cancelRecording() {
        if (isRecording)
            window.activeRecorder = ""
        heldModifiers = []
        inputField.forceActiveFocus()
    }

    Layout.fillWidth: true
    implicitHeight: editorColumn.implicitHeight + 24
    radius: window.cardRadius
    color: window.cardFill
    border.width: 1
    border.color: isRecording ? Qt.alpha(theme.accent, 0.85) : window.cardBorder
    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }

    ColumnLayout {
        id: editorColumn
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                RelayLabel {
                    Layout.fillWidth: true
                    text: editor.title
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                RelayLabel {
                    Layout.fillWidth: true
                    text: editor.subtitle
                    font.pixelSize: 11
                    color: window.subtleForeground
                }
            }

            ChordPreview {
                visible: editor.currentValue.length > 0
                parts: backend.shortcutParts(editor.currentValue)
                accented: true
            }
            Rectangle {
                visible: editor.currentValue.length === 0
                radius: window.chipRadius
                color: Qt.alpha(theme.foreground, 0.08)
                implicitWidth: unsetLabel.implicitWidth + 12
                implicitHeight: 22
                RelayLabel {
                    id: unsetLabel
                    anchors.centerIn: parent
                    text: qsTr("Not set")
                    font.pixelSize: 11
                    color: window.subtleForeground
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            // Typing mode input field (always present in tree so tests can inspect/type directly).
            TextField {
                id: inputField
                Accessible.name: editor.title
                objectName: editor.fieldObjectName
                visible: !editor.isRecording
                Layout.fillWidth: true
                implicitHeight: 34
                leftPadding: 10
                rightPadding: 10
                topPadding: 0
                bottomPadding: 0
                verticalAlignment: TextInput.AlignVCenter
                font.pixelSize: 13
                color: theme.foreground
                selectByMouse: true
                maximumLength: 40
                enabled: !backend.busy
                onTextEdited: editor.justCaptured = false
                onAccepted: if (editor.canApply) editor.applyRequested(inputField.text)

                RelayLabel {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    visible: inputField.text.length === 0 && inputField.preeditText.length === 0
                    text: editor.placeholder
                    font.pixelSize: 13
                    color: window.subtleForeground
                }

                background: Rectangle {
                    radius: window.controlRadius
                    color: Qt.alpha(theme.background, theme.light ? 0.65 : 0.45)
                    border.width: 1
                    border.color: inputField.activeFocus
                        ? theme.accent
                        : (editor.draftTrimmed.length > 0 && !editor.draftValid)
                            ? window.dangerColor
                            : window.cardBorder
                    Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
                }
            }

            // Live recording capture box.
            Rectangle {
                id: recorderBox
                objectName: editor.recorderObjectName
                visible: editor.isRecording
                Layout.fillWidth: true
                implicitHeight: 34
                radius: window.controlRadius
                color: Qt.alpha(theme.accent, theme.light ? 0.10 : 0.14)
                border.width: 1.5
                border.color: theme.accent
                focus: editor.isRecording
                onActiveFocusChanged: if (!activeFocus && editor.isRecording) editor.cancelRecording()

                Keys.onPressed: function(event) {
                    if (!editor.isRecording)
                        return
                    event.accepted = true
                    if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) {
                        editor.cancelRecording()
                        return
                    }
                    editor.heldModifiers = backend.modifiersFromMask(event.modifiers)
                    const captured = backend.shortcutFromKeyEvent(event.key, event.modifiers)
                    if (captured.length > 0) {
                        inputField.text = captured
                        editor.justCaptured = true
                        editor.heldModifiers = []
                        window.activeRecorder = ""
                        inputField.forceActiveFocus()
                    }
                }

                Keys.onReleased: function(event) {
                    if (!editor.isRecording)
                        return
                    event.accepted = true
                    editor.heldModifiers = backend.modifiersFromMask(event.modifiers)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 8

                    Rectangle {
                        id: recPulse
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: window.dangerColor
                        SequentialAnimation on opacity {
                            running: editor.isRecording && window.motion(1) > 0
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) recPulse.opacity = 1.0
                            NumberAnimation { from: 1.0; to: 0.25; duration: 550; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.25; to: 1.0; duration: 550; easing.type: Easing.InOutSine }
                        }
                    }

                    ChordPreview {
                        visible: editor.heldModifiers.length > 0
                        parts: editor.heldModifiers
                        accented: true
                        compact: true
                    }

                    RelayLabel {
                        Layout.fillWidth: true
                        text: editor.heldModifiers.length > 0
                            ? qsTr("+ press a key…")
                            : qsTr("Press shortcut keys…")
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: theme.accentText
                    }

                    Keycap {
                        label: "Esc"
                        compact: true
                    }
                }
            }

            ActionButton {
                objectName: editor.recordButtonObjectName
                focusPolicy: Qt.NoFocus
                text: editor.isRecording ? qsTr("Cancel") : qsTr("Record")
                dot: !editor.isRecording
                dotColor: window.dangerColor
                active: editor.isRecording
                buttonHeight: 34
                enabled: !backend.busy
                onClicked: editor.isRecording ? editor.cancelRecording() : editor.startRecording()
            }

            ActionButton {
                text: qsTr("Apply")
                primary: editor.canApply
                buttonHeight: 34
                enabled: editor.canApply && !editor.isRecording
                onClicked: editor.applyRequested(inputField.text)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            RelayLabel {
                Layout.fillWidth: true
                font.pixelSize: 11
                color: editor.justCaptured ? window.successColor
                     : (editor.draftTrimmed.length > 0 && !editor.draftValid) ? window.dangerColor
                     : window.subtleForeground
                text: editor.isRecording
                    ? qsTr("Hold a modifier (Super, Ctrl, Alt, Shift) and press a key. Esc cancels.")
                    : editor.justCaptured
                        ? qsTr("Captured %1 — click Apply or press Enter to save.").arg(editor.draftNormalized)
                    : (editor.draftTrimmed.length > 0 && !editor.draftValid)
                        ? qsTr("Use a modifier and key, e.g. Super+Tab or Alt+Grave.")
                        : qsTr("Type a shortcut or click Record to capture it from your keyboard.")
            }

            ActionButton {
                visible: editor.defaultValue.length > 0
                text: qsTr("Restore Super+Tab")
                buttonHeight: 26
                enabled: !backend.busy && editor.currentValue !== editor.defaultValue
                onClicked: editor.applyRequested(editor.defaultValue)
            }
            ActionButton {
                visible: editor.allowClear && editor.currentValue.length > 0
                text: qsTr("Clear")
                danger: true
                buttonHeight: 26
                enabled: !backend.busy
                onClicked: editor.applyRequested("")
            }
        }
    }
}
