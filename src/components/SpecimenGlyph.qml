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
        } else if (k.indexOf("island-") === 0) {
            // A notch hanging from the edge, square into the frame with
            // concave shoulders.
            screen(ctx, x0, y0, bw, bh)
            const e = k.slice(7)
            const vert = e === "left" || e === "right"
            const len = vert ? bh * 0.42 : bw * 0.34, th = 5, sh = 2.5
            ctx.save()
            // Draw it for the top edge, turned to the one asked for.
            ctx.translate(x0 + bw / 2, y0 + bh / 2)
            const turn = { top: 0, right: Math.PI / 2, bottom: Math.PI, left: -Math.PI / 2 }[e]
            ctx.rotate(turn)
            const half = vert ? bw / 2 : bh / 2
            const ix = -len / 2, iy = -half + 1.2, r = th / 2
            ctx.beginPath()
            ctx.moveTo(ix - sh, iy)
            ctx.lineTo(ix + len + sh, iy)
            ctx.quadraticCurveTo(ix + len, iy, ix + len, iy + sh)
            ctx.lineTo(ix + len, iy + th - r)
            ctx.arcTo(ix + len, iy + th, ix + len - r, iy + th, r)
            ctx.lineTo(ix + r, iy + th)
            ctx.arcTo(ix, iy + th, ix, iy + th - r, r)
            ctx.lineTo(ix, iy + sh)
            ctx.quadraticCurveTo(ix, iy, ix - sh, iy)
            ctx.closePath()
            ctx.fillStyle = ink
            ctx.fill()
            ctx.restore()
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
        }
    }
}
