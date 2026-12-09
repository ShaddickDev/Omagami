import QtQuick
import QtQuick.Window

// Prism as the wallpaper draws it: clear glass in one of its five lights. The
// wallpaper renders a turntable sheet per light (omagami --mark-render, see
// prismwallpaper.h); this shows the frame for the mark's turn. The app, the
// bar plugin and the tray widget each ship a copy; the tests keep them identical.
Item {
    id: glass

    property string light: ""   // dark-side, studio, aurora, ember or neon; "" shows nothing
    property string sheets: ""  // the sheets' directory
    property real turn: 0       // radians; one full turn runs through every frame

    readonly property int frames: 720  // kMarkFrames: half a degree each, smooth at the idle turn
    readonly property int columns: 36  // kMarkColumns
    readonly property int frame: {
        const t = ((turn % (2 * Math.PI)) + 2 * Math.PI) % (2 * Math.PI)
        return Math.floor(t / (2 * Math.PI) * frames) % frames
    }

    visible: light !== "" && opacity > 0
    clip: true

    // Decoded straight to the pixels it covers, so each frame is one clean
    // downscale of the render rather than a mipmapped blur
    readonly property int framePx: Math.max(1, Math.round(Math.min(width, height) * Screen.devicePixelRatio))
    readonly property real frameSize: framePx / Screen.devicePixelRatio
    readonly property int rows: Math.ceil(frames / columns)

    Image {
        source: glass.light !== "" && glass.sheets !== "" ? "file://" + glass.sheets + "/" + glass.light + ".png" : ""
        sourceSize: Qt.size(glass.framePx * glass.columns, glass.framePx * glass.rows)
        width: glass.frameSize * glass.columns
        height: glass.frameSize * glass.rows
        x: (glass.width - glass.frameSize) / 2 - (glass.frame % glass.columns) * glass.frameSize
        y: (glass.height - glass.frameSize) / 2 - Math.floor(glass.frame / glass.columns) * glass.frameSize
        smooth: true
        cache: false
    }
}
