import SwiftUI
import LyricsKit

/// Word-fill karaoke renderer (P3a), ported from spikes/karaoke
/// (P0-verified ~0.5 ms/frame): unsung glyphs dim, sung fill solid,
/// soft-edged sweep inside the active syllable, eased word lift,
/// white glow on sung content, extra glow on held notes.
///
/// Fill is computed in SYLLABLE space: runs are per-syllable segments
/// (per-glyph slices would stripe every letter), and consecutive runs
/// sharing the same timing = one syllable split across a line wrap.
/// The fill edge is positioned once per syllable (p × total width),
/// each run clamps its share.
///
/// Text channel: `.customAttribute` timing per syllable via Text
/// interpolation — no deprecated `Text + Text`.
public struct KaraokeRenderer: TextRenderer {

    /// Whitespace separators carry duration 0 → drawn like the neighbor.
    var positionMs: Double
    var style: KaraokeStyle
    var stats: FrameStats?

    public init(positionMs: Double, style: KaraokeStyle,
                stats: FrameStats? = nil) {
        self.positionMs = positionMs
        self.style = style
        self.stats = stats
    }

    /// One layout run + its timing, in reading order across lines.
    private struct Entry {
        let run: Text.Layout.Run
        let timing: KaraokeTiming?
    }

    public func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let t0 = ContinuousClock.now
        defer {
            let d = t0.duration(to: .now).components
            stats?.recordDraw(us: Double(d.seconds) * 1e6
                              + Double(d.attoseconds) / 1e12)
        }
        var entries: [Entry] = []
        for line in layout {
            for run in line {
                entries.append(Entry(
                    run: run,
                    timing: run[KaraokeAttribute.self]?.timing))
            }
        }
        // Previous timed group's progress: untimed separators inherit it.
        var prevP = 0.0, prevLift: CGFloat = 0
        var i = 0
        while i < entries.count {
            // Group consecutive runs with identical timing — a syllable
            // split across a wrap keeps one attribute on every piece.
            var j = i + 1
            while j < entries.count,
                  let t = entries[i].timing,
                  entries[j].timing == t {
                j += 1
            }
            let (p, lift) = draw(group: entries[i..<j], in: &context,
                                 prevP: prevP, prevLift: prevLift)
            prevP = p; prevLift = lift
            i = j
        }
    }

    /// Per-run fill widths for one syllable: the edge sits at p × Σw in
    /// reading order; each run clamps its share. Pure + unit-tested.
    static func fillWidths(progress p: Double,
                           runWidths: [CGFloat]) -> [CGFloat] {
        let total = runWidths.reduce(0, +)
        var before: CGFloat = 0
        return runWidths.map { w in
            let f = min(max(CGFloat(p) * total - before, 0), w)
            before += w
            return f
        }
    }

    /// Returns (progress, lift) this group displayed — separators pass it on.
    private func draw(group: ArraySlice<Entry>,
                      in ctx: inout GraphicsContext,
                      prevP: Double, prevLift: CGFloat)
        -> (Double, CGFloat) {
        guard let t = group.first?.timing else {
            for e in group { drawDim(run: e.run, in: &ctx) }
            return (prevP, prevLift)
        }
        if t.durationMs == lineLevelTiming {
            let elapsed = positionMs - Double(t.startMs)
            if elapsed <= 0 {
                for e in group { drawDim(run: e.run, in: &ctx) }
                return (0, 0)
            }
            let lift = liftFor(elapsedMs: elapsed)
            let fill = style.lineFill(elapsedMs: elapsed)
            for e in group {
                var c = ctx
                c.translateBy(x: 0, y: -lift)
                c.opacity = style.dimOpacity
                    + (style.sungOpacity - style.dimOpacity) * fill
                addSungGlow(&c, scale: fill)
                c.draw(e.run)
            }
            return (1, lift)
        }
        if !t.isTimed {                       // separator: inherit neighbor
            for e in group {
                if prevP >= 1 {
                    var c = ctx
                    c.translateBy(x: 0, y: -prevLift)
                    drawSung(run: e.run, in: &c)
                } else {
                    drawDim(run: e.run, in: &ctx)
                }
            }
            return (prevP, prevLift)
        }

        let elapsed = positionMs - Double(t.startMs)
        let p = elapsed / Double(t.durationMs)
        let lift = liftFor(elapsedMs: elapsed)
        if p >= 1 {
            for e in group {
                var c = ctx
                c.translateBy(x: 0, y: -lift)
                drawSung(run: e.run, in: &c)
            }
            return (1, lift)
        }
        if p <= 0 {
            for e in group { drawDim(run: e.run, in: &ctx) }
            return (0, 0)
        }

        // Active syllable: per-run share of ONE fill edge — dim base
        // under everything, fully filled runs sung, the edge run gets
        // the clipped sweep + single feather (all copies share lift —
        // a split baseline reads as ghosting, P3a rework §1).
        let widths = group.map(\.run.typographicBounds.rect.width)
        let fills = Self.fillWidths(progress: p, runWidths: widths)
        let emphasized = style.glowEligible(durationMs: t.durationMs)
        if emphasized {
            drawEmphasized(group: group, fills: fills, lift: lift,
                           p: p, in: &ctx)
            return (p, lift)
        }
        for (k, e) in group.enumerated() {
            var dimCtx = ctx
            dimCtx.translateBy(x: 0, y: -lift)
            drawDim(run: e.run, in: &dimCtx)
            let w = widths[k], fillW = fills[k]
            if fillW <= 0 { continue }
            if fillW >= w {
                var c = ctx
                c.translateBy(x: 0, y: -lift)
                drawSung(run: e.run, in: &c)
                continue
            }
            drawSweep(rect: e.run.typographicBounds.rect,
                      fillWidth: fillW, lift: lift,
                      glow: false, in: &ctx) { layer in layer.draw(e.run) }
        }
        return (p, lift)
    }

    /// Long-note emphasis (P3c-2): the whole word scales ~1.06 around
    /// its own center (sine bell), glyphs ride a lift wave following
    /// the fill edge (RunSlice granularity — only for held runs), and
    /// the glow ramps in with progress. Dim base and sung overlay share
    /// the same per-glyph lift so they can't ghost.
    private func drawEmphasized(group: ArraySlice<Entry>,
                                fills: [CGFloat], lift: CGFloat,
                                p: Double,
                                in ctx: inout GraphicsContext) {
        let rects = group.map(\.run.typographicBounds.rect)
        guard let union = rects.reduce(nil, { $0?.union($1) ?? $1 })
        else { return }
        let center = CGPoint(x: union.midX, y: union.midY)
        let scale = LongNote.scale(p: p)
        let glowAlpha = LongNote.glowRamp(p: p)
        // The group's single fill edge in view x.
        var edgeX = union.maxX
        for (k, e) in group.enumerated() {
            let w = e.run.typographicBounds.rect.width
            let f = fills[k]
            if f > 0, f < w {
                edgeX = e.run.typographicBounds.rect.minX + f
                break
            }
        }
        for e in group {
            for slice in e.run {
                let sr = slice.typographicBounds.rect
                let extra = CGFloat(LongNote.glyphWave(
                    dx: Double(edgeX - sr.midX)))
                let ly = lift + extra
                var dc = ctx
                scaleContext(&dc, scale: scale, around: center)
                dc.translateBy(x: 0, y: -ly)
                drawDim(slice, in: &dc)
                let gFill = min(max(edgeX - sr.minX, 0), sr.width)
                if gFill >= sr.width {
                    var c = ctx
                    scaleContext(&c, scale: scale, around: center)
                    c.translateBy(x: 0, y: -ly)
                    drawSung(slice, in: &c)
                } else if gFill > 0 {
                    drawSweep(rect: sr, fillWidth: gFill, lift: ly,
                              glow: true, glowAlpha: glowAlpha,
                              scale: scale, center: center,
                              in: &ctx) { layer in layer.draw(slice) }
                }
            }
        }
    }

    /// Scale `ctx` by `s` around `center` (for the emphasis zoom).
    private func scaleContext(_ c: inout GraphicsContext, scale: CGFloat,
                              around center: CGPoint) {
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: -center.x, y: -center.y)
    }

    private func drawDim(_ slice: Text.Layout.RunSlice,
                         in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.dimOpacity
        c.draw(slice)
    }

    private func drawSung(_ slice: Text.Layout.RunSlice,
                          in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.sungOpacity
        addSungGlow(&c)
        c.draw(slice)
    }

    /// Clipped sweep for the run/slice containing the syllable's fill
    /// edge: solid fill up to fillW−feather, gradient feather at the
    /// edge, sung glow in the same layer, held-note glow behind.
    /// `draw` renders the content (a Run or a RunSlice) into a context.
    private func drawSweep(rect: CGRect, fillWidth: CGFloat,
                           lift: CGFloat, glow: Bool,
                           glowAlpha: Double = 1,
                           scale: CGFloat = 1,
                           center: CGPoint = .zero,
                           in ctx: inout GraphicsContext,
                           draw: (inout GraphicsContext) -> Void) {
        let feather = CGFloat(max(4, style.featherPt))
        let fillEdge = rect.minX + fillWidth
        let hardEdge = fillEdge - feather
        // Clip only at the sweep edge: left/top/bottom margins must exceed
        // the glow/shadow reach + lift, or the halo shows hard box edges.
        let m = CGFloat(3 * style.sungGlowRadius + 2 * style.glowRadius
                        + style.liftPt + LongNote.glyphWave(dx: 0)) + 4
        let fillRect = CGRect(x: rect.minX - m, y: rect.minY - m,
                              width: max(0, hardEdge - rect.minX + m),
                              height: rect.height + 2 * m)
        if glow, fillRect.width > 0 {
            ctx.drawLayer { layer in
                layer.clip(to: Path(fillRect))
                if scale != 1 { scaleContext(&layer, scale: scale,
                                             around: center) }
                layer.translateBy(x: 0, y: -lift)
                layer.addFilter(.blur(radius: style.glowRadius))
                layer.opacity = glowAlpha
                draw(&layer)
            }
        }
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(
                x: rect.minX - m, y: rect.minY - m,
                width: fillEdge - rect.minX + m + 4,
                height: rect.height + 2 * m)))
            if scale != 1 { scaleContext(&layer, scale: scale,
                                         around: center) }
            layer.translateBy(x: 0, y: -lift)
            addSungGlow(&layer)
            draw(&layer)
            layer.blendMode = .destinationOut
            let band = CGRect(x: hardEdge, y: rect.minY - m,
                              width: feather + 4, height: rect.height + 2 * m)
            layer.fill(Path(band), with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(white: 0, opacity: 0), location: 0),
                    .init(color: Color(white: 0, opacity: 1), location: 1)
                ]),
                startPoint: CGPoint(x: band.minX, y: band.minY),
                endPoint: CGPoint(x: band.maxX, y: band.minY)))
        }
    }

    // MARK: - Per-run states

    func liftFor(elapsedMs: Double) -> CGFloat {
        CGFloat(style.liftPt * style.liftProgress(elapsedMs: elapsedMs))
    }

    private func drawDim(run: Text.Layout.Run,
                         in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.dimOpacity
        c.draw(run)
    }

    private func drawSung(run: Text.Layout.Run,
                          in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.sungOpacity
        addSungGlow(&c)
        c.draw(run)
    }

    /// Soft white glow around sung content — a shadow filter drawn with
    /// the same pass so it grows with the sweep instead of popping on.
    /// `scale` lets line-level fades ease the glow in with the fill.
    private func addSungGlow(_ c: inout GraphicsContext,
                             scale: Double = 1) {
        let a = style.sungGlowOpacity * scale
        guard a > 0, style.sungGlowRadius > 0 else { return }
        c.addFilter(.shadow(color: .white.opacity(a),
                            radius: style.sungGlowRadius, x: 0, y: 0))
    }

}
