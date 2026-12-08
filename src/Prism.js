.pragma library

// The Omagami mark: a diamond of dark glass. Light comes in on the left,
// splits at the heart of the stone, and leaves as a spectrum fanning over the
// right-hand pavilion, while the facets turn beneath it.
//
// It reflects the wallpaper and nothing else. The app takes these colors from
// the current background (Theme::markColors in src/theme.cpp) and writes them
// to ~/.local/state/omagami/mark-colors.toml for the bar:
//
//   omagami_glass      the wallpaper's darkest tone, the diamond's body
//   omagami_beam       its brightest light, which enters the stone and
//                      draws its contour, creases, sheen and glints
//   omagami_spectrum_n its strongest hues, warm to cool, which the light
//                      leaves as (its greys, for a wallpaper without color)
//
// The defaults below stand in until a wallpaper has been read, and are what
// share/omagami.svg shows (from bin/render-logo).
//
// Only the coloring lives here. The geometry and every animation state (the
// idle turn, the faster turn while open, the fold spin and flash, and the
// still frame when motion is off) stay with the callers, so the prism works in
// each of them. This file is copied unchanged into share/shell-plugin and
// share/shell-widget; keep the copies identical.

function _rgb(value) {
    if (value === undefined || value === null)
        return null
    if (typeof value === "string") {
        const m = /^#?([0-9a-fA-F]{6})$/.exec(value.trim())
        if (!m)
            return null
        const n = parseInt(m[1], 16)
        return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255]
    }
    if (value.r !== undefined && value.g !== undefined && value.b !== undefined)
        return [Number(value.r), Number(value.g), Number(value.b)]
    return null
}

// The omagami_* colors of a colors.toml, as strings keyed by name.
function parseToml(text) {
    const out = {}
    const lines = String(text || "").split("\n")
    const rx = /^\s*(omagami_[a-z0-9_]+)\s*=\s*["']?(#[0-9a-fA-F]{6})["']?\s*(#.*)?$/
    for (let i = 0; i < lines.length; ++i) {
        const m = rx.exec(lines[i])
        if (m)
            out[m[1]] = m[2]
    }
    return out
}

const defaults = {
    glass: "#0a0a10",
    beam: "#f6f6f8",
    spectrum: ["#e8455a", "#f08a3c", "#f2d14b", "#5fd68a", "#5b8ff0", "#a36cf0"]
}

// The mark's palette: the defaults, with whatever a theme retunes from a map
// of colors (QColor values from the app's Theme, or hex strings from parseToml).
function palette(colors) {
    const c = colors || {}
    let spectrum = []
    for (let i = 1; i <= 9; ++i) {
        const band = _rgb(c["omagami_spectrum_" + i])
        if (!band)
            break
        spectrum.push(band)
    }
    if (spectrum.length === 0)
        spectrum = defaults.spectrum.map(_rgb)
    else if (spectrum.length === 1)
        spectrum.push(spectrum[0])
    return {
        glass: _rgb(c["omagami_glass"]) || _rgb(defaults.glass),
        beam: _rgb(c["omagami_beam"]) || _rgb(defaults.beam),
        spectrum: spectrum
    }
}

function _clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
function _mix(a, b, t) { return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t] }
function _rgba(c, alpha) { return Qt.rgba(_clamp(c[0], 0, 1), _clamp(c[1], 0, 1), _clamp(c[2], 0, 1), alpha) }

// The spectrum at t, wrapping, so a drifting t runs red to violet and back
// around without a seam.
function _band(p, t) {
    const s = p.spectrum
    const u = ((t % 1.0) + 1.0) % 1.0 * s.length
    const i = Math.floor(u) % s.length
    return _mix(s[i], s[(i + 1) % s.length], u - Math.floor(u))
}

// The light itself, for the contour, creases, sheen and glints.
function light(p, alpha) {
    return _rgba(p.beam, alpha)
}

// The light's color at t, for the glow and the sheen: a spectrum band, lifted
// toward the beam by a positive shift and sunk toward the glass by a negative one.
function spectrum(p, t, lightShift, alpha) {
    const c = _band(p, t)
    const shift = lightShift || 0
    const toned = shift >= 0 ? _mix(c, p.beam, _clamp(shift * 1.4, 0, 0.8)) : _mix(c, p.glass, _clamp(-shift * 1.6, 0, 0.8))
    return _rgba(toned, alpha)
}

