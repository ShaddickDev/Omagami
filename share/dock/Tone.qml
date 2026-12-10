pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// The colours Omagami's own shell parts draw with: the bar, the dock and
// Spotlight. They are the shell's colours (Commons.Color), unless wallpaper
// colours are on for Omagami only. Then the palette Omagami made from the
// wallpaper replaces the theme's hues, and the theme's shell.toml still
// decides how see-through each surface is.
//
// Edit this file only in share/shell-plugin: bin/sync-copies copies it to
// the other plugins.
QtObject {
  id: root

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omagami"
  readonly property string palettePath: stateDir + "/wallpaper-colors.toml"

  property var wall: null
  readonly property bool active: wall !== null
  readonly property var shellColor: Commons.Color

  function hue(value, alphaFrom) {
    return Qt.rgba(value.r, value.g, value.b, alphaFrom.a)
  }

  function parse(raw) {
    var named = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^\s*([A-Za-z0-9_]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?/)
      if (m) named[m[1]] = m[2]
    }
    if (!named.background || !named.foreground || !named.accent) return null
    return {
      background: named.background,
      foreground: named.foreground,
      accent: named.accent,
      urgent: named.color1 || named.red || shellColor.urgent
    }
  }

  // The folder is watched, not the file: the file comes and goes as the
  // setting changes, and a missing file can't be watched.
  property FileView folder: FileView {
    path: root.stateDir
    watchChanges: true
    printErrors: false
    onFileChanged: paletteFile.reload()
  }
  property FileView paletteFile: FileView {
    path: root.palettePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.wall = root.parse(text())
    onLoadFailed: root.wall = null
  }

  readonly property color background: active ? wall.background : shellColor.background
  readonly property color foreground: active ? wall.foreground : shellColor.foreground
  readonly property color accent: active ? wall.accent : shellColor.accent
  readonly property color urgent: active ? wall.urgent : shellColor.urgent

  readonly property QtObject bar: QtObject {
    readonly property color background: root.active ? root.hue(root.background, root.shellColor.bar.background) : root.shellColor.bar.background
    readonly property color text: root.active ? root.foreground : root.shellColor.bar.text
    readonly property color active: root.active ? root.urgent : root.shellColor.bar.active
  }
  readonly property QtObject popups: QtObject {
    readonly property color background: root.active ? root.hue(root.background, root.shellColor.popups.background) : root.shellColor.popups.background
    readonly property color text: root.active ? root.foreground : root.shellColor.popups.text
    readonly property color border: root.active ? root.hue(root.accent, root.shellColor.popups.border) : root.shellColor.popups.border
  }
  readonly property QtObject tooltip: QtObject {
    readonly property color background: root.active ? root.hue(root.background, root.shellColor.tooltip.background) : root.shellColor.tooltip.background
    readonly property color text: root.active ? root.foreground : root.shellColor.tooltip.text
    readonly property color border: root.active ? root.hue(root.foreground, root.shellColor.tooltip.border) : root.shellColor.tooltip.border
  }
  readonly property QtObject menu: QtObject {
    readonly property color background: root.active ? root.hue(root.background, root.shellColor.menu.background) : root.shellColor.menu.background
    readonly property color text: root.active ? root.foreground : root.shellColor.menu.text
    readonly property color border: root.active ? root.hue(root.foreground, root.shellColor.menu.border) : root.shellColor.menu.border
    readonly property color scrim: root.active ? root.hue(root.background, root.shellColor.menu.scrim) : root.shellColor.menu.scrim
    readonly property color selectedBackground: root.active ? root.hue(root.foreground, root.shellColor.menu.selectedBackground) : root.shellColor.menu.selectedBackground
    readonly property color selectedText: root.active ? root.accent : root.shellColor.menu.selectedText
  }
}
