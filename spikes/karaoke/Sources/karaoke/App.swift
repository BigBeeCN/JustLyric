import SwiftUI
import AppKit

// karaoke — Spike C: SwiftUI TextRenderer karaoke prototype.
//   karaoke --scene single|stress [--seconds N]
// Prints "=== STATS ===" to stdout every N seconds (default 30) and prints the
// window's CGWindowID + display refresh for screencapture/verification.

@main
struct KaraokeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    let kind: SceneKind
    let seconds: Int
    let clock: FakeClock
    let metrics = Metrics()
    let lines: [KaraokeLine]
    var selfiePath: String = ""

    init() {
        setvbuf(stdout, nil, _IONBF, 0)
        var k = SceneKind.single
        var secs = 30
        var it = CommandLine.arguments.makeIterator()
        while let a = it.next() {
            if a == "--scene", let v = it.next(), let s = SceneKind(rawValue: v) { k = s }
            if a == "--seconds", let v = it.next(), let n = Int(v) { secs = n }
            if a == "--selfie", let v = it.next() { selfiePath = v }
        }
        kind = k
        seconds = secs
        let ls = k == .stress ? Fixture.stress : Fixture.showcase
        lines = ls
        clock = FakeClock(loopMs: (ls.last?.endMs ?? 30000) + 1200)
    }

    var body: some Scene {
        WindowGroup {
            KaraokeScene(kind: kind, clock: clock, metrics: metrics, lines: lines)
                .onAppear {
                    AppDelegate.shared.configure(scene: kind,
                                                 metrics: metrics,
                                                 seconds: seconds,
                                                 selfiePath: selfiePath)
                }
        }
        .defaultSize(width: 1200, height: 800)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    private var metrics: Metrics?
    private var scene = SceneKind.single
    private var seconds = 30
    private var timer: Timer?

    private var selfiePath = ""
    private var selfieTimer: Timer?

    func configure(scene: SceneKind, metrics: Metrics, seconds: Int,
                   selfiePath: String = "") {
        self.scene = scene
        self.metrics = metrics
        self.seconds = seconds
        self.selfiePath = selfiePath
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let refresh = NSScreen.main?.maximumFramesPerSecond ?? 60
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let wnum = NSApp.windows.first?.windowNumber ?? -1
            print("WINDOWID=\(wnum) REFRESH=\(refresh)fps")
        }
        if !selfiePath.isEmpty {
            selfieTimer?.invalidate()
            selfieTimer = Timer.scheduledTimer(withTimeInterval: 0.25,
                                               repeats: true) { _ in
                AppDelegate.takeSelfie(to: selfiePath)
            }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds),
                                     repeats: true) { [weak self] _ in
            guard let self, let m = self.metrics else { return }
            m.report(scene: self.scene.rawValue,
                     refreshRate: NSScreen.main?.maximumFramesPerSecond ?? refresh,
                     seconds: self.seconds)
        }
    }

    /// Self-capture of our own window content (no TCC needed, unlike
    /// `screencapture` which requires Screen Recording permission).
    static func takeSelfie(to path: String) {
        guard let view = NSApp.windows.first?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool {
        true
    }
}
