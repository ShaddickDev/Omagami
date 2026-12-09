import QtQuick
import Quickshell
import Quickshell.Io

// The Omagami Island, as its own shell service: one Island per display,
// whatever bar is in use. Its settings are ~/.config/omagami/island.json
// { enabled, position, offset }, written by the Omagami app and by
// dragging the island itself.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  readonly property string settingsPath: configHome + "/omagami/island.json"

  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  readonly property var settings: {
    try {
      var parsed = JSON.parse(String(settingsFile.text() || ""))
      return parsed && typeof parsed === "object" ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }
  readonly property bool sessionLocked: !!(shell && shell.sessionLocked)

  // Writes a new place for the island (after a drag), keeping the rest.
  function place(position, offset) {
    var next = {}
    for (var k in settings) next[k] = settings[k]
    next.enabled = true
    next.position = position
    next.offset = offset
    settingsFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  Variants {
    model: root.settings.enabled === true && !root.sessionLocked ? Quickshell.screens : []
    delegate: Component {
      Island {
        required property var modelData
        targetScreen: modelData
        islandConfig: root.settings
        onPlaced: function(position, offset) { root.place(position, offset) }
      }
    }
  }
}
