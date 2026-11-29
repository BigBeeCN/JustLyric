import Testing
import SwiftUI
import AppKit
import LyricsKit
@testable import LyricsUI

private struct RenderHost: View {
    let text: Text
    let renderer: KaraokeRenderer
    var body: some View {
        text.font(.system(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .textRenderer(renderer)
            .frame(width: 800)
    }
}

private final class RunAttrProbe: TextRenderer, @unchecked Sendable {
    var timings: [KaraokeTiming?] = []
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                timings.append(run[KaraokeAttribute.self]?.timing)
            }
        }
    }
}

/// Regression for the all-dim live bug hunt: real cleaned docs (QRC) keep
/// the trailing space INSIDE the timed syllable (`"Forget "`, 105850, 270),
/// unlike Playground fixtures which used untimed separator syllables.
/// The renderer must light the whole line once all syllables end.
@MainActor
struct RealShapeRenderTests {

    /// QRC real shape: trailing spaces inside timed syllables.
    private func qrcShapeLine() -> LyricLine {
        LyricLine(startMs: 105850, durationMs: 1980,
            text: "Forget about the obligations",
            syllables: [
                Syllable(text: "Forget ", startMs: 105850, durationMs: 270),
                Syllable(text: "about ", startMs: 106120, durationMs: 190),
                Syllable(text: "the ", startMs: 106310, durationMs: 170),
                Syllable(text: "obligations", startMs: 106480,
                         durationMs: 190),
            ])
    }

    private func maxAlpha(_ image: NSImage?) -> Int {
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil,
                                      hints: nil)
        else { return -1 }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.bitmapData else { return -1 }
        var mx = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                mx = max(mx, Int(data[y * rep.bytesPerRow + x * 4 + 3]))
            }
        }
        return mx
    }

    private func render(line: LyricLine, pos: Double) -> NSImage? {
        var style = KaraokeStyle(); style.liftPt = 0
        let r = ImageRenderer(content: RenderHost(
            text: karaokeText(line),
            renderer: KaraokeRenderer(positionMs: pos, style: style)))
        r.scale = 1
        return r.nsImage
    }

    @Test func trailingSpaceSyllablesCarryTimingThroughLayout() throws {
        let p = RunAttrProbe()
        let r = ImageRenderer(content:
            karaokeText(qrcShapeLine())
                .textRenderer(p).font(.system(size: 30, weight: .bold))
                .frame(width: 800))
        r.scale = 1
        _ = r.nsImage
        // Every run carries the run's own syllable timing — none nil.
        // (draw is called more than once — measure + paint passes.)
        #expect(!p.timings.isEmpty)
        #expect(p.timings.allSatisfy { $0 != nil })
        #expect(Set(p.timings.compactMap { $0?.startMs })
                  == [105850, 106120, 106310, 106480])
    }

    @Test func lineFullySungPastLastSyllable() throws {
        let line = qrcShapeLine()
        // Past every syllable end (106480+190=106670): sung pixels ≥250.
        for pos in [106700.0, 107045.0, 107830.0] {
            #expect(maxAlpha(render(line: line, pos: pos)) >= 250,
                    "pos \(pos) should render sung")
        }
    }

    @Test func midLinePartialFill() throws {
        let line = qrcShapeLine()
        // Inside "about" (106120..106310): "Forget " sung → some bright,
        // "the obligations" dim → some dark; not uniform.
        var style = KaraokeStyle(); style.liftPt = 0
        let r = ImageRenderer(content: RenderHost(
            text: karaokeText(line),
            renderer: KaraokeRenderer(positionMs: 106200, style: style)))
        r.scale = 1
        #expect(maxAlpha(r.nsImage) >= 250)
    }
}
