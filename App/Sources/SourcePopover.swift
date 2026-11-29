import SwiftUI
import LyricsKit
import LyricsSources

/// "歌词来源" popover (P2c §3): per-source status, every evaluated
/// candidate (accepted and rejected — the user may know better), manual
/// pick → persistent override. Also hosts 重新搜索 / 恢复自动 and the
/// per-song offset controls.
struct SourcePopover: View {
    var session: LyricsSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                controls
                Divider()
                ForEach(Array(session.statuses.enumerated()),
                        id: \.offset) { _, r in
                    sourceSection(r)
                }
            }
            .padding(14)
        }
        .frame(width: 420, height: 380)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button("重新搜索") { session.research() }
                .controlSize(.small)
            if session.isManual {
                Button("恢复自动") { session.clearOverride() }
                    .controlSize(.small)
            }
            Spacer()
            Text("偏移 \(session.trackOffsetMs > 0 ? "+" : "")\(session.trackOffsetMs)ms")
                .font(.caption).foregroundStyle(.secondary)
            Button("−50") { session.bumpOffset(-50) }.controlSize(.mini)
            Button("+50") { session.bumpOffset(50) }.controlSize(.mini)
            if session.trackOffsetMs != 0 {
                Button("重置") { session.resetOffset() }.controlSize(.mini)
            }
        }
    }

    private func sourceSection(_ r: SourceReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(r.source.displayName).font(.headline)
                Text(statusLine(r)).font(.caption)
                    .foregroundStyle(.secondary)
            }
            if r.evaluated.isEmpty, r.candidate == nil {
                Text("  （无候选列表 — 缓存条目）")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            if let c = r.candidate, r.evaluated.isEmpty {
                candidateRow(r, candidate: c,
                             outcome: nil, chosen: true)
            }
            ForEach(Array(r.evaluated.enumerated()), id: \.offset) { _, e in
                candidateRow(r, candidate: e.candidate,
                             outcome: e.outcome,
                             chosen: r.candidate?.id == e.candidate.id)
            }
        }
    }

    private func statusLine(_ r: SourceReport) -> String {
        switch r.status {
        case .chosen: return "已选用 \(r.doc?.syncLevel.rawValue ?? "")"
        case .available(let w): return w.isEmpty ? "可用" : "可用（\(w)）"
        case .noCandidates: return "无候选"
        case .allRejected(let w): return "全部淘汰：\(w)"
        case .truncated: return "疑似截断"
        case .versionMismatch: return "版本不一致"
        case .instrumental: return "纯音乐"
        case .empty: return "无内容"
        case .pending: return "搜索中…"
        case .error(let e): return "错误：\(e)"
        }
    }

    private func candidateRow(_ r: SourceReport,
                              candidate c: LyricsSearchCandidate,
                              outcome: CandidateEvaluation.Outcome?,
                              chosen: Bool) -> some View {
        Button {
            session.pickCandidate(c, source: r.source)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: chosen ? "checkmark.circle.fill"
                      : "circle")
                    .foregroundStyle(chosen ? .green : .secondary)
                    .font(.caption)
                Text("\(c.title) — \(c.artists.joined(separator: ", "))")
                    .lineLimit(1)
                if let d = c.durationMs {
                    Text(String(format: "%d:%02d", d / 60_000,
                                (d / 1000) % 60))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                switch outcome {
                case .scored(let s):
                    Text(String(format: "%.1f", s))
                        .foregroundStyle(.secondary)
                case .rejected(let why):
                    Text("✗ \(why)").foregroundStyle(.orange)
                        .lineLimit(1)
                case nil:
                    Text(chosen ? "当前" : "")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
