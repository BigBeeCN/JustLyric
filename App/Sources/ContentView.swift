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

    @State private var activeIndex: Int?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                    .padding(.top, 14)
                lyricsBody
            }
            .frame(maxWidth: .infinity)

            if appState.showHUD {
                Divider()
                DebugHUD(service: service, session: session)
            }
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: service.trackGeneration) { _, _ in activeIndex = nil }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let t = service.track {
                Text(t.title).font(.headline)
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
            TimelineView(.animation) { _ in
                let idx = currentIndex(in: doc)
                Color.clear
                    .frame(width: 0, height: 0)
                    .onChange(of: idx) { _, new in activeIndex = new }
                    .onAppear { activeIndex = idx }
            }
            LyricsLinesView(lines: doc.lines, activeIndex: activeIndex)
        case .noResult(let reasons):
            Spacer()
            Text("No lyrics found").foregroundStyle(.secondary)
            if let r = reasons.first {
                Text(r).font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
        case .failed(let err):
            Spacer()
            Text("Lyrics failed").foregroundStyle(.secondary)
            Text(err).font(.caption).foregroundStyle(.tertiary)
            Spacer()
        }
    }

    private func currentIndex(in doc: LyricsDocument) -> Int? {
        let posSec = service.clock.position(atHost: HostClock.now())
            + service.diagnosticOffsetMs / 1000.0
        return LineLocator.index(at: Int((posSec * 1000).rounded()), in: doc.lines)
    }
}
