import Foundation
import CoreGraphics
import Testing
@testable import LyricsUI

struct IslandLogicTests {

    // MARK: notch detection

    @Test func notchDetected() {
        // 14" MBP: screen 1512, top inset 32, aux areas ~630/630.
        let n = IslandLogic.notch(screenWidth: 1512, topInset: 32,
                                  leftArea: 630, rightArea: 630)
        #expect(n == .init(width: 252, height: 32))
    }

    @Test func noNotchWhenInsetZero() {
        #expect(IslandLogic.notch(screenWidth: 2560, topInset: 0,
                                  leftArea: 0, rightArea: 0) == nil)
    }

    // MARK: compact size

    @Test func compactNotchMode() {
        let n = IslandLogic.Notch(width: 252, height: 32)
        // lyric 200 + 48 = 248 < notch 252 + 120 = 372 ⇒ notch floor.
        #expect(IslandLogic.compactSize(notch: n, lyricWidth: 200)
            == CGSize(width: 372, height: 62))
        // Wide lyric wins.
        #expect(IslandLogic.compactSize(notch: n, lyricWidth: 500)
            == CGSize(width: 548, height: 62))
        // Width clamped at 560.
        #expect(IslandLogic.compactSize(notch: n, lyricWidth: 900)
            == CGSize(width: 560, height: 62))
    }

    @Test func compactPillMode() {
        #expect(IslandLogic.compactSize(notch: nil, lyricWidth: 100)
            == CGSize(width: 220, height: 34))   // floor
        #expect(IslandLogic.compactSize(notch: nil, lyricWidth: 300)
            == CGSize(width: 396, height: 34))
        #expect(IslandLogic.compactSize(notch: nil, lyricWidth: 900)
            == CGSize(width: 560, height: 34))
    }

    // MARK: shape frame (screen 1512×982, menu bar 24)

    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func notchFrameFlushTopCentered() {
        let f = IslandLogic.shapeFrame(
            screen: screen, expanded: false,
            compact: CGSize(width: 372, height: 62),
            hasNotch: true, menuBarHeight: 24)
        #expect(f == CGRect(x: 570, y: 920, width: 372, height: 62))
    }

    @Test func expandedGrowsDownward() {
        let c = CGSize(width: 372, height: 62)
        let f = IslandLogic.shapeFrame(
            screen: screen, expanded: true, compact: c,
            hasNotch: true, menuBarHeight: 24)
        #expect(f.maxY == 982)              // top edge stays flush
        // NOTE: compare to literals — mixed CGFloat/Double `==` inside
        // #expect reports equal values as failed (swift-testing quirk).
        #expect(f.height == 164)   // 62 − lyricRow 30 + expandedExtra 132
        #expect(f.width == 372)
    }

    @Test func pillSitsBelowMenuBar() {
        let f = IslandLogic.shapeFrame(
            screen: screen, expanded: false,
            compact: CGSize(width: 300, height: 34),
            hasNotch: false, menuBarHeight: 24)
        #expect(f.maxY == 950)              // 8 pt under the menu bar
        #expect(f.midX == 756)
    }

    @Test func hitTest() {
        let r = CGRect(x: 570, y: 920, width: 372, height: 62)
        #expect(IslandLogic.shapeContains(
            CGPoint(x: 700, y: 950), in: r))
        #expect(!IslandLogic.shapeContains(
            CGPoint(x: 700, y: 900), in: r)) // below the shape
        #expect(!IslandLogic.shapeContains(
            CGPoint(x: 100, y: 950), in: r)) // left of it
    }

    // MARK: gate

    @Test func gateTruthTable() {
        // on ∧ track ∧ (playing ∨ ¬hideWhenPaused)
        #expect(IslandLogic.gate(islandOn: true, hasTrack: true,
                                 playing: true, hideWhenPaused: true))
        #expect(IslandLogic.gate(islandOn: true, hasTrack: true,
                                 playing: false, hideWhenPaused: false))
        #expect(!IslandLogic.gate(islandOn: true, hasTrack: true,
                                  playing: false, hideWhenPaused: true))
        // The island is useful without lyrics — but needs a track.
        #expect(!IslandLogic.gate(islandOn: true, hasTrack: false,
                                  playing: true, hideWhenPaused: false))
        #expect(!IslandLogic.gate(islandOn: false, hasTrack: true,
                                  playing: true, hideWhenPaused: false))
    }
}
