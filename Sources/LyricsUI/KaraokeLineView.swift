import SwiftUI
import LyricsKit

/// One lyric line with the P3 karaoke fill — shared by the menu bar,
/// desktop and island surfaces. `KaraokeRenderer` semantics are
/// unchanged (sweep/glow/lift; line-level lines fade whole).
/// Only the Text is inside the TimelineView, and only while `live` —
/// paused or gated surfaces render a static Text with no per-frame work.
public struct KaraokeLineView: View {
    public var line: LyricLine
    public var positionMs: () -> Double
    public var font: Font
    public var style: KaraokeStyle
    /// Menu bar passes the adaptive label color; desktop/island white.
    public var color: Color
    /// True ⇒ `updateInterval` fill updates; false ⇒ static (paused
    /// surfaces render nothing per frame).
    public var live: Bool
    /// TimelineView period — each commit costs a display cycle, so the
    /// menu bar stays at 15 Hz; the desktop panel uses 60 Hz for its
    /// much larger sweep.
    public var updateInterval: Double
    /// Horizontal marquee for lines wider than the surface: the content
    /// pans so the fill edge stays ~60 % into the viewport.
    public struct Marquee {
        public var textWidth: Double
        public var viewportWidth: Double
        public init(textWidth: Double, viewportWidth: Double) {
            self.textWidth = textWidth
            self.viewportWidth = viewportWidth
        }
    }
    public var marquee: Marquee?

    public init(line: LyricLine, positionMs: @escaping () -> Double,
                font: Font, style: KaraokeStyle, color: Color,
                live: Bool, updateInterval: Double = 1.0 / 15,
                marquee: Marquee? = nil) {
        self.line = line
        self.positionMs = positionMs
        self.font = font
        self.style = style
        self.color = color
        self.live = live
        self.updateInterval = updateInterval
        self.marquee = marquee
    }

    private func offset(at pos: Double) -> Double {
        guard let m = marquee else { return 0 }
        let frac = MenuBarMarquee.fillFraction(
            line: line, positionMs: pos,
            lineFill: { style.lineFill(elapsedMs: $0) })
        return MenuBarMarquee.offset(fillX: frac * m.textWidth,
                                   textWidth: m.textWidth,
                                   viewportWidth: m.viewportWidth)
    }

    public var body: some View {
        Group {
            if live {
                // Each TimelineView commit costs a display cycle
                // (~0.5 % CPU in a status item) — cadence is caller's.
                TimelineView(.periodic(from: .now,
                                       by: updateInterval)) { _ in
                    let pos = positionMs()
                    karaokeText(line)
                        .font(font)
                        .foregroundStyle(color)
                        .textRenderer(KaraokeRenderer(
                            positionMs: pos, style: style))
                        .fixedSize()
                        .offset(x: -offset(at: pos))
                }
            } else {
                karaokeText(line)
                    .font(font)
                    .foregroundStyle(color)
                    .fixedSize()
            }
        }
        .frame(width: marquee.map { min($0.textWidth, $0.viewportWidth) },
               alignment: .leading)
        .clipped()
    }
}
