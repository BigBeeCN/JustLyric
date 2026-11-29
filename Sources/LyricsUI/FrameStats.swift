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
    // Ring + histogram per metric — refresh() must not sort the whole
    // window every poll (measured: 2×7 200-element sorts every 500 ms
    // on the main actor were a hitch source).
    private var intervalRing: [Double] = []    // ms
    private var intervalSum = 0.0
    /// 0.5 ms buckets; index 399 = ≥199.5 ms.
    private var intervalBuckets = [Int](repeating: 0, count: 400)
    private var drawRing: [Double] = []        // µs
    private var drawSum = 0.0
    /// 25 µs buckets; index 399 = ≥10 ms.
    private var drawBuckets = [Int](repeating: 0, count: 400)
    private var tickCount = 0

    public private(set) var frames = 0
    public private(set) var fps = 0.0
    public private(set) var intervalP50Ms = 0.0
    public private(set) var intervalP99Ms = 0.0
    public private(set) var intervalMeanMs = 0.0
    /// Hitches: intervals > 20 ms — a fixed budget since the panel's
    /// adaptive refresh makes screen-reported Hz misleading (P3b §8).
    public private(set) var hitchCount = 0
    public private(set) var hitchPct = 0.0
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
                let iv = now - last
                intervalRing.append(iv)
                intervalSum += iv
                intervalBuckets[min(399, Int(iv * 2))] += 1
                if intervalRing.count > 7200 {
                    let old = intervalRing.removeFirst()
                    intervalSum -= old
                    intervalBuckets[min(399, Int(old * 2))] -= 1
                }
            }
        }
        lastTick = now
        frames += 1
    }

    /// Called inside draw() with elapsed µs.
    public func recordDraw(us: Double) {
        if tickCount > Self.warmupFrames {
            drawRing.append(us)
            drawSum += us
            drawBuckets[min(399, Int(us / 25))] += 1
            if drawRing.count > 7200 {
                let old = drawRing.removeFirst()
                drawSum -= old
                drawBuckets[min(399, Int(old / 25))] -= 1
            }
        }
    }

    /// Called by a non-live row during body evaluation.
    public func noteRowEval() { rowEvals += 1 }

    /// Refresh the published summaries (call ~1 Hz from the UI). The
    /// frame budget comes from the screen's real refresh rate, not a
    /// hard-coded 60 Hz.
    /// Bucket index for the q-th percentile (cumulative walk, O(400)).
    private func percentileIndex(_ buckets: [Int], _ q: Double,
                                 total: Int) -> Int {
        var cum = 0
        let target = Int(Double(total) * q)
        for (i, c) in buckets.enumerated() {
            cum += c
            if cum > target { return i }
        }
        return buckets.count - 1
    }

    public func refresh(refreshHz: Double) {
        let n = intervalRing.count
        if n > 0 {
            intervalMeanMs = intervalSum / Double(n)
            intervalP50Ms = Double(percentileIndex(
                intervalBuckets, 0.50, total: n)) / 2
            intervalP99Ms = Double(percentileIndex(
                intervalBuckets, 0.99, total: n)) / 2
            // Hitch = interval > 20 ms ⇒ bucket index ≥ 41.
            hitchCount = intervalBuckets[41...].reduce(0, +)
            hitchPct = 100 * Double(hitchCount) / Double(n)
            fps = 1000 / max(0.01, intervalMeanMs)
        }
        let dn = drawRing.count
        if dn > 0 {
            drawMeanUs = drawSum / Double(dn)
            drawP99Us = Double(percentileIndex(
                drawBuckets, 0.99, total: dn)) * 25
        }
        let dt = CFAbsoluteTimeGetCurrent() - lastRefreshAt
        lastRefreshAt = CFAbsoluteTimeGetCurrent()
        rowEvalsPerSec = dt > 0 ? Double(rowEvals) / dt : 0
        rowEvals = 0
    }

    public private(set) var rowEvalsPerSec = 0.0

    /// One-line summary for HUD.
    public var hudLine: String {
        String(format: "%.0ffps p50=%.1f p99=%.1f hitches=%d(%.2f%%) dµs=%.0f/%.0f ev=%.0f/s",
               fps, intervalP50Ms, intervalP99Ms,
               hitchCount, hitchPct, drawMeanUs, drawP99Us,
               rowEvalsPerSec)
    }
}
