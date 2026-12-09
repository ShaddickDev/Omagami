import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import "Interaction.js" as Ix

// The Omagami Island: its own surface, apart from the bar. It hangs from a
// screen edge as a notch, square into the frame with concave shoulders.
// Folded it shows the time and what is playing; pointing at it unfolds it
// into its own card (the time and date, and the player with its controls).
// Drag it anywhere: it lands on the nearest edge, where it was let go
// along that edge (close to the middle snaps to the middle).
// Settings come from Service.qml (~/.config/omagami/island.json).
Item {
  id: root

  property var targetScreen: null
  property var islandConfig: ({})
  // Let go after a drag: where it should now live.
  signal placed(string position, real offset)

  readonly property string position: {
    var p = String(islandConfig && islandConfig.position || "top")
    return ["top", "bottom", "left", "right"].indexOf(p) !== -1 ? p : "top"
  }
  readonly property real offset: {
    var o = Number(islandConfig && islandConfig.offset)
    return isFinite(o) ? Math.max(0, Math.min(1, o)) : 0.5
  }
  readonly property bool vertical: position === "left" || position === "right"
  readonly property string fontFamily: Style.font.family
  readonly property color ink: Commons.Color.bar.text
  readonly property color fill: Commons.Color.bar.background
  readonly property color accent: Commons.Color.accent

  // ---- what it shows --------------------------------------------------
  SystemClock { id: clock; precision: SystemClock.Minutes }

  readonly property var player: {
    var list = Mpris.players ? Mpris.players.values : []
    var paused = null
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      if (!p || !(p.trackTitle || p.trackArtist)) continue
      if (p.isPlaying) return p
      if (!paused) paused = p
    }
    return paused
  }
  readonly property bool playing: !!player && player.isPlaying
  readonly property string artUrl: player && player.trackArtUrl ? String(player.trackArtUrl) : ""

  // ---- open / closed ----------------------------------------------------
  property bool pointed: false
  property bool dragging: false
  readonly property bool open: pointed && !dragging
  function pointer(inside) {
    if (inside) { leaveTimer.stop(); if (!pointed) dwellTimer.restart() }
    else { dwellTimer.stop(); if (pointed) leaveTimer.restart() }
  }
  // A short dwell, so passing over it never unfolds it; a grace on
  // leaving, so it never snaps shut under a pointer that slipped off.
  Timer { id: dwellTimer; interval: 90; onTriggered: root.pointed = true }
  Timer { id: leaveTimer; interval: 420; onTriggered: root.pointed = false }

  // 0 = folded, 1 = unfolded.
  property real t: open ? 1 : 0
  Behavior on t {
    NumberAnimation {
      duration: root.t < 0.5 ? Style.duration(Ix.medium) : Style.duration(Ix.short)
      easing.type: Easing.OutCubic
    }
  }

  // ---- sizes ------------------------------------------------------------
  readonly property int thick: Math.max(26, Style.bar.sizeHorizontal)
  readonly property int art: Math.round(thick * 0.62)
  readonly property int shoulder: Math.min(Style.space(10), Math.round(thick / 2))
  readonly property int pad: Style.space(14)
  readonly property int cardWidth: 380
  readonly property int cardHeight: Math.ceil(cardContent.implicitHeight + pad * 2)
  // Folded: along the edge, from what it holds.
  readonly property int foldAlong: Math.ceil((vertical ? foldContent.implicitHeight : foldContent.implicitWidth) + Style.space(12) * 2)
  readonly property int openAlong: vertical ? cardHeight : cardWidth
  readonly property int openAcross: vertical ? cardWidth : cardHeight
  readonly property real along: foldAlong + (openAlong - foldAlong) * t
  readonly property real across: thick + (openAcross - thick) * t
  // The surface is as thick as the card can get; the rest is click-through.
  readonly property int surfaceThickness: (vertical ? cardWidth : 220) + 2

  // ---- the surface ----------------------------------------------------
  PanelWindow {
    id: win
    screen: root.targetScreen
    visible: !!root.targetScreen
    color: "transparent"
    WlrLayershell.namespace: "omagami-island"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Keeps clear of the bar's reserved space, reserves none of its own.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0

    anchors {
      top: root.position !== "bottom"
      bottom: root.position !== "top"
      left: root.position !== "right"
      right: root.position !== "left"
    }
    implicitWidth: root.vertical ? root.surfaceThickness : (root.targetScreen ? root.targetScreen.width : 0)
    implicitHeight: root.vertical ? (root.targetScreen ? root.targetScreen.height : 0) : root.surfaceThickness

    readonly property real length: root.vertical ? height : width
    // Where its middle sits along the edge, kept on screen even when open.
    readonly property real centre: {
      var half = Math.max(root.foldAlong, root.openAlong) / 2 + root.shoulder + Style.space(6)
      return Math.max(half, Math.min(length - half, length * root.offset))
    }

    mask: Region { item: island }

    Rectangle {
      id: island
      readonly property real r: root.thick / 2 + (22 - root.thick / 2) * root.t
      width: root.vertical ? root.across : root.along
      height: root.vertical ? root.along : root.across
      x: root.vertical
        ? (root.position === "left" ? 0 : win.width - width)
        : Math.round(win.centre - width / 2)
      y: root.vertical
        ? Math.round(win.centre - height / 2)
        : (root.position === "top" ? 0 : win.height - height)
      color: root.fill
      opacity: root.dragging ? 0.35 : 1
      Behavior on opacity { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
      // Square where it meets the edge.
      topLeftRadius: root.position === "top" || root.position === "left" ? 0 : r
      topRightRadius: root.position === "top" || root.position === "right" ? 0 : r
      bottomLeftRadius: root.position === "bottom" || root.position === "left" ? 0 : r
      bottomRightRadius: root.position === "bottom" || root.position === "right" ? 0 : r
      clip: true

      HoverHandler { onHoveredChanged: root.pointer(hovered) }

      // Drag it anywhere; it lands on the nearest edge.
      MouseArea {
        id: dragArea
        anchors.fill: parent
        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
        property point pressAt
        onPressed: function(m) { pressAt = Qt.point(m.x, m.y) }
        onPositionChanged: function(m) {
          if (!(m.buttons & Qt.LeftButton)) return
          if (!root.dragging && Math.hypot(m.x - pressAt.x, m.y - pressAt.y) < Style.space(10)) return
          root.dragging = true
          var p = dragArea.mapToItem(null, m.x, m.y)
          root.dragTo(p.x + win.originX, p.y + win.originY)
        }
        onReleased: if (root.dragging) root.drop()
        onCanceled: root.dragging = false
        onClicked: if (!root.dragging) root.pointed = !root.pointed
      }

      // ---- folded: the time, and what is playing ----
      GridLayout {
        id: foldContent
        anchors.centerIn: parent
        opacity: Math.max(0, 1 - root.t * 2.2)
        visible: opacity > 0.01
        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rowSpacing: Style.space(6)
        columnSpacing: Style.space(8)

        Cover {
          visible: !!root.player
          size: root.art
          Layout.alignment: Qt.AlignCenter
        }
        Text {
          Layout.alignment: Qt.AlignCenter
          text: Qt.formatDateTime(clock.date, root.vertical ? "HH\nmm" : "HH:mm")
          horizontalAlignment: Text.AlignHCenter
          lineHeight: 0.9
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          color: root.ink
        }
        Level {
          visible: root.playing
          Layout.alignment: Qt.AlignCenter
          size: root.art
          turned: root.vertical
          moving: visible && foldContent.visible
        }
      }

      // ---- unfolded: its own card ----
      ColumnLayout {
        id: cardContent
        width: root.cardWidth - root.pad * 2
        x: Math.round((parent.width - width) / 2)
        y: root.position === "bottom" ? parent.height - height - root.pad
          : (root.position === "top" ? root.pad : Math.round((parent.height - height) / 2))
        spacing: Style.space(12)
        opacity: Math.max(0, root.t * 2.2 - 1.2)
        visible: opacity > 0.01
        enabled: root.t > 0.8

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(10)
          Text {
            text: Qt.formatDateTime(clock.date, "HH:mm")
            font.family: root.fontFamily
            font.pixelSize: 30
            font.weight: Font.DemiBold
            color: root.ink
          }
          Item { Layout.fillWidth: true }
          ColumnLayout {
            spacing: 0
            Text {
              Layout.alignment: Qt.AlignRight
              text: Qt.formatDateTime(clock.date, "dddd")
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Medium
              color: root.ink
            }
            Text {
              Layout.alignment: Qt.AlignRight
              text: Qt.formatDateTime(clock.date, "d MMMM")
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: Util.alpha(root.ink, 0.62)
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          visible: !!root.player
          spacing: Style.space(12)

          Cover { size: 56; radiusRatio: 0.18 }

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(3)
            Text {
              Layout.fillWidth: true
              text: root.player ? String(root.player.trackTitle || "") : ""
              elide: Text.ElideRight
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.DemiBold
              color: root.ink
            }
            Text {
              Layout.fillWidth: true
              text: root.player ? String(root.player.trackArtist || "") : ""
              elide: Text.ElideRight
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: Util.alpha(root.ink, 0.62)
            }
            // Progress, when the player tells its length.
            Item {
              id: progress
              Layout.fillWidth: true
              Layout.topMargin: Style.space(4)
              implicitHeight: 4
              readonly property real len: root.player && root.player.lengthSupported ? Number(root.player.length) : 0
              readonly property real pos: root.player && root.player.positionSupported ? Number(root.player.position) : 0
              visible: len > 0
              Rectangle { anchors.fill: parent; radius: 2; color: Util.alpha(root.ink, 0.16) }
              Rectangle {
                width: parent.width * Math.max(0, Math.min(1, progress.pos / Math.max(1, progress.len)))
                height: parent.height
                radius: 2
                color: root.accent
              }
              // Mpris only reports position when asked.
              Timer {
                running: root.open && root.playing
                repeat: true
                interval: 1000
                triggeredOnStart: true
                onTriggered: if (root.player) root.player.positionChanged()
              }
            }
          }

          RowLayout {
            spacing: Style.space(2)
            Control { glyph: "󰒮"; label: "Previous"; enabled: !!root.player && root.player.canGoPrevious; onPress: root.player.previous() }
            Control {
              glyph: root.playing ? "󰏤" : "󰐊"
              label: root.playing ? "Pause" : "Play"
              big: true
              enabled: !!root.player && root.player.canTogglePlaying
              onPress: root.player.togglePlaying()
            }
            Control { glyph: "󰒭"; label: "Next"; enabled: !!root.player && root.player.canGoNext; onPress: root.player.next() }
          }
        }
      }
    }

    // The shoulders: concave fillets where it meets its edge, so it reads
    // as hanging from the frame.
    Repeater {
      model: ["start", "end"]
      delegate: Canvas {
        required property string modelData
        readonly property int s: root.shoulder
        readonly property string edge: root.position
        readonly property bool atStart: modelData === "start"
        readonly property color tint: root.fill
        width: s
        height: s
        opacity: island.opacity
        x: edge === "top" || edge === "bottom"
          ? (atStart ? island.x - s : island.x + island.width)
          : (edge === "left" ? island.x : island.x + island.width - s)
        y: edge === "left" || edge === "right"
          ? (atStart ? island.y - s : island.y + island.height)
          : (edge === "top" ? island.y : island.y + island.height - s)
        // The corner that touches both the edge and the island.
        readonly property real cx: edge === "top" || edge === "bottom" ? (atStart ? s : 0) : (edge === "left" ? 0 : s)
        readonly property real cy: edge === "left" || edge === "right" ? (atStart ? s : 0) : (edge === "top" ? 0 : s)
        onTintChanged: requestPaint()
        onCxChanged: requestPaint()
        onCyChanged: requestPaint()
        onSChanged: requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          ctx.fillStyle = tint
          var ex = cx === 0 ? s : 0, ey = cy === 0 ? s : 0
          var alongX = edge === "top" || edge === "bottom"
          var p1x = alongX ? ex : cx, p1y = alongX ? cy : ey
          var p2x = alongX ? cx : ex, p2y = alongX ? ey : cy
          var a0 = Math.atan2(p1y - ey, p1x - ex), a1 = Math.atan2(p2y - ey, p2x - ex)
          var d = a1 - a0
          while (d > Math.PI) d -= 2 * Math.PI
          while (d <= -Math.PI) d += 2 * Math.PI
          ctx.beginPath()
          ctx.moveTo(cx, cy)
          ctx.lineTo(p1x, p1y)
          ctx.arc(ex, ey, s, a0, a1, d < 0)
          ctx.closePath()
          ctx.fill()
        }
      }
    }

    // The window's place on the screen, to turn pointer positions into
    // screen positions while dragging.
    readonly property real originX: root.position === "right" && root.targetScreen ? root.targetScreen.width - width : 0
    readonly property real originY: root.position === "bottom" && root.targetScreen ? root.targetScreen.height - height : 0
  }

  // ---- dragging -------------------------------------------------------
  property real dragX: 0
  property real dragY: 0
  readonly property string dropEdge: {
    if (!targetScreen) return position
    var W = targetScreen.width, H = targetScreen.height
    var d = { top: dragY, bottom: H - dragY, left: dragX, right: W - dragX }
    var best = "top"
    for (var k in d) if (d[k] < d[best]) best = k
    return best
  }
  readonly property real dropOffset: {
    if (!targetScreen) return 0.5
    var o = dropEdge === "top" || dropEdge === "bottom" ? dragX / targetScreen.width : dragY / targetScreen.height
    o = Math.max(0, Math.min(1, o))
    return Math.abs(o - 0.5) < 0.04 ? 0.5 : o
  }
  function dragTo(x, y) { dragX = x; dragY = y }
  function drop() {
    var edge = dropEdge, off = Math.round(dropOffset * 1000) / 1000
    dragging = false
    pointed = false
    placed(edge, off)
  }

  // Where it will land, shown over the whole screen while dragging.
  PanelWindow {
    screen: root.targetScreen
    visible: !!root.targetScreen && root.dragging
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omagami-island-drag"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region {}

    // The landing spot on the nearest edge.
    Rectangle {
      readonly property bool vert: root.dropEdge === "left" || root.dropEdge === "right"
      readonly property real len: root.foldAlong
      width: vert ? root.thick : len
      height: vert ? len : root.thick
      x: vert ? (root.dropEdge === "left" ? 0 : parent.width - width)
        : Math.max(0, Math.min(parent.width - width, parent.width * root.dropOffset - width / 2))
      y: vert ? Math.max(0, Math.min(parent.height - height, parent.height * root.dropOffset - height / 2))
        : (root.dropEdge === "top" ? 0 : parent.height - height)
      radius: root.thick / 2
      color: Util.alpha(root.accent, 0.18)
      border.width: 2
      border.color: Util.alpha(root.accent, 0.85)
      Behavior on x { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
      Behavior on y { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    }
    // The island itself under the pointer.
    Rectangle {
      width: root.vertical ? root.thick : root.foldAlong
      height: root.vertical ? root.foldAlong : root.thick
      x: root.dragX - width / 2
      y: root.dragY - height / 2
      radius: root.thick / 2
      color: root.fill
      opacity: 0.92
      Text {
        anchors.centerIn: parent
        text: Qt.formatDateTime(clock.date, root.vertical ? "HH\nmm" : "HH:mm")
        horizontalAlignment: Text.AlignHCenter
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.weight: Font.DemiBold
        color: root.ink
      }
    }
  }

  // ---- small parts ----------------------------------------------------
  component Cover: ClippingRectangle {
    id: cover
    property int size: 20
    property real radiusRatio: 0.28
    implicitWidth: size
    implicitHeight: size
    radius: Math.round(size * radiusRatio)
    color: Util.alpha(root.ink, 0.14)
    Image {
      id: coverImage
      anchors.fill: parent
      source: root.artUrl
      visible: status === Image.Ready
      fillMode: Image.PreserveAspectCrop
      sourceSize.width: cover.size * 2
      sourceSize.height: cover.size * 2
      asynchronous: true
    }
    Text {
      anchors.centerIn: parent
      visible: coverImage.status !== Image.Ready
      text: "󰝚"
      font.family: root.fontFamily
      font.pixelSize: Math.round(cover.size * 0.55)
      color: root.ink
    }
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: if (root.player && root.player.canTogglePlaying) root.player.togglePlaying()
    }
  }

  // A small level in the accent. Mpris carries no audio, so it is a lively
  // stand-in that rests when motion is off.
  component Level: Item {
    id: level
    property int size: 18
    property bool turned: false
    property bool moving: false
    readonly property real barW: Math.max(2, Math.round(size / 7))
    readonly property real gap: Math.max(1.5, Math.round(barW * 0.7))
    readonly property real run: 4 * barW + 3 * gap
    implicitWidth: turned ? size : run
    implicitHeight: turned ? run : size
    Repeater {
      model: 4
      delegate: Rectangle {
        id: bar
        required property int index
        property real amount: 0.35
        readonly property real len: Math.max(level.barW, level.size * amount)
        radius: level.barW / 2
        color: root.accent
        x: level.turned ? Math.round((level.width - len) / 2) : index * (level.barW + level.gap)
        y: level.turned ? index * (level.barW + level.gap) : Math.round((level.height - len) / 2)
        width: level.turned ? len : level.barW
        height: level.turned ? level.barW : len
        Behavior on amount { NumberAnimation { duration: Style.duration(Ix.short); easing.type: Easing.OutCubic } }
        Timer {
          running: level.moving && Style.duration(Ix.short) > 0
          repeat: true
          interval: 170 + bar.index * 23
          onTriggered: bar.amount = 0.25 + Math.random() * 0.75
          onRunningChanged: if (!running) bar.amount = 0.35
        }
      }
    }
  }

  component Control: Item {
    id: control
    property string glyph: ""
    property string label: ""
    property bool big: false
    signal press()
    implicitWidth: big ? 36 : 30
    implicitHeight: implicitWidth
    opacity: enabled ? 1 : Ix.disabledOpacity
    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: control.big ? root.accent
        : (controlArea.containsMouse ? Util.alpha(root.ink, Ix.selected * 0.6) : "transparent")
      Behavior on color { ColorAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    }
    Text {
      anchors.centerIn: parent
      text: control.glyph
      font.family: root.fontFamily
      font.pixelSize: control.big ? 18 : 16
      color: control.big ? Commons.Color.bar.background : root.ink
    }
    scale: controlArea.pressed ? Ix.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(Ix.micro); easing.type: Easing.OutCubic } }
    MouseArea {
      id: controlArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: control.press()
    }
    Accessible.role: Accessible.Button
    Accessible.name: control.label
    Accessible.onPressAction: control.press()
  }
}
