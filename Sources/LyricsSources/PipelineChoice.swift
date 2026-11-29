import Foundation
import LyricsKit

/// Pure post-fetch selection (P2b §4): truncated drop, cross-source
/// version agreement, choice ranking, translation backfill, instrumental,
/// video/duration warnings. No I/O — all inputs arrive as SourceReports.
extension LyricsPipeline {

    /// A doc agrees with another when normalized-text matching gives a
    /// match ratio ≥ 0.3 and |median start delta| ≤ 1000 ms.
    static func agree(_ a: LyricsDocument, _ b: LyricsDocument)
        -> (agree: Bool, deltaMs: Int?, ratio: Double) {
        var used = Set<Int>()
        var deltas: [Int] = []
        var matched = 0
        let bNorm = b.lines.map { TextNormalize.title($0.text) }
        for l in a.lines {
            let n = TextNormalize.title(l.text)
            guard !n.isEmpty,
                  let j = bNorm.indices.first(where: {
                      !used.contains($0) && bNorm[$0] == n }) else { continue }
            used.insert(j)
            matched += 1
            deltas.append(l.startMs - b.lines[j].startMs)
        }
        let ratio = a.lines.isEmpty || b.lines.isEmpty
            ? 0 : Double(matched) / Double(max(a.lines.count, b.lines.count))
        guard matched >= 3 else { return (false, nil, ratio) }
        deltas.sort()
        let median = deltas[deltas.count / 2]
        return (ratio >= 0.3 && abs(median) <= 1000, median, ratio)
    }

    static func choose(reports: [SourceReport], track: TrackRef,
                     possiblyVideo: Bool) -> PipelineResult {
        var reps = reports

        // 1. Truncated docs are dropped from contention.
        for i in reps.indices {
            if reps[i].doc != nil,
               (reps[i].quality?.suspectTruncated) == true {
                reps[i].status = .truncated
                reps[i].doc = nil
            }
        }

        let docs = reps.filter { $0.doc != nil }
        let anyInstrumental = reps.contains {
            $0.status == .instrumental }
        let allErrored = reps.allSatisfy {
            if case .error = $0.status { return true }; return false }

        // 2. Instrumental: some source says so and nobody has a lyric doc.
        if docs.isEmpty, anyInstrumental {
            return .instrumental(reps)
        }

        // 3. Version agreement (needs ≥3 docs to convict a mismatch).
        if docs.count >= 2 {
            let adj: [[Bool]] = docs.enumerated().map { (i, a) in
                docs.enumerated().map { (j, b) in
                    i == j || agree(a.doc!, b.doc!).agree } }
            // Median delta vs the first agreeing partner, for display.
            for i in docs.indices {
                if let j = docs.indices.first(where: { $0 != i && adj[i][$0] }) {
                    let d = agree(docs[i].doc!, docs[j].doc!).deltaMs
                    reps[sourceIndex(of: docs[i], in: reps)].agreeDeltaMs = d
                }
            }
            if docs.count >= 3 {
                for i in docs.indices {
                    let others = docs.indices.filter { $0 != i }
                    let disagreesAll = others.allSatisfy { !adj[i][$0] }
                    let othersAgree = others.allSatisfy { j in
                        others.allSatisfy { k in adj[j][k] } }
                    if disagreesAll, othersAgree {
                        reps[sourceIndex(of: docs[i], in: reps)].status =
                            .versionMismatch
                    }
                }
            } else {
                // Exactly 2 docs disagreeing ⇒ keep both, note "disagree".
                if !adj[0][1] {
                    for i in docs.indices {
                        reps[sourceIndex(of: docs[i], in: reps)].status =
                            .available("disagree")
                    }
                }
            }
        }

        // 4. Rank eligible docs: syncLevel → score tier → source priority.
        let eligible = docs.filter { r in
            if case .versionMismatch = r.status { return false }
            if case .available(let s) = r.status, s == "disagree" { return true }
            if case .available = r.status { return true }
            return false
        }
        func syncRank(_ r: SourceReport) -> Int {
            switch r.doc?.syncLevel {
            case .syllable: 3
            case .line: 2
            case .plain: 1
            default: 0
            }
        }
        let ranked = eligible.sorted { a, b in
            if syncRank(a) != syncRank(b) { return syncRank(a) > syncRank(b) }
            let ta = MatchScorer.tier(for: a.score ?? 0)
            let tb = MatchScorer.tier(for: b.score ?? 0)
            if ta != tb { return ta > tb }
            return a.source.priority < b.source.priority
        }

        guard let winner = ranked.first else {
            return finishNoResult(reps, possiblyVideo: possiblyVideo,
                                  allErrored: allErrored)
        }

        // 5. Winner + per-source status bookkeeping.
        var doc = winner.doc!
        var warnings: [String] = []
        for i in reps.indices {
            if reps[i].source == winner.source {
                reps[i].status = .chosen
            } else if case .available(let s) = reps[i].status,
                      reps[i].doc != nil, s.isEmpty {
                reps[i].status = .available(notChosenReason(
                    reps[i], winner: winner))
            }
        }
        if let qd = track.durationMs, let cd = winner.candidate?.durationMs {
            let d = abs(qd - cd)
            if d > 3_500, d <= 8_000 {
                warnings.append(String(
                    format: "时长相差 %.1f s，可能不是同一版本", Double(d) / 1000.0))
            }
        }
        if possiblyVideo {
            warnings.append("视频音频可能与录音室版不同，时间轴仅供参考")
        }

        // 6. Translation backfill by normalized-text equality only.
        var backfill: Backfill?
        if doc.lines.allSatisfy({ $0.translation == nil }) {
            // Donors: other eligible (non-mismatched) docs, ranked order.
            for donor in ranked.dropFirst() where donor.doc != nil {
                var map: [String: String] = [:]
                for l in donor.doc!.lines {
                    if let t = l.translation {
                        map[TextNormalize.title(l.text)] = t
                    }
                }
                var count = 0
                for i in doc.lines.indices {
                    if doc.lines[i].translation == nil,
                       let t = map[TextNormalize.title(doc.lines[i].text)] {
                        doc.lines[i].translation = t
                        count += 1
                    }
                }
                if count > 0 {
                    backfill = Backfill(count: count, from: donor.source)
                    break
                }
            }
        }

        return .hit(PipelineHit(
            doc: doc, source: winner.source, candidate: winner.candidate!,
            score: winner.score ?? 0, statuses: reps,
            warnings: warnings, cleaning: winner.cleaning,
            quality: winner.quality, backfill: backfill))
    }

