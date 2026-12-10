import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../Interaction.js" as Ix
import "../components"

// Where Omagami opens: the desktop as it is now (the wallpaper, the time,
// the theme), and one card per part of Omagami saying how it is set, each
// a way in.
Flickable {
    id: home
    objectName: "homePage"
    clip: true
    contentWidth: width
    contentHeight: homeCol.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    property date now: new Date()
    Timer {
        interval: 15000
        running: home.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: home.now = new Date()
    }

    readonly property var activeTheme: {
        for (const t of backend.themes)
            if (t.active || t.slug === backend.currentTheme) return t
        return null
    }
    readonly property var activeWallpaper: {
        for (const b of backend.currentThemeBackgrounds)
            if (b.active && !b.isVideo) return b
        for (const b of backend.currentThemeBackgrounds)
            if (!b.isVideo) return b
        return null
    }
    readonly property string heroSource: activeWallpaper
        ? (activeWallpaper.fileUrl || ("file://" + activeWallpaper.path))
        : (activeTheme && activeTheme.previewPath ? (activeTheme.previewUrl || ("file://" + activeTheme.previewPath)) : "")
    readonly property string greeting: {
        const h = now.getHours()
        return h < 5 ? qsTr("Good night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening")
    }

    // A group of cards on Home.
    component HomeHeading: RelayLabel {
        Layout.topMargin: 6
        font.pixelSize: 12
        font.weight: Font.DemiBold
        color: window.subtleForeground
    }

    // One part of Omagami: what it is, how it is set, and a way in.
    component HomeCard: Rectangle {
        id: hc
        property string title: ""
        property string value: ""
        property string detail: ""
        property string glyph: ""
        signal opened()
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 84
        radius: window.cardRadius
        color: Qt.alpha(theme.foreground, 0.04 + hcPress.stateLayer)
        border.width: 1
        border.color: hcPress.hovered ? Qt.alpha(theme.accentText, 0.45) : window.cardBorder
        scale: hcPress.pressed ? Ix.pressScale : 1
        Behavior on border.color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12
            // Kept when empty, so every card's words start in line.
            SpecimenGlyph {
                opacity: hc.glyph.length > 0 ? 1 : 0
                Layout.preferredWidth: 40
                Layout.preferredHeight: 30
                kind: hc.glyph
                chosen: hcPress.hovered
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                RelayLabel {
                    text: hc.title
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: window.subtleForeground
                }
                RelayLabel {
                    Layout.fillWidth: true
                    text: hc.value
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                RelayLabel {
                    Layout.fillWidth: true
                    visible: hc.detail.length > 0
                    text: hc.detail
                    font.pixelSize: 11
                    color: window.subtleForeground
                    elide: Text.ElideRight
                }
            }
        }
        Pressable {
            id: hcPress
            name: hc.title
            description: hc.value
            group: "homeCards"
            onActivated: hc.opened()
        }
    }

    ColumnLayout {
        id: homeCol
        width: parent.width
        spacing: window.cardSpacing

        // The hero: the desktop's own wallpaper, with the time over it.
        Rectangle {
            id: hero
            Layout.fillWidth: true
            implicitHeight: window.isCompact ? 180 : 220
            radius: window.cardRadius
            color: Qt.alpha(theme.foreground, 0.05)
            border.width: 1
            border.color: window.cardBorder
            clip: true

            Image {
                id: heroImage
                anchors.fill: parent
                anchors.margins: 1
                source: home.heroSource
                sourceSize: Qt.size(960, 440)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: window.fade(Ix.medium); easing.type: Easing.OutCubic } }
            }
            // Keeps the words readable on any wallpaper.
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.alpha(theme.background, 0.86) }
                    GradientStop { position: 0.55; color: Qt.alpha(theme.background, 0.35) }
                    GradientStop { position: 1.0; color: Qt.alpha(theme.background, 0.0) }
                }
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 20
                spacing: 0
                RelayLabel {
                    text: home.greeting
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: Qt.alpha(theme.foreground, 0.8)
                }
                RelayLabel {
                    text: home.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                    font.pixelSize: 48
                    font.weight: Font.DemiBold
                }
                RelayLabel {
                    text: home.now.toLocaleDateString(Qt.locale(), "dddd d MMMM")
                    font.pixelSize: 13
                    color: Qt.alpha(theme.foreground, 0.8)
                }
                RowLayout {
                    Layout.topMargin: 14
                    spacing: 8
                    ActionButton {
                        objectName: "homeNextWallpaper"
                        visible: backend.currentThemeBackgrounds.length > 1
                        text: qsTr("Next wallpaper")
                        onClicked: backend.nextBackground()
                    }
                    ActionButton {
                        objectName: "homeChangeTheme"
                        text: qsTr("Change theme")
                        onClicked: window.openSection("themes", "installed")
                    }
                }
            }
        }

        // Every page and section of Omagami, so Home needs no rail.
        HomeHeading { text: qsTr("Desktop") }
        GridLayout {
            Layout.fillWidth: true
            columns: window.isCompact ? 2 : 3
            columnSpacing: window.cardSpacing
            rowSpacing: window.cardSpacing

            HomeCard {
                objectName: "homeSpaces"
                title: qsTr("Spaces")
                value: qsTr("%n frames", "", backend.totalFrameCount)
                detail: qsTr("%n spaces", "", backend.workspaces.length)
                onOpened: window.showWorkspaces()
            }
            HomeCard {
                objectName: "homeDisplays"
                title: qsTr("Displays")
                glyph: "monitor"
                value: qsTr("%n displays", "", backend.monitors.length)
                detail: backend.monitors.map(m => m.name).join(" · ")
                onOpened: window.showDisplays()
            }
            HomeCard {
                objectName: "homeTheme"
                title: qsTr("Theme")
                value: home.activeTheme ? home.activeTheme.name : qsTr("None")
                detail: qsTr("%n themes", "", backend.themes.length)
                onOpened: window.openSection("themes", "installed")
            }
            HomeCard {
                objectName: "homeDiscover"
                title: qsTr("Discover")
                value: qsTr("New themes")
                detail: "omarchytheme.com"
                onOpened: window.openSection("themes", "discover")
            }
            HomeCard {
                objectName: "homeWallpapers"
                title: qsTr("Wallpapers")
                value: qsTr("%n wallpapers", "", backend.currentThemeBackgrounds.length)
                detail: "wallhaven.cc"
                onOpened: window.openSection("themes", "wallhaven")
            }
            HomeCard {
                objectName: "homeBar"
                title: qsTr("Bar")
                glyph: backend.activeBarId !== "omagami.bar" ? "bar-default"
                    : backend.barVariant === "island" ? "bar-island" : "style-pill"
                value: backend.activeBarId !== "omagami.bar" ? qsTr("Default")
                    : backend.barVariant === "island" ? qsTr("Island") : qsTr("Pill")
                detail: backend.activeBarId === "omagami.bar" ? qsTr("Omagami") : ""
                onOpened: window.openSection("themes", "bar")
            }
            HomeCard {
                objectName: "homeDock"
                title: qsTr("Dock")
                glyph: "edge-" + (backend.dock.position || "bottom")
                value: ({ always: qsTr("Always"), "first-app": qsTr("Until a window opens"),
                          hidden: qsTr("At the screen edge"), off: qsTr("Off") })[backend.dock.visibility || "first-app"]
                detail: backend.dock.synced === false ? qsTr("Set per display") : ""
                onOpened: window.openSection("themes", "dock")
            }
        }

        HomeHeading { text: qsTr("Settings") }
        GridLayout {
            Layout.fillWidth: true
            columns: window.isCompact ? 2 : 4
            columnSpacing: window.cardSpacing
            rowSpacing: window.cardSpacing

            HomeCard {
                objectName: "homeShortcuts"
                title: qsTr("Shortcuts")
                value: backend.shortcut.length > 0 ? backend.shortcut : qsTr("None")
                detail: backend.spotlightShortcut.length > 0 ? qsTr("Spotlight: %1").arg(backend.spotlightShortcut) : qsTr("Opens the frame switcher")
                onOpened: window.openSection("settings", "shortcuts")
            }
            HomeCard {
                objectName: "homeGlass"
                title: qsTr("Appearance")
                glyph: "surface-blur"
                value: backend.glass ? qsTr("Glass on") : qsTr("Glass off")
                detail: qsTr("Glass, corners and motion")
                onOpened: window.openSection("settings", "appearance")
            }
            HomeCard {
                objectName: "homeBehavior"
                title: qsTr("Behavior")
                value: backend.edgeTileOnDrag ? qsTr("Edge tiling on") : qsTr("Edge tiling off")
                detail: qsTr("Search, hints and snapping")
                onOpened: window.openSection("settings", "behavior")
            }
            HomeCard {
                objectName: "homeAdvanced"
                title: qsTr("Advanced")
                value: backend.enabled ? qsTr("Omagami on") : qsTr("Switched off")
                detail: qsTr("Switch off, reset or remove")
                onOpened: window.openSection("settings", "advanced")
            }
        }
    }
}
