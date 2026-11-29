import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
import CoreImage
import CoreImage.CIFilterBuiltins

/// Apple-Music-style ambient backdrop (P3c-3 §2): several slowly
/// rotating/drifting copies of the album artwork — two of them
/// twist-distorted — heavily blurred and saturated, the AM method.
///
/// The twist is a `CITwirlDistortion` baked into per-track variant
/// images once per artwork change (a `.distortionEffect` + Metal path
/// isn't available: SwiftPM won't compile .metal in this package and
/// `Bundle.module` doesn't exist for the target — CI gets the same
/// swirl with zero per-frame shader cost).
///
/// Everything composes at `canvas` ≈ 128 pt inside a `.drawingGroup`,
/// then the rasterized image scales up to the window, so the whole
/// effect costs a 128² raster at ≤30 Hz — nearly nothing.
///
/// Fallbacks: no artwork ⇒ the old MeshGradient path; `enabled=false`
/// ⇒ flat dark (stats A/B).
public struct AmbientBackground: View {
    /// Album artwork — drives the copies+twist path when present.
    public var artwork: NSImage?
    /// Palette for the MeshGradient fallback.
    public var colors: [PaletteExtractor.SRGB]
    /// Set false to render a plain dark background (stats A/B).
    public var enabled = true

    /// Compose raster side (pt) — blur hides the low resolution.
    nonisolated static let canvas: CGFloat = 128
    /// Variant render size (px) — ~2× the largest copy's raster.
    nonisolated static let variantPx: CGFloat = 512

    @State private var variants: [NSImage]?

    public init(artwork: NSImage? = nil,
                colors: [PaletteExtractor.SRGB],
                enabled: Bool = true) {
        self.artwork = artwork
        self.colors = colors
        self.enabled = enabled
    }

    public var body: some View {
        Group {
            if enabled, let variants {
                artworkBackground(images: variants)
            } else if enabled {
                meshBackground
            } else {
                Color(white: 0.10)
            }
        }
        // Bake twist-distorted copies off the main actor on artwork
        // change; nil artwork clears back to the mesh.
        .task(id: artwork.map(ObjectIdentifier.init)) {
            if let artwork {
                variants = await Self.makeVariants(image: artwork)
            } else {
                variants = nil
            }
        }
    }

    // MARK: - AM path: artwork copies + blur, rendered small

    /// Per-copy spec: which variant image, scale × canvas, center
    /// (0–1 fractions), turn period in seconds (sign = direction),
    /// positional-drift phase.
    private static let copies: [
        (img: Int, scale: CGFloat, cx: CGFloat, cy: CGFloat,
         period: Double, drift: Double)] = [
        (0, 1.25, 0.28, 0.30,  70, 0.0),
        (1, 1.55, 0.74, 0.28, -95, 1.3),
        (0, 1.75, 0.26, 0.74,  60, 2.7),
        (1, 2.00, 0.70, 0.72, -120, 4.1),
    ]

