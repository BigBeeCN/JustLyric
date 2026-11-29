import SwiftUI
import LyricsKit
import NowPlaying
import LyricsUI

/// Main window (P3c-1): AM-style adaptive layout — wide windows get a
/// left panel (artwork/title/menu/progress/transport/volume) beside the
/// lyric column; narrow windows get a compact top-left header and
/// full-width lyrics. The split is computed from the window size in
/// `body` (no PreferenceKey→@State feedback). Lyrics fetch is wired via
/// NowPlayingService.onTrackChange in the App — never by this view.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(NowPlayingService.self) private var service
    @Environment(LyricsSession.self) private var session
    @Environment(KaraokeStyleStore.self) private var styleStore

    @State private var stats = FrameStats()
    @State private var palette = PaletteExtractor.fallback
    /// A/B for frame stats (P3b §8): background on/off.
    @AppStorage("ui.ambientBackground") private var ambientOn = true
    /// Bottom-right translation toggle (P3c-1).
    @AppStorage("ui.showTranslation") private var showTranslation = true

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let wide = MainLayout.isWide(windowWidth: w)
            ZStack {
                AmbientBackground(
                    artwork: service.artwork.image,
                    colors: palette,
                    enabled: ambientOn && !ExpFlags.noAmbient)
                    .ignoresSafeArea()
                HStack(spacing: 0) {
                    if wide {
                        LeftPanelView(
                            service: service, session: session,
                            appState: appState,
                            showTranslation: $showTranslation,
                            width: MainLayout.leftPanelWidth(
                                windowWidth: w),
                            height: geo.size.height)
                            .frame(width: MainLayout.leftPanelWidth(
                                windowWidth: w))
                            .transition(.move(edge: .leading)
                                .combined(with: .opacity))
                        lyricsColumn(
                            columnWidth: MainLayout.lyricColumnWidth(
                                windowWidth: w))
                    } else {
                        VStack(spacing: 0) {
                            compactHeader
                            lyricsColumn(
                                columnWidth: MainLayout.lyricColumnWidth(
                                    windowWidth: w))
                        }
                    }
                    if appState.showHUD {
                        Divider()
                        DebugHUD(service: service, session: session,
                                 stats: stats)
                    }
                }
                // The wide⇄narrow switch animates; per-frame lyric work
                // is unaffected (only `wide` changes on a real crossing).
                .animation(.spring(response: 0.45, dampingFraction: 0.85),
                           value: wide)
            }
        }
        .preferredColorScheme(.dark)
        .background(WindowResolver {
            guard let w = $0 else { appState.mainWindow = nil; return }
            // The main window must never join a tab group (window
            // restoration once produced two "JustLyric" tabs), and a
            // restored second scene window is closed outright — the
            // app supports exactly one main window.
            w.tabbingMode = .disallowed
            if let existing = appState.mainWindow, existing != w {
                w.close()
                return
            }
            appState.mainWindow = w
        })
        .onChange(of: service.artwork.image) { _, img in
            palette = PaletteExtractor.colors(from: img)
        }
    }

    // MARK: - Lyric column

    /// The lyric list plus the bottom-right translation toggle.
    private func lyricsColumn(columnWidth: Double) -> some View {
        lyricsBody(fontScale: MainLayout.fontScale(
            base: styleStore.style.fontSize,
            columnWidth: columnWidth))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                if case .loaded = session.state {
                    translationToggle
                        .padding(22)
                }
            }
    }

    /// Round `character.bubble` toggle — hides translation subrows and
    /// re-measures heights once via the existing cache.
    private var translationToggle: some View {
        Button { showTranslation.toggle() } label: {
            Image(systemName: "character.bubble")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(
                    showTranslation ? 1 : 0.45))
                .frame(width: 30, height: 30)
                .background(.white.opacity(
                    showTranslation ? 0.18 : 0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .help(showTranslation ? "隐藏译文" : "显示译文")
    }

    // MARK: - Narrow-mode compact header

    /// 44 pt artwork + title/artist + "…" button, top-left.
    private var compactHeader: some View {
        HStack(spacing: 10) {
            artworkThumb(size: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(service.track?.title ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(service.track?.artist ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            TrackMenuButton(session: session, appState: appState,
                            showTranslation: $showTranslation)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func artworkThumb(size: CGFloat) -> some View {
        if let img = service.artwork.image {
            Image(nsImage: img)
                .resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .shadow(radius: 3, y: 1)
        } else {
            RoundedRectangle(cornerRadius: 7)
                .fill(.white.opacity(0.08))
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.white.opacity(0.3))
                }
        }
    }

    // MARK: - Lyrics body

    @ViewBuilder
    private func lyricsBody(fontScale: Double) -> some View {
        switch session.state {
        case .idle:
            Spacer()
        case .loading:
            Spacer()
            Text("Loading lyrics…").foregroundStyle(.secondary)
            Spacer()
        case .loaded(let doc):
            LyricsScrollView(
                lines: doc.lines,
                positionMs: { service.position * 1000 },
                style: styleStore.style, stats: stats,
                liveCheck: {
                    appState.mainWindow?.occlusionState
                        .contains(.visible) ?? true
                },
                fontScale: fontScale,
                showTranslation: showTranslation,
                onSeekLine: { line in
                    appState.control?.seek(
                        toDisplayedMs: Double(line.startMs))
                })
            .id(doc)
        case .instrumental:
            Spacer()
            Text("纯音乐").foregroundStyle(.secondary)
            Spacer()
        case .noResult(let reasons):
            Spacer()
            Text("No lyrics found").foregroundStyle(.secondary)
            if let r = reasons.first {
                Text(r).font(.caption).foregroundStyle(.tertiary)
            }
            ForEach(Array(session.sourceStatusText.enumerated()),
                    id: \.offset) { _, s in
                Text(s).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
        case .failed(let err):
            Spacer()
            Text("Lyrics failed").foregroundStyle(.secondary)
            Text(err).font(.caption).foregroundStyle(.tertiary)
            Spacer()
        }
    }

}

extension SyncLevel {
    var display: String {
        switch self {
        case .syllable: "逐字"
        case .line: "行级"
        case .plain: "文本"
        }
    }
}
