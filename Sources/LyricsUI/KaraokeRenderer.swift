import SwiftUI
import LyricsKit

/// Word-fill karaoke renderer (P3a), ported from spikes/karaoke
/// (P0-verified ~0.5 ms/frame): unsung glyphs dim, sung fill solid,
/// soft-edged sweep inside the active syllable, eased word lift, and
/// glow on held notes (duration ≥ style.glowMinDurationMs).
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

    public func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let t0 = ContinuousClock.now
        defer {
            let d = t0.duration(to: .now).components
            stats?.recordDraw(us: Double(d.seconds) * 1e6
                              + Double(d.attoseconds) / 1e12)
        }
        // Previous timed slice's progress: untimed separators inherit it.
        var prevP = 0.0, prevLift: CGFloat = 0
        for line in layout {
            for run in line {
                for slice in run {
                    let (p, lift) = draw(
                        slice: slice, in: &context,
                        prevP: prevP, prevLift: prevLift)
                    prevP = p; prevLift = lift
                }
            }
        }
    }

    /// Returns (progress, lift) this slice displayed — separators pass it on.
    private func draw(slice: Text.Layout.RunSlice,
                      in ctx: inout GraphicsContext,
                      prevP: Double, prevLift: CGFloat)
        -> (Double, CGFloat) {
        guard let attr = slice[KaraokeAttribute.self] else {
            drawDim(slice: slice, in: &ctx)
            return (prevP, prevLift)
        }
        let t = attr.timing
        if t.durationMs == lineLevelTiming {
            let elapsed = positionMs - Double(t.startMs)
            if elapsed <= 0 {
                drawDim(slice: slice, in: &ctx)
                return (0, 0)
            }
            let lift = liftFor(elapsedMs: elapsed)
            var c = ctx
            c.translateBy(x: 0, y: -lift)
            c.opacity = style.dimOpacity
                + (style.sungOpacity - style.dimOpacity)
                * style.lineFill(elapsedMs: elapsed)
            c.draw(slice)
            return (1, lift)
        }
        if !t.isTimed {                       // separator: inherit neighbor
            if prevP >= 1 {
                var c = ctx
                c.translateBy(x: 0, y: -prevLift)
                drawSung(slice: slice, in: &c)
            } else {
                drawDim(slice: slice, in: &ctx)
            }
            return (prevP, prevLift)
        }

        let elapsed = positionMs - Double(t.startMs)
        let p = elapsed / Double(t.durationMs)
        let lift = liftFor(elapsedMs: elapsed)
        if p >= 1 {
            var c = ctx
            c.translateBy(x: 0, y: -lift)
            drawSung(slice: slice, in: &c)
            return (1, lift)
        }
        if p <= 0 {
            drawDim(slice: slice, in: &ctx)
            return (0, 0)
        }

        // Active syllable: dim base + soft-edged sweep fill (+ lift, glow).
        // ALL copies share the same eased lift — a split baseline reads
        // as ghosting at the fill edge (P3a rework §1).
        var dimCtx = ctx
        dimCtx.translateBy(x: 0, y: -lift)
        drawDim(slice: slice, in: &dimCtx)
        let rect = slice.typographicBounds.rect
        let progress = CGFloat(min(1, p))
        let feather = CGFloat(max(4, style.featherPt))
        let fillEdge = rect.minX + rect.width * progress
        let hardEdge = fillEdge - feather
        let fillRect = CGRect(x: rect.minX - 2, y: rect.minY - 10,
                              width: max(0, hardEdge - rect.minX + 2),
                              height: rect.height + 20)
        if fillRect.width <= 0 { return (p, lift) }

        if style.glowEligible(durationMs: t.durationMs) {
            ctx.drawLayer { layer in
                layer.clip(to: Path(fillRect.insetBy(dx: -6, dy: -6)))
                layer.translateBy(x: 0, y: -lift)
                layer.addFilter(.blur(radius: style.glowRadius))
                layer.draw(slice)
            }
        }
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(
                x: rect.minX - 2, y: rect.minY - 10,
                width: fillEdge - rect.minX + 4,
                height: rect.height + 20)))
            layer.translateBy(x: 0, y: -lift)
            layer.draw(slice)
            layer.blendMode = .destinationOut
            let band = CGRect(x: hardEdge, y: rect.minY - 10,
                              width: feather + 4, height: rect.height + 20)
            layer.fill(Path(band), with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(white: 0, opacity: 0), location: 0),
                    .init(color: Color(white: 0, opacity: 1), location: 1)
                ]),
                startPoint: CGPoint(x: band.minX, y: band.minY),
                endPoint: CGPoint(x: band.maxX, y: band.minY)))
        }
        return (p, lift)
    }

    // MARK: - Per-slice states

    func liftFor(elapsedMs: Double) -> CGFloat {
        CGFloat(style.liftPt * style.liftProgress(elapsedMs: elapsedMs))
    }

    private func drawDim(slice: Text.Layout.RunSlice,
                         in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.dimOpacity
        c.draw(slice)
    }

    private func drawSung(slice: Text.Layout.RunSlice,
                          in ctx: inout GraphicsContext) {
        var c = ctx
        c.opacity = style.sungOpacity
        c.draw(slice)
    }

}
