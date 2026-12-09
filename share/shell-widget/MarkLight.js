.pragma library
// The colors Prism, the Omagami mark, is drawn in. Normally its own
// iridescent opal. Under the Omagami Prism theme the live wallpaper writes the
// light it is showing (dark-side, studio, aurora, ember or neon) to
// ~/.local/state/omagami/mark-light, and the mark takes that light's colors,
// fading over as the wallpaper fades. The file is gone under any other theme.
// The app, the bar plugin and the tray widget each ship a copy; the tests keep
// them identical.

// Each palette: eight [hue°, saturation, lightness] stops, the last equal to
// the first so the slow color drift wraps without a seam.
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

var lights = {
    // The album: the spectrum the beam fans into
    "dark-side": [
        [355, 0.84, 0.62], [24, 0.90, 0.60], [48, 0.92, 0.62], [140, 0.66, 0.58],
        [196, 0.80, 0.60], [222, 0.86, 0.66], [264, 0.80, 0.70], [355, 0.84, 0.62]
    ],
    // White strip boxes and a softbox: silver glass
    "studio": [
        [215, 0.12, 0.88], [210, 0.16, 0.74], [228, 0.10, 0.62], [220, 0.06, 0.92],
        [205, 0.14, 0.70], [232, 0.12, 0.80], [40, 0.12, 0.84], [215, 0.12, 0.88]
    ],
    // Green curtains rising into violet
    "aurora": [
        [150, 0.82, 0.58], [168, 0.80, 0.56], [188, 0.76, 0.60], [228, 0.60, 0.64],
        [266, 0.72, 0.66], [214, 0.66, 0.60], [160, 0.84, 0.62], [150, 0.82, 0.58]
    ],
    // A low sun: embers, orange and gold
    "ember": [
        [12, 0.86, 0.54], [24, 0.92, 0.58], [36, 0.94, 0.62], [46, 0.92, 0.70],
        [28, 0.90, 0.60], [6, 0.80, 0.50], [350, 0.70, 0.48], [12, 0.86, 0.54]
    ],
    // Magenta and cyan tubes
    "neon": [
        [322, 0.92, 0.62], [300, 0.86, 0.64], [262, 0.80, 0.66], [196, 0.94, 0.58],
        [186, 0.96, 0.60], [220, 0.86, 0.64], [334, 0.94, 0.60], [322, 0.92, 0.62]
    ]
}

// The light named in the mark-light file's text, or "" for none.
function lightName(text) {
    var name = String(text || "").trim().toLowerCase()
    return lights.hasOwnProperty(name) ? name : ""
}

function stops(light) {
    return lights.hasOwnProperty(light) ? lights[light] : iridescent
}

// Part way (t, 0..1) from one palette to another, stop by stop; hues take
// the short way round.
function blend(from, to, t) {
    if (t <= 0) return from
    if (t >= 1) return to
    var out = []
    for (var i = 0; i < from.length; ++i) {
        var a = from[i], b = to[i]
        var dh = b[0] - a[0]
        if (dh > 180) dh -= 360
        if (dh < -180) dh += 360
        out.push([((a[0] + dh * t) % 360 + 360) % 360, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t])
    }
    return out
}
