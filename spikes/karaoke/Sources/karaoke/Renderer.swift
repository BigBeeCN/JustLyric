import SwiftUI

// MARK: - Custom text attribute carrying per-syllable timing

struct KaraokeTiming: Hashable, Sendable {
    var startMs: Int
    var durationMs: Int
}

struct KaraokeAttribute: TextAttribute {
    var timing: KaraokeTiming
}

/// Builds one concatenated Text, one segment per syllable, each carrying its
/// timing through `customAttribute` (readable per run via `run[KaraokeAttribute.self]`).
func karaokeText(_ line: KaraokeLine) -> Text {
    var out = Text(verbatim: "")
    for syl in line.syllables {
        let seg = Text(verbatim: syl.text)
            .customAttribute(KaraokeAttribute(
                timing: KaraokeTiming(startMs: syl.startMs, durationMs: syl.durationMs)))
        out = out + seg
    }
    return out
}

// MARK: - Karaoke renderer

/// Word-by-word fill renderer: unsung glyphs at ~40% opacity, sung part solid,
/// soft-edged horizontal sweep inside the active syllable, glow + ~2pt float.
struct KaraokeRenderer: TextRenderer {
    var positionMs: Double
    var dimOpacity: Double = 0.40
    var glowRadius: CGFloat = 5
    var floatUp: CGFloat = 2
    var metrics: Metrics?

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let t0 = ContinuousClock.now
        defer {
            let d = t0.duration(to: .now)
            metrics?.recordDraw(us: Double(d.components.seconds) * 1e6
                                + Double(d.components.attoseconds) / 1e12)
        }

        for line in layout {
            for run in line {
                for slice in run {
                    draw(slice: slice, in: &context)
                }
            }
        }
    }

    private func draw(slice: Text.Layout.RunSlice, in ctx: inout GraphicsContext) {
        guard let attr = slice[KaraokeAttribute.self] else {
            var dim = ctx
            dim.opacity = dimOpacity
            dim.draw(slice)
            return
        }
        let t = attr.timing
        let p = (positionMs - Double(t.startMs)) / Double(max(1, t.durationMs))

        if p >= 1 {
            ctx.draw(slice)                          // fully sung
            return
        }
        if p <= 0 {
            var dim = ctx                            // fully unsung
            dim.opacity = dimOpacity
            dim.draw(slice)
            return
        }

        // Active syllable: dim base everywhere.
        var dim = ctx
        dim.opacity = dimOpacity
        dim.draw(slice)

        let rect = slice.typographicBounds.rect
        let progress = CGFloat(min(1, max(0, p)))
        let feather = max(4, rect.height * 0.10)
        let fillEdge = rect.minX + rect.width * progress
        let hardEdge = fillEdge - feather            // solid up to here
        let fillRect = CGRect(x: rect.minX - 2, y: rect.minY - 10,
                              width: max(0, hardEdge - rect.minX + 2),
                              height: rect.height + 20)
        if fillRect.width <= 0 { return }

        // Glow: blurred copy of the filled region, floated up.
        ctx.drawLayer { layer in
            layer.clip(to: Path(fillRect.insetBy(dx: -6, dy: -6)))
            layer.translateBy(x: 0, y: -floatUp)
            layer.addFilter(.blur(radius: glowRadius))
            layer.draw(slice)
        }

        // Crisp fill: clip to the sweep region, then erode the right edge
        // with a destination-out gradient (soft sweep edge).
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: rect.minX - 2, y: rect.minY - 10,
                                       width: fillEdge - rect.minX + 4,
                                       height: rect.height + 20)))
            layer.translateBy(x: 0, y: -floatUp)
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
    }

    // sizeThatFits: rely on the protocol default (natural layout size).
}
