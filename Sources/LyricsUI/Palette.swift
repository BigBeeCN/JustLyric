import Foundation
import AppKit

/// Dominant-color palette for the ambient background (P3b §2).
/// Downsample → Lab k-means (k=5, fixed seed, deterministic) → drop
/// near-black/near-white clusters when alternatives exist → 4 colors
/// sorted by population, adjusted for a dark backdrop
/// (brightness ~0.25–0.65, saturation boosted).
public enum PaletteExtractor {

    /// Deterministic fallback when there is no artwork / no usable
    /// cluster — a neutral dark slate, NOT black (a black bg reads as
    /// "no background").
    public static let fallback: [SRGB] = [
        SRGB(r: 0.26, g: 0.28, b: 0.34),   // luma ≈ 0.28
        SRGB(r: 0.22, g: 0.24, b: 0.32),   // luma ≈ 0.24
        SRGB(r: 0.30, g: 0.28, b: 0.33),   // luma ≈ 0.29
        SRGB(r: 0.23, g: 0.25, b: 0.31)]   // luma ≈ 0.25

    public struct SRGB: Sendable, Equatable {
        public var r, g, b: Double   // 0…1
        public init(r: Double, g: Double, b: Double) {
            self.r = r; self.g = g; self.b = b }
        public var brightness: Double {
            // Rec. 709-ish luma for ordering/clamping purposes.
            0.2126 * r + 0.7152 * g + 0.0722 * b
        }
    }

    /// Downsample to `size`×`size` RGBA8. Returns nil on failure.
    static func pixels(_ img: NSImage, size: Int = 32) -> [UInt8]? {
        guard let cg = img.cgImage(forProposedRect: nil,
                                   context: nil, hints: nil)
        else { return nil }
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: size * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let data = ctx.data else { return nil }
        return [UInt8](UnsafeBufferPointer(
            start: data.assumingMemoryBound(to: UInt8.self),
            count: size * size * 4))
    }

    // MARK: - Lab conversion (D65, sRGB)

    struct Lab { var l, a, b: Double }

    static func lab(_ p: SRGB) -> Lab {
        func lin(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(p.r), g = lin(p.g), b = lin(p.b)
        // XYZ (D65)
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        func f(_ t: Double) -> Double {
            t > 0.008856 ? pow(t, 1.0 / 3) : 7.787 * t + 16.0 / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return Lab(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    static func srgb(_ lab: Lab) -> SRGB {
        let fy = (lab.l + 16) / 116
        let fx = fy + lab.a / 500
        let fz = fy - lab.b / 200
        func inv(_ t: Double) -> Double {
            let t3 = t * t * t
            return t3 > 0.008856 ? t3 : (t - 16.0 / 116) / 7.787 }
        let x = inv(fx) * 0.95047, y = inv(fy), z = inv(fz) * 1.08883
        func gam(_ c: Double) -> Double {
            c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        return SRGB(
            r: min(1, max(0, gam(3.2405 * x - 1.5371 * y - 0.4985 * z))),
            g: min(1, max(0, gam(-0.9693 * x + 1.8760 * y + 0.0416 * z))),
            b: min(1, max(0, gam(0.0556 * x - 0.2040 * y + 1.0572 * z))))
    }

    // Deterministic PRNG — same seed ⇒ same palette every time.
    struct SplitMix64 {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z = z ^ (z >> 31)
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    /// k-means over Lab pixels; returns (centers, populations) sorted by
    /// population desc, with near-black/near-white centers removed while
    /// alternatives remain. Deterministic (seed 0xC0FFEE, 12 iters).
    static func kmeans(_ labs: [Lab], k: Int = 5, iters: Int = 12,
                       seed: UInt64 = 0xC0FFEE)
        -> [(center: Lab, count: Int)] {
        guard !labs.isEmpty else { return [] }
        var rng = SplitMix64(state: seed)
        var centers = (0..<k).map { _ in
            labs[Int(rng.next() * Double(labs.count))] }
        var assign = [Int](repeating: 0, count: labs.count)
        for _ in 0..<iters {
            for (i, p) in labs.enumerated() {
                var best = 0, bd = Double.greatestFiniteMagnitude
                for (c, ctr) in centers.enumerated() {
                    let dl = p.l - ctr.l
                    let da = p.a - ctr.a
                    let db = p.b - ctr.b
                    let d = dl * dl + da * da + db * db
                    if d < bd { bd = d; best = c }
                }
                assign[i] = best
            }
            var sums = [Lab](repeating: Lab(l: 0, a: 0, b: 0), count: k)
            var cnt = [Int](repeating: 0, count: k)
            for (i, p) in labs.enumerated() {
                sums[assign[i]].l += p.l; sums[assign[i]].a += p.a
                sums[assign[i]].b += p.b; cnt[assign[i]] += 1
            }
            for c in 0..<k where cnt[c] > 0 {
                centers[c] = Lab(l: sums[c].l / Double(cnt[c]),
                                 a: sums[c].a / Double(cnt[c]),
                                 b: sums[c].b / Double(cnt[c]))
            }
        }
        var cnt = [Int](repeating: 0, count: k)
        for a in assign { cnt[a] += 1 }
        var out: [(center: Lab, count: Int)] = (0..<k)
            .map { (i: Int) in (centers[i], cnt[i]) }
            .sorted { $0.count > $1.count }
        // Drop near-black (L<12) / near-white (L>93) while ≥2 remain.
        while out.count > 2,
              let last = out.last,
              last.center.l < 12 || last.center.l > 93 {
            out.removeLast()
        }
        return out
    }

    /// Adjust a cluster center for the dark backdrop: brightness into
    /// 0.25…0.65, saturation boosted ×1.25.
    static func adjust(_ c: SRGB) -> SRGB {
        let h = c.brightness
        guard h > 0.001 else { return SRGB(r: 0.30, g: 0.30, b: 0.34) }
        let target = min(0.65, max(0.25, h))
        var scaled = SRGB(r: c.r * target / h,
                          g: c.g * target / h,
                          b: c.b * target / h)
        // Saturation boost: scale chroma around the brightness pivot.
        let m = (scaled.r + scaled.g + scaled.b) / 3
        scaled.r = min(1, max(0, m + (scaled.r - m) * 1.25))
        scaled.g = min(1, max(0, m + (scaled.g - m) * 1.25))
        scaled.b = min(1, max(0, m + (scaled.b - m) * 1.25))
        return scaled
    }

    /// Full pipeline: NSImage → 4 adjusted colors (fallback-safe).
    public static func colors(from img: NSImage?) -> [SRGB] {
        guard let img,
              let px = pixels(img) else { return fallback }
        var labs: [Lab] = []
        labs.reserveCapacity(px.count / 4)
        for i in stride(from: 0, to: px.count, by: 4) {
            // Skip fully transparent pixels.
            guard px[i + 3] > 24 else { continue }
            labs.append(lab(SRGB(r: Double(px[i]) / 255,
                                 g: Double(px[i + 1]) / 255,
                                 b: Double(px[i + 2]) / 255)))
        }
        guard !labs.isEmpty else { return fallback }
        let kept = kmeans(labs)
            .filter { $0.count > labs.count / 100 }   // ≥1% population
        // Every usable cluster near-black/near-white ⇒ no real palette.
        guard !kept.isEmpty,
              kept.contains(where: {
                  $0.center.l >= 12 && $0.center.l <= 93 })
        else { return fallback }
        var clusters = kept.map { adjust(srgb($0.center)) }
        while clusters.count < 4 { clusters.append(clusters.last!) }
        return Array(clusters.prefix(4))
    }
}
