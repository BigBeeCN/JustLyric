import SwiftUI
import AppKit
import NowPlaying

@Observable
final class AppState {
    var showHUD = true
    /// Drives the "歌词来源" popover (header button or ⌘L).
    var showSourcePopover = false
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by JustLyricApp on init.
    var shutdown: (() -> Void)?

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

    var body: some Scene {
        WindowGroup("JustLyric", id: "main") {
            ContentView()
                .environment(appState)
                .environment(service)
                .environment(session)
                .frame(minWidth: 700, minHeight: 480)
                .onAppear {
                    appDelegate.shutdown = { service.shutdownNow() }
                    service.start()
                }
        }
        .commands {
            CommandGroup(after: .sidebar) {
                Toggle("Debug HUD", isOn: $appState.showHUD)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                Button("歌词来源…") {
                    appState.showSourcePopover = true
                }
                .keyboardShortcut("l", modifiers: .command)
            }
        }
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
    }
}
