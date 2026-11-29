import Foundation
import CoreGraphics
import LyricsKit

/// What the desktop panel's second (dim) line shows.
public enum SecondLineMode: String, Codable, Sendable {
    /// The line after the one on row 1.
    case next
    /// The current line's translation, falling back to `next`.
    case translation
}

/// Pure geometry/selection helpers for the desktop lyric panel —
/// tested in DesktopLogicTests.
public enum DesktopLogic {

    /// Text for row 2. `lineIndex` is the row-1 index (nil = before the
    /// first line, when row 1 shows the first line dim).
    public static func secondLineText(after lineIndex: Int?,
                                      in lines: [LyricLine],
                                      mode: SecondLineMode) -> String? {
        let shown = lineIndex ?? 0
        guard lines.indices.contains(shown) else { return nil }
        let following = shown + 1 < lines.count ? lines[shown + 1].text
                                                : nil
        switch mode {
        case .translation:
            if let t = lines[shown].translation, !t.isEmpty { return t }
            return following
        case .next:
            return following
        }
    }

    /// Panel size for a screen: 70 % of its width (cap 1000), two lines
    /// at `fontSize` plus the hover-toolbar strip and padding.
    public static func panelSize(screenWidth: CGFloat,
                                 fontSize: Double) -> CGSize {
        let w = min(1000, screenWidth * 0.7)
        let lineH = CGFloat(fontSize) * 1.35
        return CGSize(width: w, height: 30 + 6 + lineH * 2 + 12)
    }

    /// Default origin: bottom-center, 80 pt above the visible frame
    /// bottom (Dock edge).
    public static func defaultOrigin(visibleFrame: CGRect,
                                     panelSize: CGSize) -> CGPoint {
        CGPoint(x: visibleFrame.midX - panelSize.width / 2,
                y: visibleFrame.minY + 80)
    }

    /// True if a panel at `origin` overlaps any screen meaningfully —
    /// used to reset a stale saved origin on launch.
    public static func originOnScreen(_ origin: CGPoint, size: CGSize,
                                      screens: [CGRect]) -> Bool {
        let r = CGRect(origin: origin, size: size)
        return screens.contains { $0.intersection(r).width > 20 &&
                                  $0.intersection(r).height > 10 }
    }
}
