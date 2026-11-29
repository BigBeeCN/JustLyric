import SwiftUI
import LyricsKit

/// Measured-height cache — geometry writes land here (never in @State,
/// AGENTS pitfall). Observable so exactly one layout pass follows each
/// real size change (doc load / window resize); writes are change-guarded.
@Observable
public final class HeightsCache {
    public private(set) var heights: [Int: CGFloat] = [:]
    public private(set) var version = 0
    /// Estimated row height before first measurement.
    public var fallback: CGFloat = 44

    public func update(_ i: Int, _ h: CGFloat) {
        if heights[i] != h { heights[i] = h; version += 1 }
    }
    public func reset() { heights = [:]; version += 1 }

    public func top(of i: Int, spacing: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        for j in 0..<i { y += (heights[j] ?? fallback) + spacing }
        return y
    }
    public func height(of i: Int) -> CGFloat { heights[i] ?? fallback }
}

/// A scrollable row: a lyric line or an interlude-dots slot.
public struct ScrollRow: Sendable, Equatable {
    /// Line index, or nil for an interlude gap row.
    public var lineIndex: Int?
    /// Gap rows: [startMs, endMs) is the silence; line rows carry the
    /// line's own start/end for convenience.
    public var startMs: Int
    public var endMs: Int
    public var isGap: Bool { lineIndex == nil }
}

/// Drives the AM-style list: active/next-line indices, manual-scroll
/// pause/resume, cascade delays. @Observable but all writes are
/// change-guarded so dependents invalidate only on real changes.
@Observable
public final class ScrollDriver {
    public private(set) var activeIndex: Int?
    public private(set) var nextIndex: Int?
    /// Index of a line in its ~300 ms lead-in (renders live too).
    public private(set) var leadInIndex: Int?
    /// Row currently at the anchor — a gap row during a ≥4 s interlude,
    /// else the active line's row.
    public private(set) var anchorRow: Int?
    /// False ⇒ rows render statically, no TimelineViews — set from the
    /// window's occlusion state so a closed window stops all per-frame
    /// work (the scene graph survives window close).
    public var live = true
    /// False while the probed position hasn't advanced recently —
    /// a paused/frozen clock means live rows render statically, so the
    /// window produces zero per-frame commits while paused (P3c-3:
    /// the .animation TimelineView otherwise commits at display rate
    /// even with a frozen position).
    public private(set) var positionAdvancing = true
    private var lastPosSample = Double.nan
    private var lastAdvance = Date.distantPast
    /// How long position may freeze before live rows go static.
    static let advancingWindowSec = 0.4
    public static let leadInMs: Double = 300

    /// Interleave gap rows before lines whose preceding silence is
    /// ≥ InterludeTiming.minGapMs (incl. before the first line).
    public static func rows(from lines: [LyricLine]) -> [ScrollRow] {
        var out: [ScrollRow] = []
        var prevEnd = 0
        for (i, l) in lines.enumerated() {
            if l.startMs - prevEnd >= InterludeTiming.minGapMs {
                out.append(ScrollRow(lineIndex: nil,
                                     startMs: prevEnd, endMs: l.startMs))
            }
            out.append(ScrollRow(lineIndex: i,
                                 startMs: l.startMs, endMs: l.endMs))
            prevEnd = l.endMs
        }
        return out
    }

    // Manual scroll
    public private(set) var paused = false
    public private(set) var manualDelta: CGFloat = 0
    private var frozenFollow: CGFloat = 0
    private var lastWheel = Date.distantPast

    let heights = HeightsCache()

    // MARK: - Index / shift math (pure where possible)

    /// Current anchor shift: all rows share this target offset; per-row
    /// animation delay creates the cascade. `pad` is the VStack's leading
    /// padding (viewportH/2) — part of each row's natural top.
    func followShift(viewportH: CGFloat, style: KaraokeStyle) -> CGFloat {
        let pad = viewportH / 2
        guard let r = anchorRow else {
            return viewportH * style.activeAnchor - pad }
        return viewportH * style.activeAnchor - pad
            - heights.top(of: r, spacing: style.lineSpacing)
            - heights.height(of: r) / 2
    }

    public func displayedShift(viewportH: CGFloat,
                               style: KaraokeStyle) -> CGFloat {
        (paused ? frozenFollow : followShift(
            viewportH: viewportH, style: style)) + manualDelta
    }

    /// Cascade delay for row i vs the anchored row (AM ripple).
    public func cascadeDelay(for i: Int, style: KaraokeStyle) -> Double {
        guard let a = anchorRow else { return 0 }
        return Double(abs(i - a)) * style.staggerMs / 1000
    }