    private func artworkBackground(images: [NSImage]) -> some View {
        GeometryReader { geo in
            let k = max(geo.size.width, geo.size.height)
                / Self.canvas * 1.05
            TimelineView(.periodic(from: .now, by: 1.0 / 30)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<Self.copies.count, id: \.self) { i in
                        copy(image: images[Self.copies[i].img],
                             index: i, t: t)
                    }
                }
                .frame(width: Self.canvas, height: Self.canvas)
                .clipped()
                .blur(radius: 22)
                .saturation(1.3)
                .drawingGroup()
                .scaleEffect(k, anchor: .center)
                // 1 s crossfade on artwork change — a new variant set
                // gets a new identity, so the raster fades out/in.
                .id(ObjectIdentifier(images[0]))
                .transition(.opacity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .overlay(Color.black.opacity(0.30))
        .animation(.easeInOut(duration: 1.0),
                   value: ObjectIdentifier(images[0]))
    }

    /// One artwork copy: oversized, slowly rotated, drifting. Copies
    /// using variant 1 carry the baked twist.
    private func copy(image: NSImage, index i: Int,
                      t: Double) -> some View {
        let spec = Self.copies[i]
        let side = Self.canvas * spec.scale
        let angle = Angle(degrees: 360 * t / spec.period)
        let dx = 6 * sin(t / 23 + spec.drift)
        let dy = 6 * cos(t / 29 + spec.drift * 1.7)
        return Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .rotationEffect(angle)
            .position(x: spec.cx * Self.canvas + dx,
                      y: spec.cy * Self.canvas + dy)
    }

    /// [0] = plain artwork, [1] = twirl-distorted — each rendered once
    /// at `variantPx`. AM's swirl: coordinates rotate around an offset
    /// point by an angle that falls off with radius.
    private nonisolated static func makeVariants(
        image: NSImage
    ) async -> [NSImage] {
        await Task.detached(priority: .userInitiated) {
            guard let cg = image.cgImage(
                forProposedRect: nil, context: nil, hints: nil)
            else { return [image] }
            let ctx = CIContext()
            let src = CIImage(cgImage: cg)
            // Render once at variantPx × variantPx so downstream layers
            // stay cheap; center/radius are fractions of that extent.
            let side = min(src.extent.width, src.extent.height)
            let sq = src.transformed(by: CGAffineTransform(
                translationX: -src.extent.minX, y: -src.extent.minY))
            let scaled = sq.transformed(by: CGAffineTransform(
                scaleX: variantPx / side, y: variantPx / side))
            func render(_ ci: CIImage) -> NSImage {
                let r = ci.extent
                guard let out = ctx.createCGImage(
                    ci, from: r) else { return image }
                return NSImage(cgImage: out,
                               size: NSSize(width: r.width,
                                            height: r.height))
            }
            let twirl = CIFilter(name: "CITwirlDistortion")
            twirl?.setValue(scaled, forKey: kCIInputImageKey)
            twirl?.setValue(CIVector(
                x: variantPx * 0.62, y: variantPx * 0.40),
                forKey: kCIInputCenterKey)
            twirl?.setValue(variantPx * 0.9,
                            forKey: kCIInputRadiusKey)
            twirl?.setValue(2.2, forKey: kCIInputAngleKey)
            let twisted = twirl?.outputImage.map(render) ?? image
            return [render(scaled), twisted]
        }.value
    }

    // MARK: - MeshGradient fallback (pre-P3c-3 background)

    private var meshBackground: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 24)) { tl in
            MeshGradient(
                width: 3, height: 3,
                points: Self.points(
                    at: tl.date.timeIntervalSinceReferenceDate),
                colors: Self.nine(from: colors))
        }
        .blur(radius: 90)
        .overlay(Color.black.opacity(0.28))
        .animation(.easeInOut(duration: 1.0), value: colors)
    }

    /// 9 control points of a 3×3 grid, edges fixed (so the mesh always
    /// covers the rect), interior + edge-mid points drift on slow
    /// incommensurate sinusoids (~0.04–0.07 Hz → ~15–25 s cycles).
    static func points(at t: Double) -> [SIMD2<Float>] {
        // Base 3×3 grid, row-major.
        let base: [SIMD2<Float>] = [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.5, 0.5], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1]]
        var pts = base
        // Free points: 4 edge-mids + center. Corners stay pinned.
        let free = [1, 3, 4, 5, 7]
        for (n, i) in free.enumerated() {
            let fx = Float(n) * 1.37 + 0.4
            let fy = Float(n) * 2.11 + 1.1
            let dx = 0.10 * sin(t * (0.05 + 0.013 * Double(n)) + Double(fx))
            let dy = 0.10 * cos(t * (0.04 + 0.011 * Double(n)) + Double(fy))
            pts[i] = [
                min(1.15, max(-0.15, base[i].x + Float(dx))),
                min(1.15, max(-0.15, base[i].y + Float(dy)))]
        }
        return pts
    }

    /// Expand 4 palette colors to 9 mesh colors — a deterministic
    /// rotation so every color appears and neighbours differ.
    static func nine(from c: [PaletteExtractor.SRGB]) -> [Color] {
        let four: [PaletteExtractor.SRGB] =
            c.count >= 4 ? Array(c.prefix(4))
            : PaletteExtractor.fallback
        let order = [0, 1, 2, 3, 1, 0, 2, 3, 0]   // checkerboard-ish mix
        return order.map {
            let s = four[$0]
            return Color(red: s.r, green: s.g, blue: s.b)
        }
    }
}
