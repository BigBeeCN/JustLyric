import Foundation
import LyricsKit
import NowPlaying
import LyricsSources

// MARK: - lyrics

enum LyricsCommand {
    static func run(title: String, artist: String,
                    album: String?, durationMs: Int?,
                    showRemoved: Bool = false) async {
        let artists = artist
            .components(separatedBy: CharacterSet(charactersIn: ",;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let query = TrackQuery(title: title, artists: artists,
                               album: album, durationMs: durationMs)

        let report = await LyricsService().fetch(query)
        print("fetch \(report.elapsedMs) ms")

        func sourceTable(_ reps: [SourceReport]) {
            for r in reps {
                let s = describe(r)
                print("  \(r.source.tag) \(r.source.displayName): \(s)")
            }
        }
        func describe(_ r: SourceReport) -> String {
            var parts = [statusText(r)]
            if let c = r.candidate {
                parts.append("\(c.title) — \(c.artists.joined(separator: ", "))")
            }
            if let s = r.score {
                parts.append(String(format: "score=%.1f", s))
            }
            if let d = r.doc {
                let tr = d.lines.filter { $0.translation != nil }.count
                parts.append("\(d.syncLevel.rawValue) \(d.lines.count)L tr=\(tr)")
            }
            if let q = r.quality {
                parts.append("cov=" + (q.coverage.map {
                    String(format: "%.0f%%", $0 * 100) } ?? "n/a")
                    + (q.suspectTruncated ? " TRUNCATED" : ""))
            }
            if let d = r.agreeDeltaMs { parts.append("Δ=\(d)ms") }
            return parts.joined(separator: "  ")
        }
        func statusText(_ r: SourceReport) -> String {
            switch r.status {
            case .chosen: return "chosen"
            case .available(let w): return "available\(w.isEmpty ? "" : " (\(w))")"
            case .noCandidates: return "noCandidates"
            case .allRejected(let w): return "allRejected (\(w))"
            case .truncated: return "truncated"
            case .versionMismatch: return "versionMismatch"
            case .instrumental: return "instrumental"
            case .empty: return "empty"
            case .pending: return "pending"
            case .error(let e): return "error(\(e))"
            }
        }

        switch report.result {
        case .hit(let hit):
            print("HIT score=\(String(format: "%.1f", hit.score)) "
                  + "\(hit.candidate.title) — \(hit.candidate.artists.joined(separator: ", "))"
                  + " [\(hit.source.displayName)]")
            sourceTable(hit.statuses)
            for w in hit.warnings { print("warning: \(w)") }
            if let b = hit.backfill {
                print("backfill: +\(b.count) translations from \(b.from.displayName)")
            }
            if let cl = hit.cleaning {
                print("cleaning: \(cl.summary)")
                if showRemoved {
                    for rule in ["credits", "title", "sections",
                                 "interleave", "fakegrid"] {
                        guard let list = cl.removed[rule],
                              !list.isEmpty else { continue }
                        print("  removed \(rule) (\(list.count)):")
                        for t in list { print("    - \(t)") }
                    }
                } else {
                    for (rule, ex) in cl.examples
                            .sorted(by: { $0.key < $1.key }) {
                        print("  \(rule) e.g.: \(ex.joined(separator: " | "))")
                    }
                }
            }
            let doc = hit.doc
            if let q = hit.quality {
                let cov = q.coverage.map { String(format: "%.0f%%", $0 * 100) } ?? "n/a"
                print("quality: \(q.syncLevel.rawValue) lines=\(q.lineCount) "
                      + "sylRatio=\(String(format: "%.2f", q.syllableLineRatio)) "
                      + "coverage=\(cov)\(q.suspectTruncated ? " TRUNCATED" : "")")
            }
            let translations = doc.lines.filter { $0.translation != nil }.count
            let agL = doc.lines.filter { $0.agent == .primary }.count
            let agR = doc.lines.filter { $0.agent == .secondary }.count
            print("syncLevel=\(doc.syncLevel.rawValue) lines=\(doc.lines.count) "
                  + "credits=\(doc.credits.count) translations=\(translations)"
                  + (agL + agR > 0 ? " agents L=\(agL) R=\(agR)" : ""))
            for line in doc.lines.prefix(15) {
                let mm = line.startMs / 60000
                let ss = (line.startMs % 60000) / 1000
                let ms = line.startMs % 1000
                let a = line.agent == .secondary ? "R"
                    : line.agent == .primary ? "L" : " "
                print(String(format: "  [%02d:%02d.%03d] %@ %@", mm, ss, ms, a, line.text))
                if let tr = line.translation {
                    print("            ↳ \(tr)")
                }
                if let sub = line.subLine {
                    print("            ∿ \(sub.text)")
                }
            }
        case .instrumental(let statuses):
            print("INSTRUMENTAL 纯音乐")
            sourceTable(statuses)
        case .noResult(let reasons, let statuses):
            print("NORESULT: \(reasons.joined(separator: "; "))")
            sourceTable(statuses)
        case .failed(let statuses):
            print("FAILED: all sources errored")
            sourceTable(statuses)
        }
    }
}