    private static func sourceIndex(of r: SourceReport,
                                    in reps: [SourceReport]) -> Int {
        reps.firstIndex { $0.source == r.source } ?? 0
    }

    private static func notChosenReason(_ r: SourceReport,
                                        winner: SourceReport) -> String {
        func rank(_ s: SyncLevel?) -> Int {
            switch s { case .syllable: 3; case .line: 2; case .plain: 1
            default: 0 }
        }
        if rank(r.doc?.syncLevel) < rank(winner.doc?.syncLevel) {
            return "lower sync level"
        }
        let t1 = MatchScorer.tier(for: r.score ?? 0)
        let t2 = MatchScorer.tier(for: winner.score ?? 0)
        if t1 != t2 { return "lower tier (\(t1.rawValue)<\(t2.rawValue))" }
        return "source priority"
    }

    private static func finishNoResult(_ reps: [SourceReport],
                                       possiblyVideo: Bool,
                                       allErrored: Bool) -> PipelineResult {
        if allErrored, !reps.isEmpty { return .failed(reps) }
        let reasons = reps.map { r -> String in
            switch r.status {
            case .noCandidates: return "\(r.source.rawValue): no candidates"
            case .allRejected(let why):
                return "\(r.source.rawValue): all rejected (\(why))"
            case .error(let e): return "\(r.source.rawValue): \(e)"
            case .truncated: return "\(r.source.rawValue): truncated"
            case .instrumental: return "\(r.source.rawValue): instrumental"
            case .empty: return "\(r.source.rawValue): empty"
            case .pending: return "\(r.source.rawValue): pending"
            case .versionMismatch:
                return "\(r.source.rawValue): version mismatch"
            case .available(let w):
                return "\(r.source.rawValue): available (\(w))"
            case .chosen: return "\(r.source.rawValue): chosen"
            }
        }
        // All sources rejected on duration AND the audio looks like an
        // MV/live ⇒ the "可能非原版" message.
        let allDuration = !reps.isEmpty && reps.allSatisfy {
            if case .allRejected(let why) = $0.status {
                return why.contains("duration")
            }
            if case .noCandidates = $0.status { return true }
            return false
        } && reps.contains {
            if case .allRejected(let why) = $0.status {
                return why.contains("duration")
            }
            return false
        }
        if possiblyVideo, allDuration {
            return .noResult(
                reasons: ["时长相差 ≥8s：可能是 MV/现场版音频，未配词"],
                statuses: reps)
        }
        return .noResult(reasons: reasons, statuses: reps)
    }
}
