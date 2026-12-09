.pragma library
// Prism, the Omagami mark: its own iridescent opal, or under the Omagami Prism
// theme the wallpaper's glass. The live wallpaper writes the light it is
// showing (dark-side, studio, aurora, ember or neon) to
// ~/.local/state/omagami/mark-light, after rendering the mark in every light
// to ~/.local/state/omagami/mark/ (GlassMark.qml shows those); the file is
// gone under any other theme. The app, the bar plugin and the tray widget
// each ship a copy; the tests keep them identical.

// The opal: eight [hue°, saturation, lightness] stops, the last equal to the
// first so the slow color drift wraps without a seam.
var iridescent = [
    [174, 0.86, 0.72], // mint aqua
    [198, 0.90, 0.70], // ice cyan
    [228, 0.86, 0.68], // periwinkle sapphire
    [268, 0.84, 0.70], // opal violet
    [318, 0.86, 0.72], // iridescent rose
    [350, 0.84, 0.76], // pearl blush
    [38,  0.86, 0.74], // champagne gold
    [174, 0.86, 0.72]
]

var lights = ["dark-side", "studio", "aurora", "ember", "neon"]

// The light named in the mark-light file's text, or "" for none.
function lightName(text) {
    var name = String(text || "").trim().toLowerCase()
    return lights.indexOf(name) >= 0 ? name : ""
}

// How much of the opal shows while the mark fades from one light to another
// (mix 0..1); the glass layers take the rest.
function opalShare(from, to, mix) {
    return (from === "" ? 1 - mix : 0) + (to === "" ? mix : 0)
}
