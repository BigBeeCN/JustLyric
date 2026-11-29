import SwiftUI
import AppKit
import NowPlaying
import LyricsUI
import LyricsKit

/// Mutable view-state shared with IslandPanelController: the controller
/// owns screen geometry + the expand/collapse decision (its 10 Hz mouse
/// poll drives `expanded`); the view renders from it.
@MainActor @Observable
final class IslandUIState {
    /// Hover stage from the controller's IslandHoverMachine —
    /// compact → peek → expanded → exiting → collapsing.
    var stage = IslandHoverMachine.Stage.compact
    var notch: IslandLogic.Notch?
    var menuBarHeight: Double = 24
    /// Shape at expanded extent (incl. during the exit hold/fade).
    var expanded: Bool { stage.shapeExpanded }
}

/// Content of the notch island: a black shape flush with the top edge —
/// artwork + level bars flank the notch, the karaoke lyric row sits
/// below it. On a non-notched screen it's a fully rounded pill under
/// the menu bar. Expands downward on hover (controller-driven).
struct IslandView: View {
    @Environment(SurfaceSettings.self) var settings
    @Environment(LyricsSession.self) var session
    @Environment(NowPlayingService.self) var service
    @Environment(KaraokeStyleStore.self) var styleStore

    let ui: IslandUIState
    var control: PlayerControl?
    var reopen: () -> Void = {}
    /// Reports the compact shape size (lyric width changes) so the
    /// controller's hit-test rect matches what is drawn.
    var onCompactSize: (CGSize) -> Void = { _ in }

    @State private var model = CurrentLineModel()

    private static var lyricNSFont: NSFont {
        .systemFont(ofSize: 15, weight: .semibold)
    }
    private var lyricFont: Font { .system(size: 15, weight: .semibold) }

    private var lines: [LyricLine] {
        if case .loaded(let d) = session.state { return d.lines }
        return []
    }

    private var gate: Bool {
        IslandLogic.gate(islandOn: settings.islandOn,
                         hasTrack: service.track != nil,
                         playing: service.playing,
                         hideWhenPaused: settings.hideWhenPaused)
    }

    private var hasNotch: Bool { ui.notch != nil }

    /// Text that drives the compact width: the current lyric, or the
    /// "title — artist" fallback when there are no lyrics.
    private var lyricText: String {
        if let t = model.current?.text { return t }
        guard let tr = service.track else { return "" }
        return tr.artist.isEmpty ? tr.title : "\(tr.title) — \(tr.artist)"
    }

    private var lyricWidth: Double {
        NSAttributedString(
            string: lyricText,
            attributes: [.font: Self.lyricNSFont]).size().width
    }

