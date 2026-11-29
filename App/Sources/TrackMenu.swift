import SwiftUI
import LyricsKit
import LyricsSources
import LyricsUI

/// The "…" menu next to the title (P3c-1): source + badges header row,
/// warnings, 歌词来源 popover entry, per-song offset, translation and
/// debug-panel toggles. Used by both the wide left panel and the
/// narrow compact header.
struct TrackMenuButton: View {
    var session: LyricsSession
    var appState: AppState
    @Binding var showTranslation: Bool

    var body: some View {
        Menu {
            if let src = session.chosenSource,
               case .loaded(let doc) = session.state {
                Text("来源：\(src.displayName) · \(doc.syncLevel.display)")
                if !badges.isEmpty {
                    Text(badges.joined(separator: " · "))
                }
            }
            ForEach(session.warnings, id: \.self) { w in
                Text(w).foregroundStyle(.yellow)
            }
            Divider()
            Button("歌词来源…") { appState.showSourcePopover = true }
            Menu("偏移 \(session.trackOffsetMs > 0 ? "+" : "")"
                 + "\(session.trackOffsetMs)ms") {
                Button("−50") { session.bumpOffset(-50) }
                Button("+50") { session.bumpOffset(50) }
                Button("重置") { session.resetOffset() }
                    .disabled(session.trackOffsetMs == 0)
            }
            Divider()
            Toggle("显示译文", isOn: $showTranslation)
            Toggle("调试面板", isOn: Binding(
                get: { appState.showHUD },
                set: { appState.showHUD = $0 }))
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.15),
                                in: Circle())
                if !session.warnings.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.yellow)
                        .offset(x: 2, y: -2)
                }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .popover(isPresented: Binding(
            get: { appState.showSourcePopover },
            set: { appState.showSourcePopover = $0 })) {
            SourcePopover(session: session)
        }
    }

    /// 缓存 / 手动 / provisional badges, same styling as the old header.
    private var badges: [String] {
        var out: [String] = []
        if session.isCacheHit { out.append("缓存") }
        if session.isManual { out.append("手动") }
        if session.isProvisional { out.append("provisional") }
        return out
    }
}
