import SwiftUI
import NowPlaying
import LyricsUI

/// Wide-mode left column (P3c-1): square artwork, title/artist + "…"
/// menu, draggable progress, transport, and — for AppleScript players
/// only — a volume row. The panel is vertically centered with ~40 pt
/// of horizontal padding.
struct LeftPanelView: View {
    var service: NowPlayingService
    var session: LyricsSession
    var appState: AppState
    @Binding var showTranslation: Bool
    /// Allocated column size — artwork fits inside it.
    var width: CGFloat
    var height: CGFloat

    @State private var dragFraction: Double?

    private var artworkSize: CGFloat {
        max(120, min(width - 80, height * 0.5))
    }

    private var durationMs: Double {
        Double(service.track?.durationMs ?? 0)
    }

    /// Displayed (offset-carrying) position fraction, or the drag's.
    private var fraction: Double {
        if let d = dragFraction { return d }
        guard durationMs > 0 else { return 0 }
        return min(1, max(0, service.position * 1000 / durationMs))
    }

    private var elapsed: Double {
        fraction * durationMs
    }

    private var remaining: Double {
        max(0, durationMs - elapsed)
    }

    var body: some View {
        VStack(spacing: 18) {
            artwork
            titleBlock
            progressRow
            transportRow
            if PlayerControlLogic.volumeSupported(
                mode: service.arbitrationMode,
                activeBundleID: service.activeBundleID) {
                volumeRow
            }
        }
        .padding(.horizontal, 40)
        .frame(maxHeight: .infinity)
        .foregroundStyle(.white)
    }

    // MARK: - Artwork

    private var artwork: some View {
        Group {
            if let img = service.artwork.image {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(0.08))
                    Image(systemName: "music.note")
                        .font(.system(size: artworkSize / 4))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
        }
        .frame(width: artworkSize, height: artworkSize)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }

    // MARK: - Title + menu

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(service.track?.title ?? "")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                Text(service.track?.artist ?? "")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TrackMenuButton(session: session, appState: appState,
                            showTranslation: $showTranslation)
        }
    }

    // MARK: - Progress

    private var progressRow: some View {
        TimelineView(.animation) { _ in
            VStack(spacing: 5) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.white.opacity(0.22))
                            .frame(height: 4)
                        Capsule()
                            .fill(.white.opacity(0.85))
                            .frame(width: max(4, fraction
                                              * g.size.width), height: 4)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            dragFraction = min(1, max(
                                0, v.location.x / g.size.width))
                        }
                        .onEnded { _ in
                            if let f = dragFraction {
                                appState.control?.seek(
                                    toDisplayedMs: f * durationMs)
                            }
                            dragFraction = nil
                        })
                }
                .frame(height: 12)
                HStack {
                    Text(Self.mmss(elapsed))
                    Spacer()
                    Text("-" + Self.mmss(remaining))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private static func mmss(_ ms: Double) -> String {
        let s = Int(max(0, ms)) / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Transport + volume

    private var transportRow: some View {
        HStack(spacing: 40) {
            transport("backward.fill", size: 24) {
                appState.control?.send(.previous)
            }
            transport(service.playing ? "pause.fill" : "play.fill",
                      size: 34) {
                appState.control?.send(.playPause)
            }
            transport("forward.fill", size: 24) {
                appState.control?.send(.next)
            }
        }
    }

    private func transport(_ icon: String, size: Double,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    /// Spotify/Music `sound volume` (0–100) via the JXA helper —
    /// debounced so a drag doesn't queue a burst of Apple Events.
    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
            Slider(value: Binding(
                get: { volOverride ?? Double(service.volume ?? 50) },
                set: { v in
                    volOverride = v
                    volumeTask?.cancel()
                    volumeTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        guard !Task.isCancelled else { return }
                        appState.control?.setVolume(Int(v.rounded()))
                        volOverride = nil
                    }
                }), in: 0...100)
            .tint(.white)
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.system(size: 12))
        .foregroundStyle(.white.opacity(0.6))
    }

    @State private var volOverride: Double?
    @State private var volumeTask: Task<Void, Never>?
}
