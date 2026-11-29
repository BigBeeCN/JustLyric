import Testing
import SwiftUI
import LyricsKit
@testable import LyricsUI

/// P3a gate probe: `Text("\(seg)")` interpolation must preserve
/// `.customAttribute` so run slices still carry per-syllable timing —
/// otherwise the renderer has no per-slice channel on macOS 26
/// (Text + Text is deprecated).
private final class Probe: TextRenderer, @unchecked Sendable {
    var slices: [(String, KaraokeTiming?)] = []
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                for slice in run {
                    slices.append((String(describing: slice),
                                   slice[KaraokeAttribute.self]?.timing))
                    context.draw(slice)
                }
            }
        }
    }
}

@MainActor
struct TextInterpolationTests {

    private func renderedSlices(_ text: Text) -> [KaraokeTiming?] {
        let probe = Probe()
        let r = ImageRenderer(content:
            text.textRenderer(probe)
                .font(.system(size: 20))
                .frame(width: 400))
        r.scale = 1
        _ = r.nsImage            // forces a render pass → draw() runs
        return probe.slices.map(\.1)
    }

    @Test func interpolationPreservesAttributes() throws {
        let line = LyricLine(
            startMs: 0, durationMs: 1000, text: "hello world",
            syllables: [
                Syllable(text: "hello ", startMs: 0, durationMs: 500),
                Syllable(text: "world", startMs: 500, durationMs: 500),
            ])
        let timings = try #require(renderedSlices(karaokeText(line)))
        // Every slice must carry the attribute (not just survive as runs).
        let attrs = timings.compactMap { $0 }
        #expect(attrs.count == timings.count && !timings.isEmpty)
        #expect(attrs.contains(KaraokeTiming(startMs: 0, durationMs: 500)))
        #expect(attrs.contains(KaraokeTiming(startMs: 500, durationMs: 500)))
    }

    @Test func plainTextSlicesHaveNoAttribute() throws {
        let probe = Probe()
        let r = ImageRenderer(content:
            Text(verbatim: "plain").textRenderer(probe)
                .font(.system(size: 20)).frame(width: 400))
        _ = r.nsImage
        #expect(!probe.slices.isEmpty)
        #expect(probe.slices.allSatisfy { $0.1 == nil })
    }
}
