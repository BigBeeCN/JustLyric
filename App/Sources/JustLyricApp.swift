import SwiftUI
import AppKit
import NowPlaying
import LyricsUI

@Observable
final class AppState {
    /// Debug HUD is hidden by default (P3c-1); ⌘⇧D still toggles.
    var showHUD = false
    /// Drives the "歌词来源" popover ("…" menu or ⌘L).
    var showSourcePopover = false
    /// Resolved by ContentView's WindowResolver — drives the lyric
    /// surface's occlusion suspension.
    weak var mainWindow: NSWindow?
    /// Shared transport/seek/volume control — created in App.init and
    /// reused by the left panel and the island.
    var control: PlayerControl?
}

/// Resolves the hosting NSWindow once on appear — used to suspend the
/// karaoke TimelineViews while the window is closed/occluded.
struct WindowResolver: NSViewRepresentable {
    let onResolve: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { onResolve(v.window) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { onResolve(v.window) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Wired by ContentView.onAppear (the adaptor delegate exists only
    /// after launch has begun); the launch hook retries one runloop
    /// tick so either ordering works.
    var shutdown: (() -> Void)?
    var onLaunch: (() -> Void)?
    /// Retains the status-item controller — NSStatusItem is removed
    /// from the bar when its owner deallocates, and an uninstalled
    /// @State write does not retain.
    var menuBar: MenuBarController?
    /// Same retention story for the desktop lyric panel.
    var desktop: DesktopPanelController?
    /// And the notch island panel.
    var island: IslandPanelController?
    private var launched = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        tryLaunch()
        DispatchQueue.main.async { [weak self] in self?.tryLaunch() }
    }

    private func tryLaunch() {
        guard !launched, let onLaunch else { return }
        launched = true
        onLaunch()
    }

    /// Surfaces (menu bar lyrics) keep working with the window closed.
    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        shutdown?()
    }
}

@main
struct JustLyricApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()
    @State private var service = NowPlayingService(
        adapterPaths: AdapterPaths.inAppBundle())
    @State private var session = LyricsSession()
    @State private var styleStore = KaraokeStyleStore()
    @State private var surfaces = SurfaceSettings()
    @State private var hotkeys = GlobalHotkeys()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("JustLyric", id: "main") {
            ContentView()
                .environment(appState)
                .environment(service)
                .environment(session)
                .environment(styleStore)
                .frame(minWidth: 700, minHeight: 480)
                .onAppear {
                    Self.pendingReopen = {
                        openWindow(id: "main")
                        NSApp.activate()
                    }
                }
        }
        .defaultSize(width: 900, height: 512)
        .windowResizability(.contentMinSize)
        // Full-size content, transparent titlebar, hidden title —
        // traffic lights float over the ambient background.
        .windowStyle(.hiddenTitleBar)
        .commands {
            // The commands builder runs at launch, before any window
            // exists — bind pendingReopen here so the menu-bar/island
            // reopen path works even when no main window ever opened.
            let _ = Self.captureReopen { openWindow(id: "main") }
            CommandGroup(after: .sidebar) {
                Toggle("Debug HUD", isOn: $appState.showHUD)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                Button("歌词来源…") {
                    appState.showSourcePopover = true
                }
                .keyboardShortcut("l", modifiers: .command)
                Button("Lyrics Playground") {
                    openWindow(id: "playground")
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }
        }

        Window("Lyrics Playground", id: "playground") {
            PlaygroundView()
                .environment(styleStore)
                .frame(minWidth: 900, minHeight: 520)
        }
        .windowResizability(.contentMinSize)
    }

    init() {
        // Lyrics fetch is not view-driven: wire it once here so it runs
        // even with the window closed or reopened.
        let service = service
        let session = session
        session.service = service
        service.onTrackChange = { track, gen in
            session.trackChanged(track, serviceGeneration: gen)
        }
        session.trackChanged(service.track,
                             serviceGeneration: service.trackGeneration)

        // Surfaces must exist even if the main window never opens
        // (e.g. restored-closed state): wire launch hooks NOW — the
        // adaptor delegate is live by the time init() runs — so
        // applicationDidFinishLaunching deterministically starts the
        // service and installs the menu bar item. Captures the @State
        // storage, not `self` (escaping closures can't capture a
        // mutating struct).
        let control = PlayerControl(service: service)
        appState.control = control
        let surfaces = surfaces
        let styleStore = styleStore, appState = appState
        let hotkeys = hotkeys, delegate = appDelegate
        appDelegate.onLaunch = {
            service.start()
            guard delegate.menuBar == nil else { return }
            let ctl = MenuBarController(
                service: service, session: session, settings: surfaces,
                styleStore: styleStore, appState: appState,
                reopen: { Self.pendingReopen?() })
            ctl.install()
            delegate.menuBar = ctl
            let desk = DesktopPanelController(
                service: service, session: session, settings: surfaces,
                styleStore: styleStore)
            desk.install()
            delegate.desktop = desk
            let isl = IslandPanelController(
                service: service, session: session, settings: surfaces,
                styleStore: styleStore, control: control,
                reopen: { Self.pendingReopen?() })
            isl.install()
            delegate.island = isl
            hotkeys.register { slot in
                switch slot {
                case .menuBar: surfaces.menuBarOn.toggle()
                case .desktop: surfaces.desktopOn.toggle()
                case .island: surfaces.islandOn.toggle()
                case .desktopLock: surfaces.desktopLocked.toggle()
                }
            }
        }
        appDelegate.shutdown = {
            hotkeys.unregister()
            service.shutdownNow()
        }
    }

    /// Filled by ContentView.onAppear — the earliest point the
    /// openWindow environment action is available.
    static var pendingReopen: (() -> Void)?
    static func captureReopen(_ open: @escaping () -> Void) -> Bool {
        pendingReopen = { open(); NSApp.activate() }
        return true
    }
}
