import SwiftUI
import AppKit
import NowPlaying
import LyricsUI
import LyricsKit

/// Content of the floating desktop lyric panel: the current line with
/// the karaoke fill plus a dim second line (next / translation).
/// Readability on any wallpaper comes from two stacked black shadows.
/// The hover strip at the top carries the toolbar and is the drag area;
/// the controller pins the panel size, so the view just fills it.
struct DesktopLyricView: View {
    @Environment(SurfaceSettings.self) var settings
    @Environment(LyricsSession.self) var session
    @Environment(NowPlayingService.self) var service
    @Environment(KaraokeStyleStore.self) var styleStore

    @State private var model = CurrentLineModel()
    @State private var hovering = false

    private var lines: [LyricLine] {
        if case .loaded(let d) = session.state { return d.lines }
        return []
    }

    private var gate: Bool {
        OverlayGate.shouldShow(
            surfaceOn: settings.desktopOn, hasLyrics: !lines.isEmpty,
            playing: service.playing,
            hideWhenPaused: settings.hideWhenPaused)
    }

    private var font: Font {
        .system(size: settings.desktopFontSize, weight: .semibold)
    }
    private var secondFont: Font {
        .system(size: settings.desktopFontSize * 0.6, weight: .medium)
    }

    var body: some View {
        VStack(spacing: 4) {
            toolbar
                .opacity(hovering && !settings.desktopLocked ? 1 : 0)
                .frame(height: 26)
                .animation(.easeInOut(duration: 0.15), value: hovering)
            Spacer(minLength: 0)
            if gate {
                lineOne.frame(maxWidth: .infinity)
                secondLine.frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            if hovering && !settings.desktopLocked {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.black.opacity(0.25))
                    .padding(-8)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.index)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // Locking while hovered swallows the exit event (panel goes
        // click-through); reset so the toolbar can't stick open.
        .onChange(of: settings.desktopLocked) { _, _ in
            hovering = false
        }
        .task(id: lines.map(\.startMs)) {
            model.attach(lines: lines,
                         positionMs: { service.position * 1000 })
        }
        .onDisappear { model.detach() }
    }

    // MARK: lines

    /// Two stacked black shadows make white text readable on light
    /// and dark wallpapers alike.
    private func readable<V: View>(_ v: V) -> some View {
        v.shadow(color: .black.opacity(0.6), radius: 2)
         .shadow(color: .black.opacity(0.35), radius: 8)
    }

    @ViewBuilder
    private var lineOne: some View {
        if let line = model.current {
            KaraokeLineView(
                line: line,
                positionMs: { service.position * 1000 },
                font: font, style: styleStore.style, color: .white,
                live: service.playing, updateInterval: 1.0 / 20)
            .shadow(color: .black.opacity(0.6), radius: 2)
            .shadow(color: .black.opacity(0.35), radius: 8)
            .id(line.startMs)
            .transition(.opacity)
        } else if let first = model.next {
            // Before the first line: show it dim.
            readable(Text(first.text).font(font)
                        .foregroundStyle(.white.opacity(0.55)))
                .id(first.startMs)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var secondLine: some View {
        if let t = DesktopLogic.secondLineText(
            after: model.index, in: lines, mode: settings.secondLine) {
            readable(Text(t).font(secondFont)
                        .foregroundStyle(.white.opacity(0.55)))
                .id(t)
                .transition(.opacity)
        }
    }

    // MARK: hover toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            tool("lock.open") { settings.desktopLocked = true }
            tool("textformat.size.smaller") {
                settings.desktopFontSize -= 4
            }
            tool("textformat.size.larger") {
                settings.desktopFontSize += 4
            }
            tool(settings.secondLine == .next
                 ? "character.textbox" : "text.bubble") {
                settings.secondLine =
                    settings.secondLine == .next ? .translation : .next
            }
            Spacer().frame(width: 2)
            tool("xmark") { settings.desktopOn = false }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.35), in: Capsule())
    }

    private func tool(_ icon: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 16, height: 16)
        }
        .buttonStyle(.plain)
    }
}
