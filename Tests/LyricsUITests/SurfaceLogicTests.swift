import Testing
import Foundation
@testable import LyricsUI
import LyricsKit

// MARK: - OverlayGate truth table

@Suite("OverlayGate")
struct OverlayGateTests {
    @Test func truthTable() {
        // surface off ⇒ never
        #expect(!OverlayGate.shouldShow(surfaceOn: false, hasLyrics: true,
                                      playing: true, hideWhenPaused: false))
        // no lyrics ⇒ never
        #expect(!OverlayGate.shouldShow(surfaceOn: true, hasLyrics: false,
                                      playing: true, hideWhenPaused: false))
        // playing + hideWhenPaused ⇒ show
        #expect(OverlayGate.shouldShow(surfaceOn: true, hasLyrics: true,
                                      playing: true, hideWhenPaused: true))
        // paused + hideWhenPaused ⇒ hide
        #expect(!OverlayGate.shouldShow(surfaceOn: true, hasLyrics: true,
                                       playing: false, hideWhenPaused: true))
        // paused + !hideWhenPaused ⇒ show
        #expect(OverlayGate.shouldShow(surfaceOn: true, hasLyrics: true,
                                      playing: false, hideWhenPaused: false))
    }
}

// MARK: - CurrentLineModel index math

@Suite("CurrentLineModel")
struct CurrentLineModelTests {
    private func lines() -> [LyricLine] {
        [LyricLine(startMs: 1000, durationMs: 2000, text: "one"),
         LyricLine(startMs: 5000, durationMs: 2000, text: "two"),
         LyricLine(startMs: 9000, durationMs: 2000, text: "three")]
    }

    @Test func beforeFirst() {
        let ls = lines()
        #expect(CurrentLineModel.index(at: 0, in: ls) == nil)
        #expect(CurrentLineModel.index(at: 999, in: ls) == nil)
    }

    @Test func withinAndBetweenLines() {
        let ls = lines()
        #expect(CurrentLineModel.index(at: 1000, in: ls) == 0)
        #expect(CurrentLineModel.index(at: 2999, in: ls) == 0)
        // Between lines: previous line stays current until next starts.
        #expect(CurrentLineModel.index(at: 4000, in: ls) == 0)
        #expect(CurrentLineModel.index(at: 4999, in: ls) == 0)
        #expect(CurrentLineModel.index(at: 5000, in: ls) == 1)
        #expect(CurrentLineModel.index(at: 11000, in: ls) == 2)
        #expect(CurrentLineModel.index(at: 99999, in: ls) == 2)
    }

    @MainActor @Test func updatePublishesCurrentAndNext() async {
        let m = CurrentLineModel()
        let ls = lines()
        m.update(positionMs: 0, lines: ls)
        #expect(m.current == nil)
        #expect(m.next == ls[0])
        #expect(m.index == nil)

        m.update(positionMs: 5500, lines: ls)
        #expect(m.current == ls[1])
        #expect(m.next == ls[2])
        #expect(m.index == 1)

        m.update(positionMs: 20000, lines: ls)
        #expect(m.current == ls[2])
        #expect(m.next == nil)
        #expect(m.index == 2)
    }

    @MainActor @Test func attachLoopsAndDetach() async throws {
        let m = CurrentLineModel()
        let ls = lines()
        var pos = 0.0
        m.attach(lines: ls) { pos }
        try await Task.sleep(for: .milliseconds(80))
        #expect(m.current == nil && m.next == ls[0])
        pos = 1200
        try await Task.sleep(for: .milliseconds(80))
        #expect(m.index == 0)
        m.detach()
        #expect(m.current == nil && m.next == nil && m.index == nil)
    }
}

// MARK: - MenuBarMarquee

@Suite("MenuBarMarquee")
struct MenuBarMarqueeTests {
    private func wordLine() -> LyricLine {
        LyricLine(startMs: 0, durationMs: 4000, text: "a b",
                  syllables: [
                    Syllable(text: "a", startMs: 0, durationMs: 1000),
                    Syllable(text: " ", startMs: 1000, durationMs: 0),
                    Syllable(text: "b", startMs: 1000, durationMs: 1000)])
    }

    @Test func fillFraction() {
        let l = wordLine()
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: -1) == 0)
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: 0) == 0)
        // Half the first syllable ⇒ quarter of timed span.
        let mid = MenuBarMarquee.fillFraction(line: l, positionMs: 500)
        #expect(abs(mid - 0.25) < 0.001)
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: 2000) == 1)
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: 9999) == 1)
    }

    @Test func fillFractionLineLevel() {
        // Line-level doc: no timed syllables; the fill ramps over
        // KaraokeStyle.lineFadeMs like the renderer's whole-line fade.
        let l = LyricLine(startMs: 0, durationMs: 2000, text: "line")
        let ramp: (Double) -> Double = { min(1, max(0, $0 / 200)) }
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: 0,
                                            lineFill: ramp) == 0)
        let f = MenuBarMarquee.fillFraction(line: l, positionMs: 100,
                                            lineFill: ramp)
        #expect(abs(f - 0.5) < 0.001)
        #expect(MenuBarMarquee.fillFraction(line: l, positionMs: 5000) == 1)
    }

    @Test func marqueeOffset() {
        // Short line ⇒ no scroll.
        #expect(MenuBarMarquee.offset(fillX: 50, textWidth: 100,
                                     viewportWidth: 200) == 0)
        // Long line: edge centers at 60 % of viewport.
        let o = MenuBarMarquee.offset(fillX: 400, textWidth: 800,
                                    viewportWidth: 360)
        #expect(abs(o - (400 - 0.6 * 360)) < 0.001)
        // Clamped to [0, textWidth − viewport].
        #expect(MenuBarMarquee.offset(fillX: 10, textWidth: 800,
                                     viewportWidth: 360) == 0)
        #expect(MenuBarMarquee.offset(fillX: 799, textWidth: 800,
                                     viewportWidth: 360) == 440)
    }

    @Test func displayWidthClamp() {
        #expect(MenuBarMarquee.displayWidth(textWidth: 100,
                                           maxWidth: 360) == 100)
        #expect(MenuBarMarquee.displayWidth(textWidth: 800,
                                           maxWidth: 360) == 360)
    }
}
