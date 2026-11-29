import Foundation
import AppKit

/// Rolling frame metrics (P3a §4): TimelineView tick intervals + time
/// inside TextRenderer.draw(). Shared by the HUD and the Playground.
/// NOT @Observable — tick/recordDraw run every frame; observers must not
/// be invalidated per frame. Views poll `refresh()`/`hudLine` ~1 Hz.
@MainActor
public enum DisplayMetrics {
    /// Frame budget comes from the window's screen (P3a §3): this Mac's
    /// panel runs at ~120 Hz, so a fixed 18.67 ms budget is wrong.
    public static var refreshHz: Double {
        let hz = (NSApp.mainWindow?.screen ?? NSScreen.main)?
            .maximumFramesPerSecond ?? 60
        return Double(max(30, hz))
    }
}

public final class FrameStats: @unchecked Sendable {
    /// Warm-up: samples before this aren't counted toward budgets.
    public static let warmupFrames = 30

    private var lastTick: CFAbsoluteTime?
    private var tickIntervals: [Double] = []   // ms
    private var drawTimes: [Double] = []       // µs
    private var tickCount = 0

    public private(set) var frames = 0
    public private(set) var fps = 0.0
    public private(set) var intervalP50Ms = 0.0
    public private(set) var intervalP99Ms = 0.0
    public private(set) var intervalMeanMs = 0.0
    /// Intervals > 1.5 × the screen's frame period.
    public private(set) var droppedCount = 0
    public private(set) var droppedPct = 0.0
    public private(set) var drawMeanUs = 0.0
    public private(set) var drawP99Us = 0.0
    /// Static-row body evaluations since the last refresh() — should be
    /// ~0/s steady-state; used to confirm only the live row re-renders.
    public private(set) var rowEvals = 0
    private var lastRefreshAt = CFAbsoluteTimeGetCurrent()

    public init() {}

    /// TimelineView tick (records inter-frame interval).
    public func tick() {
        tickCount += 1
        let now = CFAbsoluteTimeGetCurrent() * 1000
        if let last = lastTick {
            if tickCount > Self.warmupFrames {
                tickIntervals.append(now - last)
                if tickIntervals.count > 7200 { tickIntervals.removeFirst() }
            }
        }
        lastTick = now
        frames += 1
    }

    /// Called inside draw() with elapsed µs.
    public func recordDraw(us: Double) {
        if tickCount > Self.warmupFrames {
            drawTimes.append(us)
            if drawTimes.count > 7200 { drawTimes.removeFirst() }
        }
    }

    /// Called by a non-live row during body evaluation.
    public func noteRowEval() { rowEvals += 1 }

    /// Refresh the published summaries (call ~1 Hz from the UI). The
    /// frame budget comes from the screen's real refresh rate, not a
    /// hard-coded 60 Hz.
    public func refresh(refreshHz: Double) {
        let period = 1000.0 / max(1, refreshHz)
        let budget = period * 1.5
        let s = tickIntervals.sorted()
        if !s.isEmpty {
            intervalMeanMs = s.reduce(0, +) / Double(s.count)
            intervalP50Ms = s[min(s.count - 1,
                                  Int(Double(s.count) * 0.50))]
            intervalP99Ms = s[min(s.count - 1,
                                  Int(Double(s.count) * 0.99))]
            droppedCount = s.filter { $0 > budget }.count
            droppedPct = 100 * Double(droppedCount) / Double(s.count)
            fps = 1000 / max(0.01, intervalMeanMs)
        }
        let d = drawTimes.sorted()
        if !d.isEmpty {
            drawMeanUs = d.reduce(0, +) / Double(d.count)
            drawP99Us = d[min(d.count - 1, Int(Double(d.count) * 0.99))]
        }
        let dt = CFAbsoluteTimeGetCurrent() - lastRefreshAt
        lastRefreshAt = CFAbsoluteTimeGetCurrent()
        rowEvalsPerSec = dt > 0 ? Double(rowEvals) / dt : 0
        rowEvals = 0
    }

    public private(set) var rowEvalsPerSec = 0.0

    /// One-line summary for HUD.
    public var hudLine: String {
        String(format: "%.0ffps p50=%.1f p99=%.1f d=%d(%.2f%%) dµs=%.0f/%.0f ev=%.0f/s",
               fps, intervalP50Ms, intervalP99Ms,
               droppedCount, droppedPct, drawMeanUs, drawP99Us,
               rowEvalsPerSec)
    }
}
