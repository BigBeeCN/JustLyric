import Foundation
import CoreGraphics

/// Pure geometry/gate helpers for the dynamic-island lyric surface —
/// tested in IslandLogicTests. All values in screen points; rects are
/// in global screen coordinates (AppKit bottom-left origin).
public enum IslandLogic {

    /// Notch dimensions, derived from NSScreen.safeAreaInsets and the
    /// auxiliary top areas (`nil` ⇒ no notch ⇒ pill mode).
    public struct Notch: Sendable, Hashable {
        public var width: Double
        public var height: Double
        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// Fixed heights inside the compact shape.
    public static let lyricRowHeight: Double = 30
    /// Compact pill height (no-notch mode).
    public static let pillHeight: Double = 34
    /// Height of the expanded section — it replaces the compact lyric
    /// slot in notch mode and is appended below the pill otherwise.
    public static let expandedExtra: Double = 132
    /// Width cap for the shape (compact and expanded alike).
    public static let maxWidth: Double = 560
    /// Peek stage (pre-expand hover): the shape grows this much —
    /// wider, anchored to the top edge so it grows downward.
    public static let peekExtraW: Double = 8
    public static let peekExtraH: Double = 6

    /// safeAreaInsets.top > 0 ⇒ the screen has a notch. Notch width =
    /// screen width minus the two auxiliary top areas; height = the top
    /// safe-area inset.
    public static func notch(screenWidth: Double, topInset: Double,
                             leftArea: Double,
                             rightArea: Double) -> Notch? {
        guard topInset > 0 else { return nil }
        return Notch(width: screenWidth - leftArea - rightArea,
                     height: topInset)
    }

    /// Compact shape size. Notch mode: flush with the top edge, height =
    /// notch + lyric row, width = clamp(lyric + 48, notch + 120, 560).
    /// Pill mode: single-row rounded pill, width fits artwork + lyric.
    public static func compactSize(notch: Notch?,
                                   lyricWidth: Double) -> CGSize {
        if let n = notch {
            let w = min(maxWidth, max(lyricWidth + 48, n.width + 120))
            return CGSize(width: w, height: n.height + lyricRowHeight)
        }
        let w = min(maxWidth, max(lyricWidth + 96, 220))
        return CGSize(width: w, height: pillHeight)
    }

    /// Total shape height when expanded (same width; grows downward).
    /// Notch mode: the expanded section takes the lyric row's slot, so
    /// the shape gains expandedExtra − lyricRowHeight. Pill mode: the
    /// section is appended below the whole compact pill.
    public static func expandedHeight(compact: CGSize,
                                      hasNotch: Bool) -> Double {
        hasNotch ? compact.height - lyricRowHeight + expandedExtra
                 : compact.height + expandedExtra
    }

    /// Vertical offset of the shape's top edge below the screen's top:
    /// flush in notch mode, 8 pt below the menu bar for the pill.
    public static func topInset(hasNotch: Bool,
                                menuBarHeight: Double) -> Double {
        hasNotch ? 0 : menuBarHeight + 8
    }

    /// Frame of the drawn shape in screen coordinates.
    public static func shapeFrame(screen: CGRect, expanded: Bool,
                                  peek: Bool = false,
                                  compact: CGSize, hasNotch: Bool,
                                  menuBarHeight: Double) -> CGRect {
        let w = compact.width + (peek ? peekExtraW : 0)
        let h = (expanded ? expandedHeight(compact: compact,
                                           hasNotch: hasNotch)
                          : compact.height)
            + (peek ? peekExtraH : 0)
        let top = topInset(hasNotch: hasNotch,
                           menuBarHeight: menuBarHeight)
        return CGRect(x: screen.midX - w / 2,
                      y: screen.maxY - top - h,
                      width: w, height: h)
    }

    /// Pointer hit test for the mouse poll — the drawn shape only; the
    /// rest of the (larger) panel must stay click-through.
    public static func shapeContains(_ point: CGPoint,
                                     in rect: CGRect) -> Bool {
        rect.contains(point)
    }

    /// The island is useful without lyrics: on ∧ a track exists ∧
    /// (playing ∨ ¬hideWhenPaused).
    public static func gate(islandOn: Bool, hasTrack: Bool,
                            playing: Bool,
                            hideWhenPaused: Bool) -> Bool {
        islandOn && hasTrack && (playing || !hideWhenPaused)
    }
}
