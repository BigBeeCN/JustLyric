import SwiftUI
import LyricsKit

/// Line-level lyric list: active line large + white, others dimmed, animated
/// scroll to center. Depends only on `lines` + `activeIndex` — callers drive
/// the index from the playback clock.
public struct LyricsLinesView: View {
    public var lines: [LyricLine]
    public var activeIndex: Int?

    public init(lines: [LyricLine], activeIndex: Int?) {
        self.lines = lines
        self.activeIndex = activeIndex
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        VStack(spacing: 3) {
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.system(
                                    size: i == activeIndex ? 26 : 17,
                                    weight: i == activeIndex ? .bold : .medium))
                                .foregroundStyle(
                                    i == activeIndex
                                        ? Color.white
                                        : Color.white.opacity(0.35))
                            if let tr = line.translation, !tr.isEmpty {
                                Text(tr)
                                    .font(.system(
                                        size: i == activeIndex ? 15 : 12,
                                        weight: .regular))
                                    .foregroundStyle(
                                        i == activeIndex
                                            ? Color.white.opacity(0.7)
                                            : Color.white.opacity(0.22))
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .id(i)
                    }
                }
                .padding(.vertical, 180)
                .padding(.horizontal, 40)
            }
            .onChange(of: activeIndex) { _, new in
                guard let new else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(new, anchor: .center)
                }
            }
        }
    }
}
