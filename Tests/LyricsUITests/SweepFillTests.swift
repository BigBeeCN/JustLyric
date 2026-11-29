import Testing
import SwiftUI
import AppKit
import LyricsKit
@testable import LyricsUI

/// The sweep must fill in SYLLABLE space (one edge per syllable), not
/// per glyph — per-slice rects striped every letter (P3b follow-up).
struct FillWidthsTests {

    @Test func singleRun() {
        #expect(KaraokeRenderer.fillWidths(
            progress: 0.5, runWidths: [100]) == [50])
        #expect(KaraokeRenderer.fillWidths(
            progress: 1, runWidths: [100]) == [100])
        #expect(KaraokeRenderer.fillWidths(
            progress: 0, runWidths: [100]) == [0])
    }

    @Test func splitAcrossTwoRuns() {
        let w: [CGFloat] = [60, 40]
        // p=0.25 → edge at 25pt: inside run 1 only.
        #expect(KaraokeRenderer.fillWidths(
            progress: 0.25, runWidths: w) == [25, 0])
        // p=0.6 → edge at 60pt: run 1 exactly full, run 2 still empty.
        #expect(KaraokeRenderer.fillWidths(
            progress: 0.6, runWidths: w) == [60, 0])
        // p=0.75 → edge at 75pt: run 1 full, 15pt into run 2.
        #expect(KaraokeRenderer.fillWidths(
            progress: 0.75, runWidths: w) == [60, 15])
        // p=1.0 → both full.
        #expect(KaraokeRenderer.fillWidths(
            progress: 1.0, runWidths: w) == [60, 40])
    }

    @Test func zeroWidthRun() {
        #expect(KaraokeRenderer.fillWidths(
            progress: 0.5, runWidths: [50, 0, 50]) == [50, 0, 0])
        #expect(KaraokeRenderer.fillWidths(
            progress: 1.0, runWidths: [50, 0, 50]) == [50, 0, 50])
    }
}

/// Rendering probe: one long syllable at p = 0.5 must paint a single
/// bright region on the left and dim on the right — no alternating
/// bright/dim glyph columns (the per-slice striping bug).
@MainActor
struct SweepFillRenderTests {

    /// Per-column max alpha of the rendered text: sung ≈ 1, dim ≈
    /// dimOpacity, background = 0 (glow disabled in this probe's style).
    private func columnMaxAlpha(_ text: Text,
                                width: CGFloat = 400) -> [Double] {
        var style = KaraokeStyle()
        style.sungGlowOpacity = 0
        style.liftPt = 0
        let view = text
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .textRenderer(KaraokeRenderer(positionMs: 2000, style: style))
            .frame(width: width)
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let cg = r.nsImage?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return [] }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.bitmapData else { return [] }
        let w = rep.pixelsWide, h = rep.pixelsHigh
        var out = [Double](repeating: 0, count: w)
        let stride4 = rep.samplesPerPixel >= 4 ? rep.samplesPerPixel : 4
        for y in 0..<h {
            for x in 0..<w {
                let a = Double(data[y * rep.bytesPerRow + x * stride4 + 3]) / 255
                if a > out[x] { out[x] = a }
            }
        }
        return out
    }

    @Test func singleLongSyllableOneFillEdge() {
        let line = LyricLine(
            startMs: 0, durationMs: 4000,
            text: String(repeating: "a", count: 20),
            syllables: [Syllable(
                text: String(repeating: "a", count: 20),
                startMs: 0, durationMs: 4000)])
        let cols = columnMaxAlpha(karaokeText(line))
        #expect(!cols.isEmpty)
        // Text is centered in the 400 pt frame: ~336 pt wide starting
        // ≈32; fill edge at p=0.5 ≈ 200 pt (+ feather tail).
        let brightCols = cols.enumerated().filter { $0.1 > 0.7 }.map(\.0)
        let dimCols = cols.enumerated().filter { $0.1 > 0.1 && $0.1 <= 0.7 }
            .map(\.0)
        #expect(!brightCols.isEmpty)
        #expect(brightCols.allSatisfy { $0 < 215 })
        #expect(brightCols.max()! > 150)   // the fill is a real region
        // No bright column right of the edge — per-glyph striping would
        // light every glyph's left side across the whole word.
        #expect(!dimCols.isEmpty)
        #expect(dimCols.filter { $0 > 230 }.count > 50)
    }

    @Test func wrappedSyllableFillCrossesLineBreak() {
        // One 30-char syllable wrapping to two visual lines at width
        // 400: p = 0.9 must light all of line 1's portion AND part of
        // the continuation run on line 2 (grouped runs share timing).
        let word = String(repeating: "a", count: 30)
        let line = LyricLine(
            startMs: 0, durationMs: 4000, text: word,
            syllables: [Syllable(text: word, startMs: 0, durationMs: 4000)])
        var style = KaraokeStyle()
        style.sungGlowOpacity = 0
        style.liftPt = 0
        let view = karaokeText(line)
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .textRenderer(KaraokeRenderer(positionMs: 3600, style: style))
            .frame(width: 400)
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let cg = r.nsImage?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { Issue.record("no pixels"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.bitmapData else {
            Issue.record("no pixels"); return
        }
        // Second visual line is the lower half of the image; its run
        // must be partially lit (fill crossed the wrap).
        let h = rep.pixelsHigh, w = rep.pixelsWide
        var brightOnLine2 = 0
        for y in (h * 3 / 4)..<h {
            for x in 0..<(w / 3) {
                if data[y * rep.bytesPerRow + x * 4 + 3] > 180 {
                    brightOnLine2 += 1
                }
            }
        }
        #expect(brightOnLine2 > 50)
    }
}
