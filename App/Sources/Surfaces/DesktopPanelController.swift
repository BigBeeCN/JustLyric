import AppKit
import SwiftUI
import NowPlaying
import LyricsUI

/// Floating click-through-capable desktop lyric panel — borderless
/// non-activating NSPanel hosting DesktopLyricView (env objects
/// injected explicitly — §5 pitfall; sizingOptions = [] so the
/// hosting view never drives panel layout).
///
/// Position: bottom-center, 80 pt above the Dock by default; origin
/// persists per displayID in SurfaceSettings. Locked ⇒ ignores mouse
/// events and can't be dragged; gated off ⇒ orderOut (the hosted view
/// renders nothing → no per-frame work).
@MainActor
final class DesktopPanelController: NSObject {
    private let panel: NSPanel
    private let settings: SurfaceSettings
    private let service: NowPlayingService
    private let session: LyricsSession
    private var appliedFontSize: Double = 0
    private var moveObserver: NSObjectProtocol?

    init(service: NowPlayingService, session: LyricsSession,
         settings: SurfaceSettings, styleStore: KaraokeStyleStore) {
        self.settings = settings
        self.service = service
        self.session = session
        panel = NSPanel(
            contentRect: .init(x: 0, y: 0, width: 400, height: 120),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                    .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.tabbingMode = .disallowed
        let host = NSHostingView(rootView: DesktopLyricView()
            .environment(settings)
            .environment(session)
            .environment(service)
            .environment(styleStore))
        host.sizingOptions = []
        panel.contentView = host
        super.init()
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel,
            queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveOrigin() }
            }
    }

    func install() {
        relayout(resetOriginIfNeeded: true)
        apply()
        observe()
    }

    // MARK: observation

    /// Re-apply on any observed input change (one-shot tracking —
    /// re-register each fire).
    private func observe() {
        withObservationTracking {
            _ = settings.desktopOn
            _ = settings.desktopLocked
            _ = settings.desktopFontSize
            _ = settings.hideWhenPaused
            _ = service.playing
            _ = session.state
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.relayout(resetOriginIfNeeded: false)
                self?.apply()
                self?.observe()
            }
        }
    }

    private var gate: Bool {
        let hasLyrics: Bool
        if case .loaded(let d) = session.state {
            hasLyrics = !d.lines.isEmpty
        } else { hasLyrics = false }
        return OverlayGate.shouldShow(
            surfaceOn: settings.desktopOn, hasLyrics: hasLyrics,
            playing: service.playing,
            hideWhenPaused: settings.hideWhenPaused)
    }

    private func apply() {
        panel.ignoresMouseEvents = settings.desktopLocked
        panel.isMovableByWindowBackground = !settings.desktopLocked
        if gate { panel.orderFrontRegardless() }
        else { panel.orderOut(nil) }
    }

    // MARK: geometry

    private var screenKey: String {
        let s = panel.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let id = s.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return "\(id?.uint32Value ?? 0)"
    }

    private func relayout(resetOriginIfNeeded: Bool) {
        let screen = panel.screen ?? NSScreen.main
                     ?? NSScreen.screens[0]
        let size = DesktopLogic.panelSize(
            screenWidth: screen.frame.width,
            fontSize: settings.desktopFontSize)
        var origin = panel.frame.origin
        if resetOriginIfNeeded || appliedFontSize == 0 {
            var saved: CGPoint?
            if let a = settings.desktopOrigins[screenKey],
               a.count == 2 {
                saved = CGPoint(x: a[0], y: a[1])
            }
            // No usable saved origin (or it fell off every screen) ⇒
            // bottom-center default.
            if let saved, DesktopLogic.originOnScreen(
                saved, size: size,
                screens: NSScreen.screens.map(\.frame)) {
                origin = saved
            } else {
                origin = DesktopLogic.defaultOrigin(
                    visibleFrame: screen.visibleFrame, panelSize: size)
            }
        } else {
            // Font-size change: keep horizontal center and bottom.
            origin.y -= size.height - panel.frame.height
            origin.x -= (size.width - panel.frame.width) / 2
        }
        panel.setFrame(NSRect(origin: origin, size: size),
                       display: false)
        appliedFontSize = settings.desktopFontSize
    }

    private func saveOrigin() {
        var o = settings.desktopOrigins
        o[screenKey] = [Double(panel.frame.origin.x),
                        Double(panel.frame.origin.y)]
        settings.desktopOrigins = o
    }
}
