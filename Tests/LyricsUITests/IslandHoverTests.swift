import Testing
import LyricsUI

@Suite("IslandHoverMachine")
struct IslandHoverTests {
    typealias M = IslandHoverMachine

    @Test func enterGivesPeekWithEvent() {
        var m = M()
        #expect(m.update(inside: true, now: 1.0) == .peek)
        #expect(m.stage == .peek)
    }

    @Test func dwellBoundary299vs300() {
        var m = M()
        m.update(inside: true, now: 0.0)
        // 299 ms in: still peek
        #expect(m.update(inside: true, now: 0.299) == nil)
        #expect(m.stage == .peek)
        // 300 ms in: expands
        #expect(m.update(inside: true, now: 0.300) == .expanded)
        #expect(m.stage == .expanded)
    }

    @Test func leaveBefore300CollapsesToCompactNoExpand() {
        var m = M()
        m.update(inside: true, now: 0.0)
        m.update(inside: false, now: 0.15)
        #expect(m.stage == .compact)
        // re-enter starts a fresh dwell — no carry-over
        m.update(inside: true, now: 0.2)
        #expect(m.update(inside: true, now: 0.45) == nil)
        #expect(m.update(inside: true, now: 0.5) == .expanded)
    }

    @Test func exitFromExpandedHoldsThenFadesThenCompacts() {
        var m = M()
        m.update(inside: true, now: 0.0)
        m.update(inside: true, now: 0.3)   // expanded
        m.update(inside: false, now: 0.5)  // exiting, deadline 0.9
        #expect(m.stage == .exiting)
        #expect(m.stage.shapeExpanded)
        #expect(m.stage.showsContent)
        m.update(inside: false, now: 0.899)
        #expect(m.stage == .exiting)
        m.update(inside: false, now: 0.9)  // collapsing, deadline 1.0
        #expect(m.stage == .collapsing)
        #expect(m.stage.shapeExpanded)
        #expect(!m.stage.showsContent)
        m.update(inside: false, now: 0.999)
        #expect(m.stage == .collapsing)
        m.update(inside: false, now: 1.0)
        #expect(m.stage == .compact)
    }

    @Test func reenterDuringExitingCancels() {
        var m = M()
        m.update(inside: true, now: 0.0)
        m.update(inside: true, now: 0.3)
        m.update(inside: false, now: 0.5)
        #expect(m.update(inside: true, now: 0.7) == .expanded)
        #expect(m.stage == .expanded)
    }

    @Test func reenterDuringCollapsingCancels() {
        var m = M()
        m.update(inside: true, now: 0.0)
        m.update(inside: true, now: 0.3)
        m.update(inside: false, now: 0.5)
        m.update(inside: false, now: 0.9)  // collapsing
        #expect(m.update(inside: true, now: 0.95) == .expanded)
        #expect(m.stage == .expanded)
    }

    @Test func resetClearsStage() {
        var m = M()
        m.update(inside: true, now: 0.0)
        m.reset()
        #expect(m.stage == .compact)
    }
}
