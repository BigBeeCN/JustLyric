import Testing
import Foundation
@testable import LyricsUI

/// P3c-1 adaptive layout math: wide threshold, panel-width clamp,
/// lyric-column font auto-size.
struct MainLayoutTests {

    @Test func wideThreshold() {
        #expect(MainLayout.isWide(windowWidth: 899) == false)
        #expect(MainLayout.isWide(windowWidth: 900))
        #expect(MainLayout.isWide(windowWidth: 1400))
    }

    @Test func panelWidthClamp() {
        // Wide mode starts at 900 → 0.38·W ≥ 342, so the 320 floor
        // never binds inside the threshold; the 460 cap does.
        #expect(MainLayout.leftPanelWidth(windowWidth: 900) == 342)
        #expect(MainLayout.leftPanelWidth(windowWidth: 1000) == 380)
        #expect(MainLayout.leftPanelWidth(windowWidth: 700) == 0)  // narrow
        #expect(MainLayout.leftPanelWidth(windowWidth: 1300) == 460)
    }

    @Test func lyricColumnWidth() {
        #expect(MainLayout.lyricColumnWidth(windowWidth: 900) == 558)
        #expect(MainLayout.lyricColumnWidth(windowWidth: 760) == 760)
    }

    @Test func fontScalesWithColumn() {
        // Reference width → base size; narrower → smaller, wider → larger.
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 560) == 30)
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 1120) == 56)
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 280) == 20)
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 900) > 30)
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 400) < 30)
    }

    @Test func fontClamp() {
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 2000) == 56)
        #expect(MainLayout.lyricFontSize(base: 30, columnWidth: 100) == 20)
    }

    @Test func fontScaleMultiplier() {
        #expect(MainLayout.fontScale(base: 30, columnWidth: 560) == 1)
        #expect(MainLayout.fontScale(base: 30, columnWidth: 100)
            == 20.0 / 30)
        // Degenerate base — never divides by zero.
        #expect(MainLayout.fontScale(base: 0, columnWidth: 560) == 1)
    }
}
