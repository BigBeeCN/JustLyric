import AppKit
import SwiftUI
import NowPlaying
import LyricsUI

/// The dynamic-island panel — a fixed-size transparent non-activating
/// NSPanel over the notch area hosting IslandView.
///
/// Click-through contract: the panel is sized to the EXPANDED maximum
/// but only the drawn shape is interactive. `ignoresMouseEvents` is on
/// by default; a 10 Hz mouse poll (running only while the island is
/// visible) flips it off + expands when the pointer is inside the
/// current shape rect, and back after it leaves (collapse 0.4 s later).
/// No frame changes from hover — the shape animates inside the panel.
@MainActor
final class IslandPanelController: NSObject {
    private let panel: NSPanel
    private let settings: SurfaceSettings
    private let service: NowPlayingService
    private let ui = IslandUIState()
    private var compactSize = CGSize(width: 260, height: 60)
    private var pollTimer: Timer?
    private var collapseDeadline: Double?
    private var screenObserver: NSObjectProtocol?

    init(service: NowPlayingService, session: LyricsSession,
         settings: SurfaceSettings, styleStore: KaraokeStyleStore,
         control: PlayerControl, reopen: @escaping () -> Void) {
        self.settings = settings
        self.service = service
        panel = NSPanel(
            contentRect: .init(x: 0, y: 0, width: 560, height: 220),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false)
        // Lowest level that draws over the menu bar + notch area.
        panel.level = NSWindow.Level(
            rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                    .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.tabbingMode = .disallowed
        panel.ignoresMouseEvents = true
        super.init()
        let host = NSHostingView(rootView: IslandView(
            ui: ui, control: control, reopen: reopen,
            onCompactSize: { [weak self] s in
                MainActor.assumeIsolated { self?.compactSize = s }
            })
            .environment(settings)
            .environment(session)
            .environment(service)
            .environment(styleStore))
        host.sizingOptions = []
        panel.contentView = host
    }

    func install() {
        relayout()
        apply()
        observe()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.relayout() }
            }
    }

    // MARK: observation

    private func observe() {
        withObservationTracking {
            _ = settings.islandOn
            _ = settings.hideWhenPaused
            _ = service.playing
            _ = service.track
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.apply()
                self?.observe()
            }
        }
    }

    private var gate: Bool {
        IslandLogic.gate(islandOn: settings.islandOn,
                         hasTrack: service.track != nil,
                         playing: service.playing,
                         hideWhenPaused: settings.hideWhenPaused)
    }

    private func apply() {
        if gate {
            panel.orderFrontRegardless()
            startPoll()
        } else {
            panel.orderOut(nil)
            stopPoll()
            ui.expanded = false
            collapseDeadline = nil
            panel.ignoresMouseEvents = true
        }
    }

    // MARK: geometry

    /// The notched screen if any, else the main screen (pill mode).
    private var islandScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func relayout() {
        guard let scr = islandScreen else { return }
        ui.notch = IslandLogic.notch(
            screenWidth: scr.frame.width,
            topInset: scr.safeAreaInsets.top,
            leftArea: Double(scr.auxiliaryTopLeftArea?.width ?? 0),
            rightArea: Double(scr.auxiliaryTopRightArea?.width ?? 0))
        ui.menuBarHeight = NSStatusBar.system.thickness
        // Fixed panel: the island's maximum extent (expanded shape).
        let compactH = ui.notch.map { $0.height
            + IslandLogic.lyricRowHeight } ?? IslandLogic.pillHeight
        let w = IslandLogic.maxWidth
        let h = IslandLogic.topInset(hasNotch: ui.notch != nil,
                                     menuBarHeight: ui.menuBarHeight)
            + IslandLogic.expandedHeight(
                compact: CGSize(width: w, height: compactH),
                hasNotch: ui.notch != nil) + 4
        panel.setFrame(
            NSRect(x: scr.frame.midX - w / 2,
                   y: scr.frame.maxY - h, width: w, height: h),
            display: false)
    }

    /// The drawn shape's rect in screen coordinates — compact or
    /// expanded depending on the current state.
    private var shapeRect: CGRect {
        IslandLogic.shapeFrame(
            screen: panel.screen?.frame ?? islandScreen?.frame ?? .zero,
            expanded: ui.expanded,
            compact: compactSize,
            hasNotch: ui.notch != nil,
            menuBarHeight: ui.menuBarHeight)
    }

    // MARK: mouse poll

    private func startPoll() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(
            withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
    }

    private func stopPoll() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// 10 Hz while visible: interactive exactly when the pointer is
    /// inside the drawn shape; expand on entry, collapse 0.4 s after
    /// the pointer leaves.
    private func poll() {
        let p = NSEvent.mouseLocation
        let inside = IslandLogic.shapeContains(p, in: shapeRect)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
        if inside {
            ui.expanded = true
            collapseDeadline = nil
        } else if ui.expanded {
            let now = ProcessInfo.processInfo.systemUptime
            if collapseDeadline == nil { collapseDeadline = now + 0.4 }
            if now >= collapseDeadline! {
                ui.expanded = false
                collapseDeadline = nil
            }
        }
    }
}
