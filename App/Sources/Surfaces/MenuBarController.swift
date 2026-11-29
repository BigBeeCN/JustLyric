import AppKit
import SwiftUI
import NowPlaying
import LyricsUI

/// NSStatusItem hosting the menu bar lyric via NSHostingView (env
/// objects injected explicitly — §5 pitfall).
///
/// Sizing contract: `sizingOptions = []` stops the hosting view from
/// invalidating the status-bar window's layout per frame (~10 % CPU);
/// the view reports its desired width via `onResize` and we pin the
/// item + host to it. Called only on line/gate changes, never per frame.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(
        withLength: NSStatusItem.variableLength)
    private var host: NSView?
    private let settings: SurfaceSettings
    private let service: NowPlayingService
    private let session: LyricsSession
    private let styleStore: KaraokeStyleStore
    private let appState: AppState
    private let reopen: () -> Void

    init(service: NowPlayingService, session: LyricsSession,
         settings: SurfaceSettings, styleStore: KaraokeStyleStore,
         appState: AppState, reopen: @escaping () -> Void) {
        self.service = service
        self.session = session
        self.settings = settings
        self.styleStore = styleStore
        self.appState = appState
        self.reopen = reopen
        super.init()
    }

    func install() {
        var view = MenuBarLyricView()
        view.onResize = { [weak self] w in self?.resize(to: w) }
        let host = NSHostingView(rootView: view
            .environment(settings)
            .environment(session)
            .environment(service)
            .environment(styleStore))
        self.host = host
        host.sizingOptions = []
        let h = NSStatusBar.system.thickness
        host.frame = NSRect(x: 0, y: 0, width: h, height: h)
        host.autoresizingMask = [.height]
        if let button = statusItem.button {
            button.addSubview(host)
            button.action = #selector(clicked)
            button.target = self
            button.sendAction(on: [.leftMouseUp])
        }
        resize(to: h)
    }

    /// Pin item + host to the width the view asked for; the hosted
    /// root view's frame matches, so nothing invalidates layout.
    private func resize(to w: CGFloat) {
        guard let host else { return }
        let h = NSStatusBar.system.thickness
        let w = max(h, w.rounded(.up))
        statusItem.length = w
        host.frame = NSRect(x: 0, y: 0, width: w, height: h)
    }

    @objc private func clicked() {
        buildMenu().popUp(positioning: nil, at: .zero,
                          in: statusItem.button)
    }

    private func buildMenu() -> NSMenu {
        let m = NSMenu()
        let track = service.track
        let head = NSMenuItem(
            title: track.map { "\($0.title) — \($0.artist)" } ?? "未在播放",
            action: nil, keyEquivalent: "")
        head.isEnabled = false
        m.addItem(head)
        m.addItem(.separator())
        item(m, "显示主窗口", action: #selector(showMain))
        m.addItem(.separator())
        item(m, "菜单栏歌词", action: #selector(toggleMenuBar),
             key: "m", mods: [.option, .shift],
             state: settings.menuBarOn)
        item(m, "桌面歌词", action: #selector(toggleDesktop),
             key: "w", mods: [.option, .shift],
             state: settings.desktopOn)
        item(m, "灵动岛", action: #selector(toggleIsland),
             key: "d", mods: [.option, .shift],
             state: settings.islandOn)
        if settings.desktopOn {
            item(m, settings.desktopLocked
                 ? "解锁桌面歌词" : "锁定桌面歌词",
                 action: #selector(toggleDesktopLock),
                 key: "l", mods: [.option, .shift])
        }
        item(m, "暂停时隐藏", action: #selector(toggleHidePaused),
             state: settings.hideWhenPaused)
        m.addItem(.separator())
        item(m, "歌词来源…", action: #selector(showSource))
        m.addItem(.separator())
        item(m, "退出 JustLyric", action: #selector(quit))
        return m
    }

    @discardableResult
    private func item(_ menu: NSMenu, _ title: String,
                      action: Selector, key: String = "",
                      mods: NSEvent.ModifierFlags = [],
                      state: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action,
                           keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = self
        i.state = state ? .on : .off
        menu.addItem(i)
        return i
    }

    @objc private func showMain() { reopen() }
    @objc private func showSource() {
        reopen()
        appState.showSourcePopover = true
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleMenuBar() { settings.menuBarOn.toggle() }
    @objc private func toggleDesktop() { settings.desktopOn.toggle() }
    @objc private func toggleIsland() { settings.islandOn.toggle() }
    @objc private func toggleDesktopLock() {
        settings.desktopLocked.toggle()
    }
    @objc private func toggleHidePaused() {
        settings.hideWhenPaused.toggle()
    }
}
