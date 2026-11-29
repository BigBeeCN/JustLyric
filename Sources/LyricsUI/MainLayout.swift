import Foundation
import CoreGraphics

/// Pure geometry for the main window's AM-style adaptive layout
/// (P3c-1): wide ⇄ narrow switch, left-panel width clamp, and the
/// lyric-column-driven font auto-size. Tested in MainLayoutTests.
public enum MainLayout {

    /// Window width (pt) at/above which the two-column layout is used.
    public static let wideThreshold: Double = 900
    /// Left-panel width bounds in wide mode.
    public static let panelMin: Double = 320
    public static let panelMax: Double = 460
    /// Panel takes this fraction of the window width, then clamps.
    public static let panelFraction: Double = 0.38
    /// Font-size reference: style.fontSize renders at a lyric column
    /// this wide; smaller/larger columns scale the rendered size.
    public static let fontReferenceWidth: Double = 560
    /// Rendered lyric size bounds (pt).
    public static let fontMin: Double = 20
    public static let fontMax: Double = 56

    /// Wide (left panel + lyrics column) vs narrow (compact header +
    /// full-width lyrics).
    public static func isWide(windowWidth: Double) -> Bool {
        windowWidth >= wideThreshold
    }

    /// Wide mode: clamp(0.38·W, 320, 460); narrow mode: no panel.
    public static func leftPanelWidth(windowWidth: Double) -> Double {
        guard isWide(windowWidth: windowWidth) else { return 0 }
        return min(panelMax,
                   max(panelMin, windowWidth * panelFraction))
    }

    /// Width available to the lyrics column.
    public static func lyricColumnWidth(windowWidth: Double) -> Double {
        windowWidth - leftPanelWidth(windowWidth: windowWidth)
    }

    /// Rendered lyric size = style.fontSize × (column / 560),
    /// clamped 20…56. Translation and bg-vocal sizes derive from it.
    public static func lyricFontSize(base: Double,
                                     columnWidth: Double) -> Double {
        min(fontMax, max(fontMin,
                         base * columnWidth / fontReferenceWidth))
    }

    /// Multiplier for LyricsScrollView's `fontScale` parameter.
    public static func fontScale(base: Double,
                                 columnWidth: Double) -> Double {
        guard base > 0 else { return 1 }
        return lyricFontSize(base: base, columnWidth: columnWidth) / base
    }
}
