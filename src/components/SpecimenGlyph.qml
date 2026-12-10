import QtQuick
import "../Interaction.js" as Ix

// A miniature of what a choice does, drawn in the theme's own ink: a bar on
// an edge, two displays mirrored, windows tiled. Specimen pickers show one per
// option so the choice reads before its label does.
Canvas {
    id: glyph
    property string kind: ""
    property bool chosen: false
    readonly property color ink: chosen ? theme.accentText : Qt.alpha(theme.foreground, 0.62)
    readonly property color wash: chosen ? Qt.alpha(theme.accent, 0.30) : Qt.alpha(theme.foreground, 0.16)
    readonly property color paper: Qt.alpha(theme.foreground, 0.06)
    implicitWidth: 56
    implicitHeight: 34
    antialiasing: true
    onKindChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Accessible.ignored: true

    function rrect(ctx, x, y, w, h, r) {
        r = Math.max(0, Math.min(r, w / 2, h / 2))
        ctx.beginPath()
        ctx.moveTo(x + r, y)
        ctx.arcTo(x + w, y, x + w, y + h, r)
        ctx.arcTo(x + w, y + h, x, y + h, r)
        ctx.arcTo(x, y + h, x, y, r)
        ctx.arcTo(x, y, x + w, y, r)
        ctx.closePath()
    }
    function screen(ctx, x, y, w, h) {
        rrect(ctx, x, y, w, h, 2.5)
        ctx.fillStyle = paper
        ctx.fill()
        ctx.lineWidth = 1.2
        ctx.strokeStyle = ink
        ctx.stroke()
    }
    function block(ctx, x, y, w, h, r, fill) {
        rrect(ctx, x, y, w, h, r)
        ctx.fillStyle = fill
        ctx.fill()
    }

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        const W = width, H = height
        const k = kind
        // The drawing sits in a 56x34 box, centred.
        const bw = Math.min(W - 2, 54), bh = Math.min(H - 2, 32)
        const x0 = (W - bw) / 2, y0 = (H - bh) / 2
        const t = 4 // bar thickness

        if (k.indexOf("edge-") === 0) {
            screen(ctx, x0, y0, bw, bh)
            const e = k.slice(5)
            if (e === "top") block(ctx, x0 + 2, y0 + 2, bw - 4, t, 1.5, ink)
            else if (e === "bottom") block(ctx, x0 + 2, y0 + bh - t - 2, bw - 4, t, 1.5, ink)
            else if (e === "left") block(ctx, x0 + 2, y0 + 2, t, bh - 4, 1.5, ink)
            else block(ctx, x0 + bw - t - 2, y0 + 2, t, bh - 4, 1.5, ink)
        } else if (k.indexOf("surface-") === 0) {
            // A backdrop with a stripe, then the bar over it.
            screen(ctx, x0, y0, bw, bh)
            for (let i = 0; i < 5; ++i)
                block(ctx, x0 + 4 + i * 10, y0 + 4, 5, bh - 8, 1, wash)
            const s = k.slice(8)
            const by = y0 + bh / 2 - 5
            rrect(ctx, x0 + 3, by, bw - 6, 10, 2)
            if (s === "solid") { ctx.fillStyle = ink; ctx.fill() }
            else if (s === "blur") { ctx.fillStyle = Qt.alpha(ink, 0.55); ctx.fill() }
            else { ctx.lineWidth = 1.2; ctx.strokeStyle = ink; ctx.setLineDash([2, 2]); ctx.stroke(); ctx.setLineDash([]) }
        } else if (k === "style-default" || k === "style-pill") {
            screen(ctx, x0, y0, bw, bh)
            if (k === "style-default")
                block(ctx, x0 + 1.5, y0 + 1.5, bw - 3, t + 1, 1, ink)
            else
                block(ctx, x0 + bw * 0.22, y0 + 4, bw * 0.56, t + 2, (t + 2) / 2, ink)
        } else if (k === "bar-island") {
            // A notch hanging from the edge: square into the frame, round
            // below, concave shoulders where it meets it.
            screen(ctx, x0, y0, bw, bh)
            const iw = bw * 0.36, ih = t + 3, ix = x0 + (bw - iw) / 2, iy = y0 + 1, r = ih / 2, s = 2.5
            ctx.beginPath()
            ctx.moveTo(ix - s, iy)
            ctx.lineTo(ix + iw + s, iy)
            ctx.quadraticCurveTo(ix + iw, iy, ix + iw, iy + s)
            ctx.lineTo(ix + iw, iy + ih - r)
            ctx.arcTo(ix + iw, iy + ih, ix + iw - r, iy + ih, r)
            ctx.lineTo(ix + r, iy + ih)
            ctx.arcTo(ix, iy + ih, ix, iy + ih - r, r)
            ctx.lineTo(ix, iy + s)
            ctx.quadraticCurveTo(ix, iy, ix - s, iy)
            ctx.closePath()
            ctx.fillStyle = ink
            ctx.fill()
            block(ctx, ix + 2, iy + 1.5, 3.5, 3.5, 1, Qt.alpha(theme.background, 0.8))
            for (let i = 0; i < 3; ++i)
                block(ctx, ix + iw - 8 + i * 2, iy + 2 + (i % 2), 1.2, 3 - (i % 2), 0.5, Qt.alpha(theme.background, 0.8))
        } else if (k === "bar-omagami" || k === "bar-default") {
            screen(ctx, x0, y0, bw, bh)
            block(ctx, x0 + 2, y0 + 2, bw - 4, t + 2, 1.5, wash)
            if (k === "bar-omagami") {
                // the origami prism at the start of the bar, then space pills
                ctx.beginPath()
                ctx.moveTo(x0 + 6, y0 + 3); ctx.lineTo(x0 + 10, y0 + 3); ctx.lineTo(x0 + 8, y0 + 7.5); ctx.closePath()
                ctx.fillStyle = ink; ctx.fill()
                for (let i = 0; i < 3; ++i) block(ctx, x0 + 14 + i * 6, y0 + 4, 4, 2.5, 1, ink)
            } else {
                for (let i = 0; i < 4; ++i) block(ctx, x0 + 5 + i * 5, y0 + 4, 3, 2.5, 1, ink)
                block(ctx, x0 + bw - 14, y0 + 4, 10, 2.5, 1, ink)
            }
        } else if (k.indexOf("display-") === 0) {
            const m = k.slice(8)
            const w = bw * 0.46, h = bh * 0.7, y = y0 + (bh - h) / 2
            const xa = x0 + 1, xb = x0 + bw - w - 1
            screen(ctx, xa, y, w, h)
            if (m === "single") {
                rrect(ctx, xb, y, w, h, 2.5)
                ctx.setLineDash([2, 2]); ctx.lineWidth = 1; ctx.strokeStyle = Qt.alpha(ink, 0.5); ctx.stroke(); ctx.setLineDash([])
            } else {
                screen(ctx, xb, y, w, h)
            }
            // what each display shows
            block(ctx, xa + 3, y + 3, w * 0.5, h * 0.35, 1, ink)
            if (m === "mirror")
                block(ctx, xb + 3, y + 3, w * 0.5, h * 0.35, 1, ink)
            else if (m === "extend")
                block(ctx, xb + w - 3 - w * 0.4, y + h - 3 - h * 0.45, w * 0.4, h * 0.45, 1, wash)
        } else if (k.indexOf("density-") === 0) {
            const d = k.slice(8)
            const gap = d === "compact" ? 4 : d === "comfortable" || d === "standard" ? 6.5 : 9
            const rows = d === "compact" ? 5 : d === "standard" ? 4 : 3
            screen(ctx, x0, y0, bw, bh)
            for (let i = 0; i < rows; ++i)
                block(ctx, x0 + 5, y0 + 4 + i * gap, (i % 2 ? 0.5 : 0.75) * (bw - 10), 2.2, 1, ink)
        } else if (k.indexOf("layout-") === 0) {
            const l = k.slice(7)
            if (l === "tiling") {
                screen(ctx, x0, y0, bw, bh)
                block(ctx, x0 + 3, y0 + 3, bw * 0.5 - 4.5, bh - 6, 1.5, wash)
                block(ctx, x0 + bw * 0.5 + 1.5, y0 + 3, bw * 0.5 - 4.5, bh / 2 - 4.5, 1.5, ink)
                block(ctx, x0 + bw * 0.5 + 1.5, y0 + bh / 2 + 1.5, bw * 0.5 - 4.5, bh / 2 - 4.5, 1.5, wash)
            } else if (l === "scrolling") {
                // columns run past the display's edges
                screen(ctx, x0 + bw * 0.18, y0, bw * 0.64, bh)
                block(ctx, x0, y0 + 3, bw * 0.16, bh - 6, 1.5, Qt.alpha(ink, 0.35))
                block(ctx, x0 + bw * 0.21, y0 + 3, bw * 0.28, bh - 6, 1.5, ink)
                block(ctx, x0 + bw * 0.52, y0 + 3, bw * 0.27, bh - 6, 1.5, wash)
                block(ctx, x0 + bw * 0.84, y0 + 3, bw * 0.16, bh - 6, 1.5, Qt.alpha(ink, 0.35))
            } else {
                screen(ctx, x0, y0, bw, bh)
                block(ctx, x0 + 5, y0 + 5, bw * 0.45, bh * 0.5, 1.5, wash)
                block(ctx, x0 + bw * 0.38, y0 + bh * 0.32, bw * 0.48, bh * 0.52, 1.5, ink)
            }
        } else if (k === "monitor") {
            screen(ctx, x0 + 6, y0, bw - 12, bh - 7)
            block(ctx, x0 + bw / 2 - 1.5, y0 + bh - 7, 3, 4, 0.5, ink)
            block(ctx, x0 + bw / 2 - 8, y0 + bh - 3, 16, 2, 1, ink)
        } else if (k === "spaces") {
            // Four workspaces, one of them open.
            const gw = (bw - 14) / 2, gh = (bh - 5) / 2, gx = x0 + 7
            for (let i = 0; i < 4; ++i) {
                const sx = gx + (i % 2) * (gw + 3), sy = y0 + 1 + Math.floor(i / 2) * (gh + 3)
                if (i === 0) {
                    screen(ctx, sx, sy, gw, gh)
                    block(ctx, sx + 2.5, sy + 2.5, gw * 0.45, gh - 5, 1, ink)
                    block(ctx, sx + gw * 0.55, sy + 2.5, gw * 0.45 - 2.5, gh - 5, 1, wash)
                } else {
                    block(ctx, sx, sy, gw, gh, 2.5, wash)
                }
            }
        } else if (k === "theme") {
            // A screen in the theme's own colours: its accent and its ink.
            screen(ctx, x0 + 4, y0, bw - 8, bh)
            const r = 4.2, cy = y0 + bh / 2
            const swatches = [theme.accent, theme.foreground, Qt.alpha(theme.accent, 0.5), Qt.alpha(theme.foreground, 0.35)]
            for (let i = 0; i < 4; ++i) {
                ctx.beginPath()
                ctx.arc(x0 + 14 + i * 9.5, cy, r, 0, Math.PI * 2)
                ctx.fillStyle = swatches[i]
                ctx.fill()
            }
        } else if (k === "dock") {
            // Apps on a shelf at the foot of the screen.
            screen(ctx, x0 + 2, y0, bw - 4, bh)
            const sw = bw * 0.62, sx = x0 + (bw - sw) / 2, sy = y0 + bh - 10
            block(ctx, sx, sy, sw, 7, 2.5, wash)
            for (let i = 0; i < 4; ++i)
                block(ctx, sx + 3 + i * ((sw - 6) / 4), sy + 1.5, (sw - 6) / 4 - 2.5, 4, 1.2, i === 0 ? ink : Qt.alpha(ink, 0.6))
        } else if (k === "behavior") {
            // A window pushed against an edge snaps to fill that half.
            screen(ctx, x0 + 2, y0, bw - 4, bh)
            rrect(ctx, x0 + 5, y0 + 3, bw / 2 - 6, bh - 6, 1.5)
            ctx.setLineDash([2, 2]); ctx.lineWidth = 1; ctx.strokeStyle = Qt.alpha(ink, 0.6); ctx.stroke(); ctx.setLineDash([])
            block(ctx, x0 + bw / 2 + 2, y0 + 7, bw / 2 - 10, bh - 14, 1.5, ink)
            ctx.beginPath()
            ctx.moveTo(x0 + bw / 2 - 1, y0 + bh / 2)
            ctx.lineTo(x0 + 12, y0 + bh / 2)
            ctx.moveTo(x0 + 15, y0 + bh / 2 - 3)
            ctx.lineTo(x0 + 12, y0 + bh / 2)
            ctx.lineTo(x0 + 15, y0 + bh / 2 + 3)
            ctx.lineWidth = 1.4; ctx.strokeStyle = ink; ctx.stroke()
        } else if (k === "keys") {
            // Two keycaps, held together.
            const kw = 18, kh = 16, ky = y0 + (bh - kh) / 2
            for (let i = 0; i < 2; ++i) {
                const kx = x0 + bw / 2 - kw - 2 + i * (kw + 4)
                rrect(ctx, kx, ky, kw, kh, 3)
                ctx.fillStyle = i === 0 ? wash : paper
                ctx.fill()
                ctx.lineWidth = 1.2; ctx.strokeStyle = ink; ctx.stroke()
                block(ctx, kx + 4, ky + kh - 5, kw - 8, 1.6, 0.8, ink)
            }
        } else if (k === "advanced") {
            // Three sliders, each set somewhere different.
            const lx = x0 + 9, lw = bw - 18
            const at = [0.3, 0.72, 0.5]
            for (let i = 0; i < 3; ++i) {
                const ly = y0 + 6 + i * 10
                block(ctx, lx, ly - 1, lw, 2, 1, wash)
                block(ctx, lx, ly - 1, lw * at[i], 2, 1, ink)
                ctx.beginPath()
                ctx.arc(lx + lw * at[i], ly, 3.2, 0, Math.PI * 2)
                ctx.fillStyle = ink
                ctx.fill()
            }
        }
    }
}
