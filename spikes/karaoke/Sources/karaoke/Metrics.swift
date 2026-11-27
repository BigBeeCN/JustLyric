import Foundation
import SwiftUI

/// Per-frame metrics: TimelineView callback intervals + time inside draw().
final class Metrics {
    private(set) var frameDates: [Double] = []        // ms, ContinuousClock
    private(set) var drawTimesUs: [Double] = []       // µs inside draw()
    private var lastWall: Double?
    private let t0 = ContinuousClock.now

    func monoMs() -> Double {
        let c = t0.duration(to: .now).components
        return Double(c.seconds) * 1000 + Double(c.attoseconds) / 1e15
    }

    func tick() {
        let now = monoMs()
        if let last = lastWall {
            frameDates.append(now - last)
        }
        lastWall = now
    }

    func recordDraw(us: Double) {
        drawTimesUs.append(us)
    }

    struct Summary {
        var n = 0
        var mean = 0.0, p95 = 0.0, p99 = 0.0, max = 0.0
        var overBudget = 0
    }

    static func summarize(_ vals: [Double], budgetMs: Double? = nil) -> Summary {
        var s = Summary()
        guard !vals.isEmpty else { return s }
        let sorted = vals.sorted()
        s.n = sorted.count
        s.mean = sorted.reduce(0, +) / Double(sorted.count)
        s.p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        s.p99 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
        s.max = sorted.last ?? 0
        if let b = budgetMs {
            s.overBudget = sorted.filter { $0 > b }.count
        }
        return s
    }

    func report(scene: String, refreshRate: Int, seconds: Int) {
        let budget = 1000.0 / Double(max(1, refreshRate)) + 2.0
        let fi = Self.summarize(frameDates, budgetMs: budget)
        let dtUs = Self.summarize(drawTimesUs)
        print("=== STATS scene=\(scene) window=\(seconds)s refresh=\(refreshRate)fps ===")
        print(String(format: "frames n=%d interval mean=%.2fms p95=%.2fms p99=%.2fms max=%.2fms over_budget(%.2fms)=%d(%.1f%%)",
                     fi.n, fi.mean, fi.p95, fi.p99, fi.max, budget, fi.overBudget,
                     fi.n > 0 ? 100.0 * Double(fi.overBudget) / Double(fi.n) : 0))
        print(String(format: "draw() n=%d mean=%.1fus p99=%.1fus max=%.1fus",
                     dtUs.n, dtUs.mean, dtUs.p99, dtUs.max))
    }
}
