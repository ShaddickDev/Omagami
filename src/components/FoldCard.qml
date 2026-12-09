import QtQuick
import QtQuick.Layouts
import "../Interaction.js" as Ix

// A card that folds open from its title. The title row says what is chosen
// inside (and shows it as a small specimen), so a closed card still answers
// "what is this set to?". depth 1 marks a card that belongs to the one above:
// it sits in, hung from a crease running down its leading edge.
Item {
    id: fold
    property string title: ""
    property string summary: ""
    property string glyph: ""
    property bool expanded: false
    property int depth: 0
    default property alias content: body.data
    signal toggled(bool open)

    Layout.fillWidth: true
    implicitHeight: card.height

    // The crease a sub-card hangs from.
    Rectangle {
        visible: fold.depth > 0
        x: 7
        y: -window.cardSpacing - 1
        width: 1.5
        height: parent.height + window.cardSpacing + 1
        color: Qt.alpha(theme.accentText, 0.35)
    }

    Rectangle {
        id: card
        x: fold.depth * 18
        width: parent.width - x
        height: header.height + bodyClip.height
        radius: window.cardRadius
        color: window.cardFill
        border.width: 1
        border.color: fold.expanded ? Qt.alpha(theme.accentText, 0.4) : window.cardBorder
        clip: true
        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

        Item {
            id: header
            width: parent.width
            height: 50

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: card.radius
                color: Qt.alpha(theme.foreground, press.stateLayer)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: window.cardPadding
                anchors.rightMargin: window.cardPadding
                spacing: 12

                // Kept even when empty, so every title starts in line.
                SpecimenGlyph {
                    opacity: fold.glyph.length > 0 ? 1 : 0
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 26
                    kind: fold.glyph
                    chosen: fold.expanded
                }
                RelayLabel {
                    Layout.fillWidth: true
                    text: fold.title
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                // Open, the choices say it themselves.
                RelayLabel {
                    visible: !fold.expanded
                    text: fold.summary
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: fold.expanded ? window.subtleForeground : theme.accentText
                }
                // Chevron: points down closed, up open.
                Canvas {
                    id: chevron
                    Layout.preferredWidth: 12
                    Layout.preferredHeight: 12
                    rotation: fold.expanded ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        ctx.beginPath()
                        ctx.moveTo(2, 4); ctx.lineTo(6, 8); ctx.lineTo(10, 4)
                        ctx.lineWidth = 1.6
                        ctx.lineCap = "round"; ctx.lineJoin = "round"
                        ctx.strokeStyle = Qt.alpha(theme.foreground, 0.7)
                        ctx.stroke()
                    }
                    Connections { target: theme; function onChanged() { chevron.requestPaint() } }
                }
            }

            Pressable {
                id: press
                name: fold.title
                description: fold.summary
                checkable: true
                checked: fold.expanded
                onActivated: fold.toggled(!fold.expanded)
            }
        }

        Item {
            id: bodyClip
            anchors.top: header.bottom
            width: parent.width
            height: fold.expanded ? body.implicitHeight + window.cardPadding : 0
            clip: true
            opacity: fold.expanded ? 1 : 0
            visible: height > 0
            Behavior on height { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: window.fade(Ix.short); easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: body
                x: window.cardPadding
                width: parent.width - window.cardPadding * 2
                spacing: window.cardSpacing
            }
        }
    }
}
