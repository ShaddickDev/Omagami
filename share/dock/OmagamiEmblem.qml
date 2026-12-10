import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Omagami's rotating iridescent origami prism, drawn live with the same canvas
// code as the Omagami app header and bar emblem (src/Main.qml), so the dock and
// app grid show the real animated logo instead of a still SVG.
Item {
  id: origamiEmblem

  property color ink: Commons.Color.menu.text
  property bool animating: visible
  readonly property bool lightTheme: (0.299 * ink.r + 0.587 * ink.g + 0.114 * ink.b) < 0.5
  readonly property var theme: ({ light: lightTheme, foreground: ink })

  property real rotPhase: 0.32
  // Under the Omagami Prism theme the wallpaper names its light and has drawn
  // the mark in it (~/.local/state/omagami/mark/); the emblem is then that
  // glass, turning at the wallpaper's pace, as in the Omagami app.
  property real glassPhase: 0.0
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  WatchedFile {
    id: markLightFile
    path: origamiEmblem.stateHome + "/omagami/mark-light"
  }
  readonly property string glassLight: {
    const name = String(markLightFile.text || "").trim()
    return ["dark-side", "studio", "aurora", "ember", "neon"].indexOf(name) >= 0 ? name : ""
  }
  property real colorPhase: 0.08
  property real sheenPhase: 0.22
  property real spinBoost: 0.0
  property real flashBoost: 0.0
  // While held under the pointer the spin builds to full speed and stays
  // there, rather than only a quick burst on entry.
  property bool hovered: false
  readonly property real maxBoost: 4.8

  function flap() {
    if (Style.reduceMotion) return
    spinBoost = Math.min(maxBoost, spinBoost + 3.0)
    flashBoost = Math.min(1.0, flashBoost + 0.85)
  }

  onInkChanged: emblemCanvas.requestPaint()
  onWidthChanged: emblemCanvas.requestPaint()
  onHeightChanged: emblemCanvas.requestPaint()

  FrameAnimation {
    running: origamiEmblem.animating && !Style.reduceMotion
    onTriggered: {
      const dt = Math.min(frameTime, 0.05)
      const omega = 0.54 + origamiEmblem.spinBoost
      origamiEmblem.rotPhase = (origamiEmblem.rotPhase + omega * dt) % (Math.PI * 2.0)
      origamiEmblem.glassPhase = (origamiEmblem.glassPhase + (0.22 + origamiEmblem.spinBoost) * dt) % (Math.PI * 2.0)
      origamiEmblem.colorPhase = (origamiEmblem.colorPhase + (0.13 + origamiEmblem.spinBoost * 0.06) * dt) % 1.0
      origamiEmblem.sheenPhase = (origamiEmblem.sheenPhase + (0.36 + origamiEmblem.spinBoost * 0.17) * dt) % 1.0
      if (origamiEmblem.hovered)
        origamiEmblem.spinBoost += (origamiEmblem.maxBoost - origamiEmblem.spinBoost) * (1.0 - Math.exp(-dt * 2.4))
      else
        origamiEmblem.spinBoost = origamiEmblem.spinBoost > 0.001 ? origamiEmblem.spinBoost * Math.exp(-dt * 3.6) : 0.0
      origamiEmblem.flashBoost = origamiEmblem.flashBoost > 0.001 ? origamiEmblem.flashBoost * Math.exp(-dt * 4.2) : 0.0
      if (origamiEmblem.glassLight === "") emblemCanvas.requestPaint()
    }
  }

  GlassMark {
    anchors.fill: parent
    light: origamiEmblem.glassLight
    sheets: origamiEmblem.stateHome + "/omagami/mark"
    turn: origamiEmblem.glassPhase
    scale: 1.0 + origamiEmblem.flashBoost * 0.055
  }

  Canvas {
    id: emblemCanvas
    anchors.fill: parent
    visible: origamiEmblem.glassLight === ""
    renderStrategy: Canvas.Cooperative
    Component.onCompleted: requestPaint()
    onAvailableChanged: if (available) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
onPaint: {
    const ctx = getContext("2d")
    ctx.clearRect(0, 0, width, height)
    const s = Math.min(width, height) / 32.0
    const step = Math.PI / 3.0 // 6-sided origami prism diamond
    const rot = ((origamiEmblem.rotPhase % step) + step) % step
    const tShift = origamiEmblem.colorPhase
    const sheen = origamiEmblem.sheenPhase
    const flash = origamiEmblem.flashBoost
    const liftScale = 1.0 + flash * 0.055
    const floatY = Math.sin(origamiEmblem.rotPhase * 2.0) * 0.35

    // Seamless pearlescent iridescent opal palette
    const iridStops = [
        [174, 0.86, 0.72], // mint aqua
        [198, 0.90, 0.70], // ice cyan
        [228, 0.86, 0.68], // periwinkle sapphire
        [268, 0.84, 0.70], // opal violet
        [318, 0.86, 0.72], // iridescent rose
        [350, 0.84, 0.76], // pearl blush
        [38,  0.86, 0.74], // champagne gold
        [174, 0.86, 0.72]  // exact wrap
    ]
    function iridColor(tVal, satScale, lightShift, alpha) {
        const t = ((tVal % 1.0) + 1.0) % 1.0
        const pos = t * (iridStops.length - 1)
        const idx = Math.floor(pos)
        const frac = pos - idx
        const a = iridStops[idx]
        const b = iridStops[idx + 1]
        let dh = b[0] - a[0]
        if (dh > 180) dh -= 360
        if (dh < -180) dh += 360
        const h = (((a[0] + dh * frac) % 360.0) + 360.0) % 360.0
        const sat = Math.max(0.25, Math.min(0.98, (a[1] + (b[1] - a[1]) * frac) * satScale))
        const baseL = a[2] + (b[2] - a[2]) * frac + lightShift - (theme.light ? 0.08 : 0.0)
        const light = Math.max(0.26, Math.min(0.94, baseL))
        return Qt.hsla(h / 360.0, sat, light, alpha)
    }

    function fillTri(x0, y0, x1, y1, x2, y2, tA, tB, lit, depth) {
        const grad = ctx.createLinearGradient(x0, y0, x2, y2)
        const shiftTop = (lit - 0.45) * 0.26 - depth * 0.16 + 0.06 + flash * 0.05
        const shiftBot = (lit - 0.45) * 0.22 - depth * 0.22 - 0.04
        grad.addColorStop(0.0, iridColor(tA, 0.96, shiftTop, 0.97))
        grad.addColorStop(1.0, iridColor(tB, 1.0, shiftBot, 0.97))
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.lineTo(x2, y2)
        ctx.closePath()
        ctx.fillStyle = grad
        ctx.fill()
    }

    ctx.save()
    ctx.translate(width * 0.5, height * 0.5 + floatY * s)
    ctx.scale(s * liftScale, s * liftScale)
    ctx.translate(-16.0, -16.0)
    ctx.lineJoin = "round"
    ctx.lineCap = "round"

    const cx = 16.0
    const crownY = 4.2
    const midCrownY = 8.4
    const girdleY = 12.6
    const midPavY = 19.8
    const culetY = 28.8
    const crownHalfW = 8.6
    const midCrownHalfW = 11.4
    const girdleHalfW = 13.8
    const midPavHalfW = 7.6

    // Soft continuous pearlescent aura glow
    const glow = ctx.createRadialGradient(cx, 15.5, 2.0, cx, 15.5, 14.8)
    glow.addColorStop(0.0, iridColor(0.14 + tShift, 1.0, 0.05, 0.24 + flash * 0.16))
    glow.addColorStop(0.55, iridColor(0.56 + tShift, 0.95, -0.04, 0.10))
    glow.addColorStop(1.0, "transparent")
    ctx.fillStyle = glow
    ctx.fillRect(0, 0, 32, 32)

    // Clip all folded 3D origami facets to the exact outer diamond silhouette
    // so facets enter/exit the silhouette edges with zero pop or gap
    ctx.save()
    ctx.beginPath()
    ctx.moveTo(cx - crownHalfW, crownY)
    ctx.lineTo(cx + crownHalfW, crownY)
    ctx.lineTo(cx + girdleHalfW, girdleY)
    ctx.lineTo(cx, culetY)
    ctx.lineTo(cx - girdleHalfW, girdleY)
    ctx.closePath()
    ctx.clip()

    const creaseSegs = []
    const ridgeAngles = []

    // Render all front-facing rigid 3D facets across (-pi/2, +pi/2)
    // Every facet keeps its permanent star-crown & kite-pavilion geometry (zero flip-flopping!)
    for (let k = -2; k <= 2; ++k) {
        const rawA0 = -Math.PI * 0.5 + rot + k * step
        const rawA1 = rawA0 + step
        if (rawA1 <= -Math.PI * 0.5 + 0.001 || rawA0 >= Math.PI * 0.5 - 0.001)
            continue

        const a0 = Math.max(-Math.PI * 0.5, rawA0)
        const a1 = Math.min(Math.PI * 0.5, rawA1)
        const midA = (rawA0 + rawA1) * 0.5
        const clampedMidA = Math.max(-Math.PI * 0.5, Math.min(Math.PI * 0.5, midA))

        const u0 = Math.sin(a0)
        const u1 = Math.sin(a1)
        const uMid = Math.sin(clampedMidA)

        if (rawA0 > -Math.PI * 0.5 && rawA0 < Math.PI * 0.5)
            ridgeAngles.push(rawA0)

        const tx0 = cx + u0 * crownHalfW
        const tx1 = cx + u1 * crownHalfW
        const gx0 = cx + u0 * girdleHalfW
        const gx1 = cx + u1 * girdleHalfW
        const cmx = cx + uMid * midCrownHalfW
        const pmx = cx + uMid * midPavHalfW

        // Continuous cosine shading & smooth iridescent dispersion per 3D face
        const lit = Math.max(0.0, Math.cos(clampedMidA + 0.36))
        const litL = Math.max(0.0, Math.cos(clampedMidA + 0.62))
        const litR = Math.max(0.0, Math.cos(clampedMidA + 0.08))
        const baseT = (uMid + 1.0) * 0.32 + tShift

        // Permanent 4-triangle origami star crown (zero mid-turn switching!)
        fillTri(tx0, crownY, tx1, crownY, cmx, midCrownY,
                baseT - 0.06, baseT + 0.08, Math.min(1.0, lit + 0.30), 0.0)
        fillTri(tx0, crownY, cmx, midCrownY, gx0, girdleY,
                baseT + 0.08, baseT + 0.24, Math.min(1.0, litL + 0.14), 0.10)
        fillTri(tx1, crownY, gx1, girdleY, cmx, midCrownY,
                baseT + 0.20, baseT + 0.36, Math.max(0.14, litR), 0.16)
        fillTri(gx0, girdleY, cmx, midCrownY, gx1, girdleY,
                baseT + 0.30, baseT + 0.46, Math.min(1.0, lit + 0.08), 0.12)

        // Permanent 3-triangle origami kite pavilion
        fillTri(gx0, girdleY, gx1, girdleY, pmx, midPavY,
                baseT + 0.12, baseT + 0.30, Math.min(1.0, lit + 0.12), 0.16)
        fillTri(gx0, girdleY, pmx, midPavY, cx, culetY,
                baseT + 0.34, baseT + 0.52, Math.max(0.08, litL * 0.72), 0.44)
        fillTri(pmx, midPavY, gx1, girdleY, cx, culetY,
                baseT - 0.10, baseT + 0.14, Math.max(0.12, litR * 0.84), 0.30)

        // Record internal origami fold creases (fade gracefully at silhouette edge)
        const vis = Math.max(0.0, Math.cos(clampedMidA))
        if (vis > 0.08) {
            creaseSegs.push([tx0, crownY, cmx, midCrownY, vis])
            creaseSegs.push([tx1, crownY, cmx, midCrownY, vis])
            creaseSegs.push([gx0, girdleY, cmx, midCrownY, vis])
            creaseSegs.push([gx1, girdleY, cmx, midCrownY, vis])
            creaseSegs.push([gx0, girdleY, pmx, midPavY, vis])
            creaseSegs.push([gx1, girdleY, pmx, midPavY, vis])
            creaseSegs.push([pmx, midPavY, cx, culetY, vis])
        }
    }

    // Glossy mirror reflection bands. Each band repeats every `period` units,
    // so a fresh band slides in as the last one leaves, and a full sheen cycle
    // moves exactly one period: no gap, no visible start, no jump on wrap.
    const sheenPeriod = 40.0
    for (let k = -1; k <= 1; ++k) {
        const sweepX1 = -8.0 + (sheen + k) * sheenPeriod
        const refl1 = ctx.createLinearGradient(sweepX1 - 8.5, 2.0, sweepX1 + 8.5, 24.0)
        refl1.addColorStop(0.0, "transparent")
        refl1.addColorStop(0.30, iridColor(0.12 + tShift, 1.0, 0.16, 0.24 + flash * 0.18))
        refl1.addColorStop(0.50, Qt.rgba(1, 1, 1, 0.64 + flash * 0.24))
        refl1.addColorStop(0.70, iridColor(0.64 + tShift, 1.0, 0.16, 0.22 + flash * 0.16))
        refl1.addColorStop(1.0, "transparent")
        ctx.fillStyle = refl1
        ctx.fillRect(0, 0, 32, 32)

        // Secondary crisp caustic streak, half a period behind
        const sweepX2 = -8.0 + (sheen + 0.48 + k) * sheenPeriod
        const refl2 = ctx.createLinearGradient(sweepX2 - 3.6, 3.0, sweepX2 + 3.6, 22.0)
        refl2.addColorStop(0.0, "transparent")
        refl2.addColorStop(0.50, Qt.rgba(1, 1, 1, 0.34 + flash * 0.18))
        refl2.addColorStop(1.0, "transparent")
        ctx.fillStyle = refl2
        ctx.fillRect(0, 0, 32, 32)
    }

    // Luminous origami fold creases (smoothly fading near edges)
    ctx.lineWidth = 0.68
    ctx.strokeStyle = Qt.rgba(1, 1, 1, theme.light ? 0.58 : 0.52)
    ctx.beginPath()
    ctx.moveTo(cx - girdleHalfW, girdleY)
    ctx.lineTo(cx + girdleHalfW, girdleY)
    for (let r = 0; r < ridgeAngles.length; ++r) {
        const u = Math.sin(ridgeAngles[r])
        ctx.moveTo(cx + u * crownHalfW, crownY)
        ctx.lineTo(cx + u * girdleHalfW, girdleY)
        ctx.lineTo(cx, culetY)
    }
    for (let c = 0; c < creaseSegs.length; ++c) {
        const seg = creaseSegs[c]
        ctx.moveTo(seg[0], seg[1])
        ctx.lineTo(seg[2], seg[3])
    }
    ctx.stroke()

    ctx.restore() // end diamond clip

    // Crisp outer side-view diamond contour
    ctx.lineWidth = 1.25
    ctx.strokeStyle = Qt.alpha(theme.foreground, theme.light ? 0.72 : 0.86)
    ctx.beginPath()
    ctx.moveTo(cx - crownHalfW, crownY)
    ctx.lineTo(cx + crownHalfW, crownY)
    ctx.lineTo(cx + girdleHalfW, girdleY)
    ctx.lineTo(cx, culetY)
    ctx.lineTo(cx - girdleHalfW, girdleY)
    ctx.closePath()
    ctx.stroke()

    // Continuously blooming 4-point star sparkles on EVERY ridge passing the light sweet spot
    // (smoothly fades in/out via cos^10 — zero teleporting!)
    for (let r = 0; r < ridgeAngles.length; ++r) {
        const a = ridgeAngles[r]
        const spark = Math.pow(Math.max(0.0, Math.cos(a + 0.42)), 10.0)
        if (spark > 0.04) {
            const sx = cx + Math.sin(a) * girdleHalfW
            const sy = girdleY
            const arm = (1.6 + 2.4 * spark) * (1.0 + flash * 0.35)
            const waist = arm * 0.23
            ctx.fillStyle = Qt.rgba(1, 1, 1, Math.min(1.0, spark * (0.95 + flash * 0.25)))
            ctx.beginPath()
            ctx.moveTo(sx, sy - arm)
            ctx.lineTo(sx + waist, sy - waist)
            ctx.lineTo(sx + arm, sy)
            ctx.lineTo(sx + waist, sy + waist)
            ctx.lineTo(sx, sy + arm)
            ctx.lineTo(sx - waist, sy + waist)
            ctx.lineTo(sx - arm, sy)
            ctx.lineTo(sx - waist, sy - waist)
            ctx.closePath()
            ctx.fill()
        }
    }

    ctx.restore()
    }
  }
}
