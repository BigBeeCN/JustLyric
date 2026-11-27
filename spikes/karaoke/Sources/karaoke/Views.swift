import SwiftUI

// MARK: - Scenes

enum SceneKind: String {
    case single = "single"
    case stress = "stress"
}

struct KaraokeScene: View {
    let kind: SceneKind
    let clock: FakeClock
    let metrics: Metrics
    let lines: [KaraokeLine]

    var body: some View {
        TimelineView(.animation) { ctx in
            let _ = metrics.tick()
            let pos = clock.positionMs
            switch kind {
            case .single:
                SingleScene(lines: lines, positionMs: pos, metrics: metrics)
            case .stress:
                StressScene(lines: lines, positionMs: pos, metrics: metrics)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.07))
    }
}

/// One active karaoke line at large size; cycles EN → CJK → wrapped.
struct SingleScene: View {
    let lines: [KaraokeLine]
    let positionMs: Double
    let metrics: Metrics

    var body: some View {
        VStack {
            Spacer()
            ForEach(lines.indices, id: \.self) { i in
                let line = lines[i]
                let active = positionMs >= Double(line.startMs) - 200
                    && positionMs <= Double(line.endMs) + Double(line.gapAfterMs)
                if active {
                    karaokeText(line)
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(.white)
                        .textRenderer(KaraokeRenderer(positionMs: positionMs,
                                                      metrics: metrics))
                        .frame(maxWidth: 700)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// 12 visible lines; the currently-sung line is large, the rest small+dim.
struct StressScene: View {
    let lines: [KaraokeLine]
    let positionMs: Double
    let metrics: Metrics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(lines.indices, id: \.self) { i in
                    let line = lines[i]
                    let active = positionMs >= Double(line.startMs)
                        && positionMs <= Double(line.endMs)
                    if active {
                        karaokeText(line)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.white)
                            .textRenderer(KaraokeRenderer(positionMs: positionMs,
                                                          metrics: metrics))
                    } else {
                        Text(line.text)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white.opacity(0.25))
                    }
                }
            }
            .padding(24)
        }
        .scrollDisabled(true)
    }
}
