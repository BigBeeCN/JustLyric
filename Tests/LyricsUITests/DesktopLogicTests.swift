import Foundation
import CoreGraphics
import Testing
@testable import LyricsUI
import LyricsKit

private func line(_ text: String, _ start: Int,
                  translation: String? = nil) -> LyricLine {
    LyricLine(startMs: start, durationMs: 1000, text: text,
              translation: translation)
}

@Suite("DesktopLogic second line")
struct SecondLineTests {
    let lines = [line("one", 0, translation: "壹"),
                 line("two", 2000),
                 line("three", 4000, translation: "叁")]

    @Test func nextMode() {
        #expect(DesktopLogic.secondLineText(
            after: 0, in: lines, mode: .next) == "two")
    }

    @Test func translationMode() {
        #expect(DesktopLogic.secondLineText(
            after: 0, in: lines, mode: .translation) == "壹")
    }

    @Test func translationFallsBackToNext() {
        // Line "two" has no translation.
        #expect(DesktopLogic.secondLineText(
            after: 1, in: lines, mode: .translation) == "three")
    }

    @Test func beforeFirstLine() {
        // Row 1 shows lines[0] dim; row 2 shows lines[1].
        #expect(DesktopLogic.secondLineText(
            after: nil, in: lines, mode: .next) == "two")
        // Before first + translation mode: first line's translation.
        #expect(DesktopLogic.secondLineText(
            after: nil, in: lines, mode: .translation) == "壹")
    }

    @Test func afterLastLine() {
        #expect(DesktopLogic.secondLineText(
            after: 2, in: lines, mode: .next) == nil)
        #expect(DesktopLogic.secondLineText(
            after: 2, in: lines, mode: .translation) == "叁")
    }
}

@Suite("DesktopLogic panel geometry")
struct PanelGeometryTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func sizeCapsAt1000() {
        #expect(DesktopLogic.panelSize(screenWidth: 2000,
                                       fontSize: 34).width == 1000)
        #expect(DesktopLogic.panelSize(screenWidth: 1000,
                                       fontSize: 34).width == 700)
    }

    @Test func defaultIsBottomCenterAboveDock() {
        let vis = CGRect(x: 0, y: 25, width: 1512, height: 900)
        let size = CGSize(width: 700, height: 130)
        let o = DesktopLogic.defaultOrigin(visibleFrame: vis,
                                           panelSize: size)
        #expect(o.y == 105)
        #expect(o.x == vis.midX - 350)
    }

    @Test func originOnScreen() {
        let size = CGSize(width: 700, height: 130)
        #expect(DesktopLogic.originOnScreen(
            CGPoint(x: 400, y: 100), size: size, screens: [screen]))
        // Fully off to the right.
        #expect(!DesktopLogic.originOnScreen(
            CGPoint(x: 4000, y: 100), size: size, screens: [screen]))
        // Mostly below the visible area → treated as off.
        #expect(!DesktopLogic.originOnScreen(
            CGPoint(x: 400, y: -200), size: size, screens: [screen]))
        // Second screen rescues it.
        let other = CGRect(x: 1512, y: 0, width: 1000, height: 800)
        #expect(DesktopLogic.originOnScreen(
            CGPoint(x: 1600, y: 100), size: size,
            screens: [screen, other]))
    }
}

// Parallel tests racing on the same UserDefaults key crashed the
// runner once — keep the defaults-touching tests serial.
@Suite("SurfaceSettings desktop fields", .serialized)
struct DesktopSettingsTests {
    @Test @MainActor func persistenceRoundTrip() {
        let key = SurfaceSettings.defaultsKey
        let old = UserDefaults.standard.data(forKey: key)
        defer {
            if let old {
                UserDefaults.standard.set(old, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let s = SurfaceSettings()
        s.desktopLocked = true
        s.desktopFontSize = 44
        s.secondLine = .translation
        s.desktopOrigins = ["7": [100.0, 200.0]]
        let s2 = SurfaceSettings()
        #expect(s2.desktopLocked == true)
        #expect(s2.desktopFontSize == 44)
        #expect(s2.secondLine == .translation)
        #expect(s2.desktopOrigins["7"] == [100.0, 200.0])
    }

    @Test @MainActor func fontSizeClamped() {
        let key = SurfaceSettings.defaultsKey
        let old = UserDefaults.standard.data(forKey: key)
        defer {
            if let old {
                UserDefaults.standard.set(old, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let s = SurfaceSettings()
        s.desktopFontSize = 999
        #expect(s.desktopFontSize == 64)
        s.desktopFontSize = 1
        #expect(s.desktopFontSize == 20)
    }

    @Test @MainActor func oldBlobStillDecodes() {
        // A v1 blob without desktop fields must not lose the old ones.
        let key = SurfaceSettings.defaultsKey
        let old = UserDefaults.standard.data(forKey: key)
        defer {
            if let old {
                UserDefaults.standard.set(old, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        UserDefaults.standard.set(
            #"{"menuBarOn":false,"menuBarMaxWidth":180}"#.data(using: .utf8),
            forKey: key)
        let s = SurfaceSettings()
        #expect(s.menuBarOn == false)
        #expect(s.menuBarMaxWidth == 180)
        #expect(s.desktopFontSize == 34)
        #expect(s.secondLine == .next)
    }
}
