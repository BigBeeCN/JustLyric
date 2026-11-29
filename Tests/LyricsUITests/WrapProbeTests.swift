import Testing
import SwiftUI
import LyricsKit
@testable import LyricsUI

/// karaokeText must still WRAP at a bounded width — interpolated Text
/// should lay out identically to a plain Text (multi-line slices in
/// reading order feed the renderer).
@MainActor
struct WrapProbeTests {
    private func renderedHeight(_ text: Text, width: CGFloat) -> CGFloat {
        let v = text.font(.system(size: 30, weight: .bold))
            .frame(width: width)
            .fixedSize()
        let r = ImageRenderer(content: v)
        r.proposedSize = .init(width: width, height: 1000)
        return r.nsImage?.size.height ?? 0
    }

    @Test func karaokeTextWrapsLikePlainText() {
        let long = "this is a very long synthetic lyric line that keeps "
            + "going and going and wraps across three visual lines"
        var syls: [Syllable] = []; var t = 0
        for w in long.split(separator: " ") {
            syls.append(Syllable(text: String(w), startMs: t, durationMs: 300))
            t += 300
            syls.append(Syllable(text: " ", startMs: t, durationMs: 0))
        }
        let line = LyricLine(startMs: 0, durationMs: t, text: long,
                             syllables: syls)
        let plain = renderedHeight(Text(verbatim: long), width: 400)
        let karo = renderedHeight(karaokeText(line), width: 400)
        // Both wrap to multiple lines (~45 pt per visual line at size 30).
        #expect(plain > 90)
        #expect(karo > 90)
    }
}