// One facet's color. Glass, lit by how squarely the facet faces the light;
// facets on the exit side (u toward +1) and deeper in the pavilion take on
// more of the spectrum, so the turning stone carries the bands across.
function facet(p, t, lit, depth, u, flash, alpha) {
    const exit = _clamp((u + 0.25) / 1.25, 0, 1)
    const disperse = _clamp(exit * exit * 0.58 + depth * 0.22 + flash * 0.10, 0, 0.78)
    const sheen = _clamp(0.03 + lit * lit * 0.13 + flash * 0.07, 0, 0.30)
    const body = _mix(p.glass, p.beam, sheen)
    const band = _mix(_band(p, t), p.glass, _clamp(0.42 - lit * 0.30, 0.1, 0.42))
    return _rgba(_mix(body, band, disperse), alpha)
}

// The light itself, fixed in screen space while the facets turn beneath it:
// a white beam enters on the left (from x = edge, which may lie outside the
// stone), meets the heart of the stone, and leaves as a fan of bands over the
// right-hand pavilion. Draw it inside the stone's clip; the part before the
// stone's left contour is drawn by beamIn() outside the clip.
//   g: { cx, crownY, girdleY, culetY, girdleHalfW }
//   phase: the continuous turn (rotPhase), for a slow breathing of the fan
function fan(ctx, p, g, phase, flash, active) {
    const hx = g.cx - g.girdleHalfW * 0.12
    const hy = g.girdleY + (g.culetY - g.girdleY) * 0.12
    const ex = g.cx - g.girdleHalfW
    const ey = g.girdleY - (g.girdleY - g.crownY) * 0.28
    const glow = (active ? 0.12 : 0.0) + flash * 0.30
    const breathe = Math.sin(phase * 3.0) * 0.04

    ctx.save()
    ctx.globalCompositeOperation = "lighter"

    // The beam through the stone
    ctx.strokeStyle = _rgba(p.beam, _clamp(0.62 + glow, 0, 1))
    ctx.lineWidth = (g.girdleHalfW / 13.8) * (1.15 + flash * 0.5)
    ctx.beginPath()
    ctx.moveTo(ex - 1, ey)
    ctx.lineTo(hx, hy)
    ctx.stroke()

    // The fan, from the heart down the right-hand pavilion
    const n = p.spectrum.length
    const rx = g.cx + g.girdleHalfW
    const top = 0.10 + breathe, bottom = 0.78 - breathe
    for (let i = 0; i < n; ++i) {
        const f0 = top + (bottom - top) * (i / n)
        const f1 = top + (bottom - top) * ((i + 1) / n)
        // Points on the right contour, from the girdle (0) to the culet (1)
        const x0 = rx + (g.cx - rx) * f0, y0 = g.girdleY + (g.culetY - g.girdleY) * f0
        const x1 = rx + (g.cx - rx) * f1, y1 = g.girdleY + (g.culetY - g.girdleY) * f1
        const grad = ctx.createLinearGradient(hx, hy, (x0 + x1) * 0.5, (y0 + y1) * 0.5)
        grad.addColorStop(0.0, _rgba(p.spectrum[i], 0.0))
        grad.addColorStop(0.25, _rgba(p.spectrum[i], _clamp(0.40 + glow * 0.7, 0, 1)))
        grad.addColorStop(1.0, _rgba(p.spectrum[i], _clamp(0.90 + glow, 0, 1)))
        ctx.fillStyle = grad
        ctx.beginPath()
        ctx.moveTo(hx, hy)
        ctx.lineTo(x0 + 2, y0 - 0.5)
        ctx.lineTo(x1 + 2, y1 - 0.5)
        ctx.closePath()
        ctx.fill()
    }
    ctx.restore()
}

// The beam before it reaches the stone, from x = edge to the left contour.
function beamIn(ctx, p, g, edge, flash, active) {
    const ex = g.cx - g.girdleHalfW
    const ey = g.girdleY - (g.girdleY - g.crownY) * 0.28
    if (edge >= ex - 0.2)
        return
    const glow = (active ? 0.12 : 0.0) + flash * 0.30
    const grad = ctx.createLinearGradient(edge, ey, ex, ey)
    grad.addColorStop(0.0, _rgba(p.beam, 0.0))
    grad.addColorStop(1.0, _rgba(p.beam, _clamp(0.85 + glow, 0, 1)))
    ctx.save()
    ctx.strokeStyle = grad
    ctx.lineWidth = (g.girdleHalfW / 13.8) * (1.15 + flash * 0.5)
    ctx.lineCap = "round"
    ctx.beginPath()
    ctx.moveTo(edge, ey + (ex - edge) * 0.12)
    ctx.lineTo(ex, ey)
    ctx.stroke()
    ctx.restore()
}
