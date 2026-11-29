import Foundation
import SwiftUI

/// All renderer + list parameters in one Codable struct (P3a) — the
/// Playground tunes these live; the main window reads the same store.
public struct KaraokeStyle: Codable, Sendable, Hashable {

    // MARK: Text
    public var fontSize: Double = 30        // active & inactive same size (AM)
    public var weightRaw: Int = 1           // 0 regular 1 bold 2 heavy
    public var lineSpacing: Double = 14
    public var translationScale: Double = 0.55
    public var translationOpacity: Double = 0.55

    // MARK: Fill
    public var dimOpacity: Double = 0.55    // unsung glyphs (active line)
    public var sungOpacity: Double = 1.0
    public var featherPt: Double = 5        // soft edge width (pt)

    // MARK: Lift (word rises while/after sung, eased ~150 ms)
    public var liftPt: Double = 2.0
    public var liftEaseMs: Double = 150

    // MARK: Glow (held notes only)
    public var glowRadius: Double = 5
    public var glowMinDurationMs: Double = 1000

    // MARK: Non-active lines
    public var inactiveOpacity: Double = 0.32
    public var inactiveBlurPerLine: Double = 1.2   // px blur per distance step
    public var maxBlur: Double = 6

    // MARK: Scroll
    public var activeAnchor: Double = 0.30  // viewport fraction for active line
    public var springResponse: Double = 0.45
    public var springDamping: Double = 0.82
    public var staggerMs: Double = 30       // per-line cascade delay
    public var manualPauseSec: Double = 3   // auto-follow pause after wheel

    // Background-vocal lines — whole text wrapped in (...)/（...）.
    /// Font size × this for background-vocal lines.
    public var bgVocalScale = 0.75
    /// Extra opacity multiplier for background-vocal lines.
    public var bgVocalOpacity = 0.62

    public init() {}

    public var weight: Font.Weight {
        switch weightRaw {
        case 0: .regular
        case 2: .heavy
        default: .bold
        }
    }

    public var spring: Animation {
        .spring(response: springResponse, dampingFraction: springDamping)
    }

    // MARK: - Derived pure helpers (unit-tested)

    /// Glow eligibility: only syllables held ≥ glowMinDurationMs.
    public func glowEligible(durationMs: Int) -> Bool {
        Double(durationMs) >= glowMinDurationMs
    }

    /// Lift progress 0→1 eased over liftEaseMs after a syllable starts.
    public func liftProgress(elapsedMs: Double) -> Double {
        let t = min(1, max(0, elapsedMs / max(1, liftEaseMs)))
        return 1 - pow(1 - t, 2)     // ease-out quadratic
    }

    /// Whole-line fill 0→1 for line-level lyrics (short ~200 ms fade).
    public static let lineFadeMs: Double = 200
    public func lineFill(elapsedMs: Double) -> Double {
        min(1, max(0, elapsedMs / Self.lineFadeMs))
    }

    /// Distance blur/dim for the line `dist` rows away from active.
    public func distanceBlur(_ dist: Int) -> Double {
        min(maxBlur, Double(dist) * inactiveBlurPerLine)
    }
    public func distanceOpacity(_ dist: Int) -> Double {
        inactiveOpacity
    }
}
