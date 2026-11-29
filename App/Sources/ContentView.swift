import SwiftUI
import LyricsKit
import NowPlaying
import LyricsUI

/// Main window: header, centered line list, optional right-side debug HUD.
/// A TimelineView probe reads the playback clock every frame and pushes the
/// active line index into `activeIndex`; the list only depends on that state.
/// Lyrics fetch is wired via NowPlayingService.onTrackChange in the App —
/// never by this view — so it runs with the window closed or reopened.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(NowPlayingService.self) private var service
    @Environment(LyricsSession.self) private var session
    @Environment(KaraokeStyleStore.self) private var styleStore

    @State private var stats = FrameStats()
    @State private var palette = PaletteExtractor.fallback
    /// A/B for frame stats (P3b §8): background on/off.
    @AppStorage("ui.ambientBackground") private var ambientOn = true

    var body: some View {
        ZStack {
            AmbientBackground(colors: palette, enabled: ambientOn)
                .ignoresSafeArea()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    header
                        .padding(.top, 30)
                        .padding(.horizontal, 28)
                    lyricsBody
                }
                .frame(maxWidth: .infinity)

                if appState.showHUD {
                    Divider()
                    DebugHUD(service: service, session: session,
                             stats: stats)
                }
            }
        }
        .preferredColorScheme(.dark)
        .background(WindowResolver { appState.mainWindow = $0 })
        .onChange(of: service.artwork.image) { _, img in
            palette = PaletteExtractor.colors(from: img)
        }
    }

    private var header: some View {
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                artworkThumb
                if let t = service.track {
                    Text(t.title).font(.headline).layoutPriority(1)
                    Text("—").foregroundStyle(.secondary)
                    Text(t.artist).font(.subheadline).foregroundStyle(.secondary)
                    Text("· \(service.diagnostics.activePlayerName ?? t.playerBundleID)")
                        .font(.caption).foregroundStyle(.tertiary)
                } else {
                    Text("Nothing playing")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            HStack(spacing: 8) {
                sourceButton
                if session.trackOffsetMs != 0 {
                    Text("偏移 \(session.trackOffsetMs > 0 ? "+" : "")\(session.trackOffsetMs)ms")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                ForEach(session.warnings, id: \.self) { w in
                    Text(w).font(.caption).foregroundStyle(.yellow)
                }
            }
            .lineLimit(1)
        }
    }

    /// Small rounded artwork thumbnail (hidden while nothing fetched —
    /// a gap reads better than a placeholder icon).
    @ViewBuilder
    private var artworkThumb: some View {
        if let img = service.artwork.image {
            Image(nsImage: img)
                .resizable().aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .shadow(radius: 3, y: 1)
        }
    }

    /// "来源：QQ 音乐 · 逐字 ▾" + 缓存/手动/provisional badges — opens the
    /// source popover (also via ⌘L).
    private var sourceButton: some View {
        Button {
            appState.showSourcePopover = true
        } label: {
            HStack(spacing: 4) {
                if let src = session.chosenSource,
                   case .loaded(let doc) = session.state {
                    Text("来源：\(src.displayName) · \(doc.syncLevel.display)")
                } else {
                    Text("歌词来源")
                }
                if session.isProvisional {
                    Text("provisional").foregroundStyle(.yellow)
                }
                if session.isCacheHit {
                    Text("缓存").foregroundStyle(.blue)
                }
                if session.isManual {
                    Text("手动").foregroundStyle(.orange)
                }
                Text("▾").foregroundStyle(.tertiary)
            }
            .font(.caption).foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(
            get: { appState.showSourcePopover },
            set: { appState.showSourcePopover = $0 })) {
            SourcePopover(session: session)
        }
    }

    @ViewBuilder
    private var lyricsBody: some View {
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

private extension SyncLevel {
    var display: String {
        switch self {
        case .syllable: "逐字"
        case .line: "行级"
        case .plain: "文本"
        }
    }
}