    private var compact: CGSize {
        IslandLogic.compactSize(notch: ui.notch, lyricWidth: lyricWidth)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: IslandLogic.topInset(
                hasNotch: hasNotch, menuBarHeight: ui.menuBarHeight))
            if gate { islandShape }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: lines.map(\.startMs)) {
            model.attach(lines: lines,
                         positionMs: { service.position * 1000 })
        }
        .onDisappear { model.detach() }
        .onChange(of: compact) { _, s in onCompactSize(s) }
        .onAppear { onCompactSize(compact) }
    }

    // MARK: shape

    private var islandShape: some View {
        compactPart
            .frame(width: compact.width
                   + (ui.stage == .peek ? IslandLogic.peekExtraW : 0))
            .background(Color.black, in: shapeClip)
            .animation(.spring(response: 0.45, dampingFraction: 0.8),
                       value: compact.width)
            // Peek pops quickly; expand is a clearly bouncy spring.
            .animation(.spring(
                response: ui.stage == .peek ? 0.25 : 0.45,
                dampingFraction: 0.6), value: ui.stage)
    }

    private var shapeClip: UnevenRoundedRectangle {
        if hasNotch {
            return UnevenRoundedRectangle(
                topLeadingRadius: 0, bottomLeadingRadius: 14,
                bottomTrailingRadius: 14, topTrailingRadius: 0)
        }
        let r: CGFloat = ui.expanded ? 18 : compact.height / 2
        return UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: r, bottomLeading: r,
                               bottomTrailing: r, topTrailing: r))
    }

    // MARK: compact part

    @ViewBuilder
    private var compactPart: some View {
        if let n = ui.notch {
            VStack(spacing: 0) {
                HStack {
                    artwork
                    Spacer(minLength: 0)
                    LevelBars(playing: service.playing)
                }
                .padding(.horizontal, 10)
                .frame(height: n.height)
                // One slot: compact lyric row and the expanded section
                // crossfade — the current line is never drawn twice.
                ZStack(alignment: .top) {
                    if !ui.expanded {
                        lyricRow
                            .frame(width: compact.width - 24,
                                   height: IslandLogic.lyricRowHeight
                                       + (ui.stage == .peek
                                          ? IslandLogic.peekExtraH : 0))
                            .transition(.opacity)
                    }
                    if ui.expanded {
                        expandedPart
                            .transition(.opacity)
                    }
                }
            }
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    artwork
                    lyricRow
                        .frame(maxWidth: .infinity)
                        .opacity(ui.expanded ? 0 : 1)
                    LevelBars(playing: service.playing)
                }
                .padding(.horizontal, 12)
                .frame(width: compact.width,
                       height: IslandLogic.pillHeight)
                if ui.expanded {
                    expandedPart
                        .transition(.opacity)
                }
            }
        }
    }

    private var artwork: some View {
        Group {
            if let img = service.artwork.image {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.15))
            }
        }
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    /// The karaoke line (or the "title — artist" fallback), clipped to
    /// the shape; tapping opens the main window.
    @ViewBuilder
    private var lyricRow: some View {
        Group {
            if let line = model.current {
                KaraokeLineView(
                    line: line,
                    positionMs: { service.position * 1000 },
                    font: lyricFont, style: styleStore.style,
                    color: .white,
                    // In pill mode this row stays mounted (opacity 0)
                    // under the expanded section — freeze its timeline.
                    live: service.playing && !ui.expanded,
                    updateInterval: 1.0 / 30)
            } else {
                Text(lyricText).font(lyricFont)
                    .foregroundStyle(.white).lineLimit(1)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { reopen() }
    }

    // MARK: expanded part

    private var expandedPart: some View {
        VStack(spacing: 8) {
            staggered(HStack(spacing: 6) {
                Text(service.track?.title ?? "")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(service.track?.artist ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }, delay: 0.06)
            if let line = model.current {
                staggered(KaraokeLineView(
                    line: line,
                    positionMs: { service.position * 1000 },
                    font: .system(size: 17, weight: .semibold),
                    style: styleStore.style, color: .white,
                    live: service.playing,
                    updateInterval: 1.0 / 30)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture { reopen() }, delay: 0.12)
            }
            if let next = model.next {
                staggered(Text(next.text)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1), delay: 0.16)
            }
            staggered(
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    ProgressView(value: progressFraction)
                        .progressViewStyle(.linear)
                        .tint(.white.opacity(0.85))
                }, delay: 0.2)
            staggered(HStack(spacing: 28) {
                transport("backward.fill") { control?.send(.previous) }
                transport(service.playing ? "pause.fill" : "play.fill") {
                    control?.send(.playPause) }
                transport("forward.fill") { control?.send(.next) }
            }, delay: 0.24)
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .foregroundStyle(.white)
        .frame(width: compact.width,
               height: IslandLogic.expandedExtra)
    }

    /// Staggered entrance on expand: each item inserts with
    /// fade + a slight downward settle at +delay (its insertion
    /// transition runs under the item's own delayed animation).
    /// On collapse `shown` fades everything out in ~100 ms before
    /// the shape shrinks.
    private func staggered<V: View>(_ v: V, delay: Double) -> some View {
        let shown = ui.stage.showsContent
        return v
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: -6)),
                removal: .opacity))
            .animation(.easeOut(duration: 0.2).delay(delay),
                       value: ui.expanded)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.1), value: shown)
    }

    private var progressFraction: Double {
        guard let ms = service.track?.durationMs, ms > 0 else { return 0 }
        return min(1, max(0, service.position * 1000 / Double(ms)))
    }

    private func transport(_ icon: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
    }
}

/// Three small equalizer bars — animated while playing, static when
/// paused. Own TimelineView so the lyric isn't re-rendered by it.
private struct LevelBars: View {
    let playing: Bool

    var body: some View {
        Group {
            if playing {
                TimelineView(.periodic(from: .now, by: 1.0 / 12)) { ctx in
                    bars(phase: ctx.date.timeIntervalSince1970)
                }
            } else {
                bars(phase: 0)
            }
        }
        .frame(width: 15, height: 14)
    }

    private func bars(phase: Double) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(.white.opacity(0.85))
                    .frame(width: 3, height: height(i, phase: phase))
            }
        }
    }

    private func height(_ i: Int, phase: Double) -> CGFloat {
        if !playing { return [5, 10, 6][i] }
        return 4 + 8 * abs(sin(phase * 3 + Double(i) * 1.4))
    }
}
