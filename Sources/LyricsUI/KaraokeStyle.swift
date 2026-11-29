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
    public var dimOpacity: Double = 0.40    // unsung glyphs (active line)
    public var sungOpacity: Double = 1.0
    public var featherPt: Double = 5        // soft edge width (pt)
    /// Soft white glow around sung glyphs and the filled sweep.
    public var sungGlowOpacity: Double = 0.35
    public var sungGlowRadius: Double = 6

    // MARK: Lift (word rises while/after sung, eased ~150 ms)
    public var liftPt: Double = 2.0
    public var liftEaseMs: Double = 150

    // MARK: Glow (held notes only)
    public var glowRadius: Double = 5
    public var glowMinDurationMs: Double = 1000

    // MARK: Non-active lines
    public var inactiveOpacity: Double = 0.32
    /// Non-active rows shrink toward this scale (leading anchor; AM).
    public var inactiveScale: Double = 0.9
    /// While manual scrolling is active all rows unblur and inactive
    /// rows rise to this opacity (AM scroll-unblur).
    public var scrollUnblurOpacity: Double = 0.55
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

    /// Tolerant decoding: a style JSON written by an older build still
    /// loads — missing keys fall back to current defaults instead of
    /// failing (and silently resetting) the whole style.
    private enum CodingKeys: String, CodingKey {
        case fontSize, weightRaw, lineSpacing
        case translationScale, translationOpacity
        case dimOpacity, sungOpacity, featherPt
        case sungGlowOpacity, sungGlowRadius
        case liftPt, liftEaseMs, glowRadius, glowMinDurationMs
        case inactiveOpacity, inactiveScale, scrollUnblurOpacity
        case inactiveBlurPerLine, maxBlur
        case activeAnchor, springResponse, springDamping
        case staggerMs, manualPauseSec
        case bgVocalScale, bgVocalOpacity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = KaraokeStyle()
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        weightRaw = try c.decodeIfPresent(Int.self, forKey: .weightRaw) ?? d.weightRaw
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? d.lineSpacing
        translationScale = try c.decodeIfPresent(Double.self, forKey: .translationScale) ?? d.translationScale
        translationOpacity = try c.decodeIfPresent(Double.self, forKey: .translationOpacity) ?? d.translationOpacity
        dimOpacity = try c.decodeIfPresent(Double.self, forKey: .dimOpacity) ?? d.dimOpacity
        sungOpacity = try c.decodeIfPresent(Double.self, forKey: .sungOpacity) ?? d.sungOpacity
        featherPt = try c.decodeIfPresent(Double.self, forKey: .featherPt) ?? d.featherPt
        sungGlowOpacity = try c.decodeIfPresent(Double.self, forKey: .sungGlowOpacity) ?? d.sungGlowOpacity
        sungGlowRadius = try c.decodeIfPresent(Double.self, forKey: .sungGlowRadius) ?? d.sungGlowRadius
        liftPt = try c.decodeIfPresent(Double.self, forKey: .liftPt) ?? d.liftPt
        liftEaseMs = try c.decodeIfPresent(Double.self, forKey: .liftEaseMs) ?? d.liftEaseMs
        glowRadius = try c.decodeIfPresent(Double.self, forKey: .glowRadius) ?? d.glowRadius
        glowMinDurationMs = try c.decodeIfPresent(Double.self, forKey: .glowMinDurationMs) ?? d.glowMinDurationMs
        inactiveOpacity = try c.decodeIfPresent(Double.self, forKey: .inactiveOpacity) ?? d.inactiveOpacity
        inactiveScale = try c.decodeIfPresent(Double.self, forKey: .inactiveScale) ?? d.inactiveScale
        scrollUnblurOpacity = try c.decodeIfPresent(Double.self, forKey: .scrollUnblurOpacity) ?? d.scrollUnblurOpacity
        inactiveBlurPerLine = try c.decodeIfPresent(Double.self, forKey: .inactiveBlurPerLine) ?? d.inactiveBlurPerLine
        maxBlur = try c.decodeIfPresent(Double.self, forKey: .maxBlur) ?? d.maxBlur
        activeAnchor = try c.decodeIfPresent(Double.self, forKey: .activeAnchor) ?? d.activeAnchor
        springResponse = try c.decodeIfPresent(Double.self, forKey: .springResponse) ?? d.springResponse
        springDamping = try c.decodeIfPresent(Double.self, forKey: .springDamping) ?? d.springDamping
        staggerMs = try c.decodeIfPresent(Double.self, forKey: .staggerMs) ?? d.staggerMs
        manualPauseSec = try c.decodeIfPresent(Double.self, forKey: .manualPauseSec) ?? d.manualPauseSec
        bgVocalScale = try c.decodeIfPresent(Double.self, forKey: .bgVocalScale) ?? d.bgVocalScale
        bgVocalOpacity = try c.decodeIfPresent(Double.self, forKey: .bgVocalOpacity) ?? d.bgVocalOpacity
    }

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
