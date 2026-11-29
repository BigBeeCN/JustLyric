import Foundation

/// Pure curves for the AM-style long-note emphasis (P3c-2): a held
/// syllable (duration ≥ `glowMinDurationMs`) scales up around its own
/// center while its glyphs ride a left→right lift wave that follows the
/// fill edge; the extra glow ramps in with progress.
public enum LongNote {

    /// Word scale across the syllable: 1 → `peak` at the midpoint → 1
    /// at the end (sine bell — smooth at both ends, no pop).
    public static func scale(p: Double, peak: Double = 1.06) -> Double {
        let u = min(1, max(0, p))
        return 1 + (peak - 1) * sin(.pi * u)
    }

    /// Extra lift (pt) for a glyph `dx` pt from the fill edge
    /// (dx = edgeX − glyphCenterX; dx ≥ 0 ⇒ the fill reached it).
    /// Gaussian bump peaking `peak` at the edge — glyphs just ahead
    /// lift in anticipation, glyphs passed settle back to the normal
    /// word lift as the edge moves on.
    public static func glyphWave(dx: Double, sigma: Double = 11,
                                 peak: Double = 3) -> Double {
        peak * exp(-pow(dx / sigma, 2))
    }

    /// Extra glow ramp: 0 at the note's start, 1 by ~45 % through —
    /// the halo builds while the word is held instead of popping on.
    public static func glowRamp(p: Double) -> Double {
        min(1, max(0, p / 0.45))
    }
}
