import SwiftUI
import AppKit
import NowPlaying
import LyricsUI
import LyricsKit

/// The status item's hosted content: the current lyric line with the
/// karaoke fill, or the note icon while gated off. The view owns its
/// own width — `onResize` fires on line/gate changes (never per frame)
/// so the host can match the status item to `fittingSize`.
struct MenuBarLyricView: View {
    @Environment(SurfaceSettings.self) var settings
    @Environment(LyricsSession.self) var session
    @Environment(NowPlayingService.self) var service
    @Environment(KaraokeStyleStore.self) var styleStore

    @State private var model = CurrentLineModel()
    /// Reports the item width the content wants (text width clamped
    /// to `menuBarMaxWidth`, square when icon-only). The controller
    /// pins the status item to it — `sizingOptions = []` means the
    /// hosting view cannot report a size itself.
    var onResize: (CGFloat) -> Void = { _ in }

    private static var menuFont: NSFont { .menuBarFont(ofSize: 0) }

    private var lines: [LyricLine] {
        if case .loaded(let d) = session.state { return d.lines }
        return []
    }

    private var gate: Bool {
        OverlayGate.shouldShow(
            surfaceOn: settings.menuBarOn, hasLyrics: !lines.isEmpty,
            playing: service.playing,
            hideWhenPaused: settings.hideWhenPaused)
    }

    /// Item width: measured text width clamped to `menuBarMaxWidth`,
    /// or the square thickness when gated to the icon.
    private var desiredWidth: CGFloat {
        let h = NSStatusBar.system.thickness
        guard gate, let line = model.current else { return h }
        return min(CGFloat(settings.menuBarMaxWidth),
                   (textWidth(line) + 4).rounded(.up))
    }

    var body: some View {
        Group {
            if gate, let line = model.current {
                KaraokeLineView(
                    line: line,
                    positionMs: { service.position * 1000 },
                    font: Font(Self.menuFont as CTFont),
                    style: styleStore.style,
                    color: Color(nsColor: .labelColor),
                    live: service.playing,
                    marquee: .init(
                        textWidth: textWidth(line),
                        viewportWidth: settings.menuBarMaxWidth))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 12))
            }
        }
        .frame(width: desiredWidth,
               height: NSStatusBar.system.thickness)
        .task(id: lines.map(\.startMs)) {
            model.attach(lines: lines,
                         positionMs: { service.position * 1000 })
        }
        .onDisappear { model.detach() }
        .onChange(of: desiredWidth) { _, w in onResize(w) }
        .onAppear { onResize(desiredWidth) }
    }

    /// NSAttributedString width with the menu bar font — used only for
    /// the marquee pan math; the item's width comes from fittingSize.
    private func textWidth(_ line: LyricLine) -> Double {
        NSAttributedString(
            string: line.text,
            attributes: [.font: Self.menuFont]).size().width
    }
}