    /// Whether the current shift change may use the per-row cascade.
    /// True ONLY after a forward line advance (activeIndex +1 during
    /// playback) — every other shift cause (seek, resize, doc change,
    /// manual resume, re-measure) moves all rows with one spring:
    /// staggered delays on a non-forward move let lagging rows overlap
    /// rows that already moved.
    public private(set) var cascade = false
    /// After a layout change the height cache re-measures over a few
    /// frames; a coincident forward advance inside that window would
    /// cascade a LARGE re-anchor shift (rows cross each other), so the
    /// cascade stays suppressed briefly.
    private var cascadeSuppressedUntil = Date.distantPast
    /// Suppression window after a layout change/remeasure (tests may
    /// shorten it).
    var cascadeSuppressSec: TimeInterval = 0.5

    private func suppressCascade() {
        cascade = false
        cascadeSuppressedUntil = Date() + cascadeSuppressSec
    }

    /// Row animation delay for the current shift change.
    public func rowDelay(for i: Int, style: KaraokeStyle) -> Double {
        cascade ? cascadeDelay(for: i, style: style) : 0
    }

    /// Font/width/translation changed ⇒ measured heights are stale.
    /// Re-measure from scratch (one pass) and drop the cascade so the
    /// re-anchor moves every row together.
    public func noteLayoutChange() {
        suppressCascade()
        heights.reset()
    }

    /// A row re-measured mid-layout — kills the cascade so the
    /// correction pass moves all rows together.
    public func noteRemeasure() { suppressCascade() }

    // MARK: - Per-frame update (writes only on change)

    public func update(positionMs: Double, rows: [ScrollRow],
                       lines: [LyricLine]) {
        // Position-advance tracking: a change of >1 ms counts as motion
        // (seeks count too — a remount is correct there anyway).
        if !positionMs.isEqual(to: lastPosSample) {
            if abs(positionMs - lastPosSample) > 1 {
                lastAdvance = Date()
            }
            lastPosSample = positionMs
        }
        let advancing = Date().timeIntervalSince(lastAdvance)
            < Self.advancingWindowSec
        if advancing != positionAdvancing {
            positionAdvancing = advancing
        }
        let pos = Int(positionMs.rounded())
        var newActive = LineLocator.index(at: pos, in: lines)
        // Past the doc end, keep the last line anchored instead of
        // letting everything scroll out of view.
        if newActive == nil, let last = lines.indices.last,
           pos >= lines.last!.startMs { newActive = last }
        // The per-row cascade is valid only for a forward +1 advance;
        // seeks, track changes, first anchors and gap-anchor shifts
        // move all rows together.
        let forwardAdvance = activeIndex != nil
            && newActive == activeIndex! + 1
            && Date() >= cascadeSuppressedUntil
        if newActive != activeIndex { activeIndex = newActive }
        var next: Int?
        if let a = newActive, a + 1 < lines.count { next = a + 1 }
        else if newActive == nil {
            next = lines.indices.first { lines[$0].endMs > pos } }
        if next != nextIndex { nextIndex = next }
        let lead: Int? = next.flatMap {
            Double(lines[$0].startMs) - positionMs <= Self.leadInMs ? $0 : nil }
        if lead != leadInIndex { leadInIndex = lead }
        // Anchor: a gap row containing pos wins; else the active line's.
        var anchor: Int?
        for (r, row) in rows.enumerated()
        where row.isGap && pos >= row.startMs && pos < row.endMs {
            anchor = r
            break
        }
        if anchor == nil, let a = newActive {
            anchor = rows.firstIndex { $0.lineIndex == a }
        }
        if anchor != anchorRow {
            anchorRow = anchor
            cascade = forwardAdvance
        }
    }

    // MARK: - Manual scroll

    public func wheel(deltaY: CGFloat, viewportH: CGFloat,
                      style: KaraokeStyle) {
        suppressCascade()
        if !paused {
            paused = true
            frozenFollow = followShift(
                viewportH: viewportH, style: style) + manualDelta
            manualDelta = 0
        }
        manualDelta += deltaY
        lastWheel = Date()
    }

    /// Resume follow once the wheel has been quiet for manualPauseSec.
    public func maybeResume(style: KaraokeStyle) {
        guard paused,
              Date().timeIntervalSince(lastWheel) > style.manualPauseSec,
              manualDelta != 0 || frozenFollow != 0 else { return }
        paused = false
        frozenFollow = 0
        manualDelta = 0          // animates via the row .animation
        suppressCascade()
    }

    public func reset() {
        activeIndex = nil; nextIndex = nil; leadInIndex = nil
        anchorRow = nil
        paused = false; manualDelta = 0; frozenFollow = 0
        lastWheel = .distantPast
        suppressCascade()
        heights.reset()
    }
}
