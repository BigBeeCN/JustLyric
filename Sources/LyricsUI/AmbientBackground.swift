import SwiftUI

/// Apple-Music-style ambient backdrop (P3b §3): 3×3 MeshGradient from
/// the artwork palette, control points drift slowly (≤30 Hz periodic
/// timeline — never `.animation` cadence), heavy blur + darkening
/// overlay for text contrast, 1 s crossfade on palette change.
public struct AmbientBackground: View {
    public var colors: [PaletteExtractor.SRGB]
    /// Set false to render a plain dark background (stats A/B).
    public var enabled = true

    public init(colors: [PaletteExtractor.SRGB], enabled: Bool = true) {
        self.colors = colors
        self.enabled = enabled
    }

    public var body: some View {
        if enabled {
            TimelineView(.periodic(from: .now, by: 1.0 / 24)) { tl in
                MeshGradient(
                    width: 3, height: 3,
                    points: Self.points(
                        at: tl.date.timeIntervalSinceReferenceDate),
                    colors: Self.nine(from: colors))
            }
            .blur(radius: 90)
            .overlay(Color.black.opacity(0.28))
            .animation(.easeInOut(duration: 1.0), value: colors)
        } else {
            Color(white: 0.10)
        }
    }

    /// 9 control points of a 3×3 grid, edges fixed (so the mesh always
    /// covers the rect), interior + edge-mid points drift on slow
    /// incommensurate sinusoids (~0.04–0.07 Hz → ~15–25 s cycles).
    static func points(at t: Double) -> [SIMD2<Float>] {
        // Base 3×3 grid, row-major.
        let base: [SIMD2<Float>] = [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.5, 0.5], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1]]
        var pts = base
        // Free points: 4 edge-mids + center. Corners stay pinned.
        let free = [1, 3, 4, 5, 7]
        for (n, i) in free.enumerated() {
            let fx = Float(n) * 1.37 + 0.4
            let fy = Float(n) * 2.11 + 1.1
            let dx = 0.10 * sin(t * (0.05 + 0.013 * Double(n)) + Double(fx))
            let dy = 0.10 * cos(t * (0.04 + 0.011 * Double(n)) + Double(fy))
            pts[i] = [
                min(1.15, max(-0.15, base[i].x + Float(dx))),
                min(1.15, max(-0.15, base[i].y + Float(dy)))]
        }
        return pts
    }

    /// Expand 4 palette colors to 9 mesh colors — a deterministic
    /// rotation so every color appears and neighbours differ.
    static func nine(from c: [PaletteExtractor.SRGB]) -> [Color] {
        let four: [PaletteExtractor.SRGB] =
            c.count >= 4 ? Array(c.prefix(4))
            : PaletteExtractor.fallback
        let order = [0, 1, 2, 3, 1, 0, 2, 3, 0]   // checkerboard-ish mix
        return order.map {
            let s = four[$0]
            return Color(red: s.r, green: s.g, blue: s.b)
        }
    }
}
