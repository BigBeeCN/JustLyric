import SwiftUI

/// A lyric row with the AM hover plate (white 0.08, radius 10, inset
/// −8 v / −12 h) and click-to-seek. Owns its hover state — one @State
/// per row.
/// A lyric row with the AM hover plate (white 0.08, radius 10, inset
/// −8 v / −12 h) and click-to-seek. Owns its hover state — one @State
/// per row.
struct SeekableRow<Content: View>: View {
    var alignment: Alignment = .leading
    @ViewBuilder var content: Content
    var onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(Rectangle())
            .background {
                if hovering {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.white.opacity(0.08))
                        .padding(.vertical, -8)
                        .padding(.horizontal, -12)
                }
            }
            .onHover { hovering = $0 }
            .onTapGesture { onTap() }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
