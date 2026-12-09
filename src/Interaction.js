.pragma library
// Omagami interaction language: the only place motion timings, state layers,
// focus and target sizes are defined. See docs/interaction-language-plan.md.
// Components read these as Ix.<token>, never as raw numbers.

// Motion scale (ms). Pass through window.motion()/hud.motion() so the
// animations setting can turn them off.
var instant = 0
var micro = 90      // hover/press colour, border, press scale
var short = 150     // toggles, chips, selection moving, tooltips
var medium = 240    // cards, page change, popup enter, canvas pans
var long = 360      // panel fold-out; the most any UI motion takes
var busyLoop = 1100 // one sweep of an unknown-length progress bar (only under Full)
var lightFade = 1200 // the mark changing light with the Prism wallpaper: ambient, in step with its fade

// Exits run faster than entrances, so dismissing never feels sluggish.
// Under Reduced motion, fold and crease become a plain fade this long.
var reducedFade = 90

var exitFactor = 0.7
function exit(ms) { return Math.round(ms * exitFactor) }

// Easing roles. QML Easing enums aren't reachable from a library script,
// so these are spelled out at each use site:
//   enter -> Easing.OutCubic   things arriving
//   exit  -> Easing.InCubic    things leaving
//   move  -> Easing.InOutCubic things travelling on screen
//   fold  -> Easing.OutBack, overshoot below; the signature unfold only
var foldOvershoot = 0.6
var foldFrom = 0.955   // scale a folded surface starts from

// State layers: alpha of theme.foreground added over a surface's base fill.
var hover = 0.05
var pressed = 0.10
var selected = 0.18       // accent alpha for a selected/active item
var disabledContent = 0.38
var disabledFill = 0.035
var disabledOpacity = 0.45 // whole-control fade for composite controls
var pressScale = 0.98

// Focus ring: drawn outside the control, keyboard focus only.
var ringWidth = 2
var ringOffset = 2

// Smallest pointer target (WCAG 2.5.8); grow the hit area, not the visuals.
var minTarget = 24

// Tooltips wait this long on hover, and never hold the only copy of anything.
var tooltipDelay = 500

// How long an undo offer stays up.
var undoMs = 6000

// How long a risky change waits for Keep before it reverts by itself.
var safeApplyMs = 12000

function luminance(c) {
    function lin(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
}

function contrast(a, b) {
    var l1 = luminance(a), l2 = luminance(b)
    return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
}

// The ring is the accent text colour unless the theme makes it too faint
// against the background (WCAG 1.4.11 asks for 3:1), then the foreground.
function ringColor(accentText, foreground, background) {
    return contrast(accentText, background) >= 3 ? accentText : foreground
}
