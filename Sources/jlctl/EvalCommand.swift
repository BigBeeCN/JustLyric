import Foundation
import LyricsKit
import NowPlaying
import LyricsSources

// MARK: - eval

/// `jlctl eval <file>` — runs the full multi-source pipeline per playlist
/// track and scores against `expect` (sync must match exactly; `none` =
/// noResult/instrumental outcome; `translation: true` ⇒ chosen doc has
/// ≥50 % of lines translated).
enum EvalCommand {

    struct EvalTrack: Decodable {
        let id: String
        let title: String
        let artist: String
        let durationMs: Int?
        let player: String?
        let expect: Expect
    }
    struct Expect: Decodable {
        let sync: String
        let translation: Bool?
        let note: String?
    }
    struct Playlist: Decodable { let tracks: [EvalTrack] }

    struct TrackResult {
        var id, title, expectedSync, note: String
        var compactStatuses: String
        var chosenSource: String
        var chosenSync: String
        var translations: Int
        var backfilled: Int
        var coverage: String
        var warnings: [String]
        var passed: Bool
        var failWhy: String?
        var elapsedMs: Int
    }

    static func run(file: String, jsonPath: String?,
                    delayMs: Int = 500) async {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
              let list = try? JSONDecoder().decode(Playlist.self, from: data)
        else {
            fputs("eval: cannot read \(file)\n", stderr)
            exit(2)
        }
        let service = LyricsService()
        var results: [TrackResult] = []

        var first = true
        for t in list.tracks {
            if !first, delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            first = false
            // No player ⇒ model a trusted music player (Spotify); browser
            // bundles get video cleanup + possiblyVideo.
            let track = TrackRef(
                playerBundleID: t.player ?? "com.spotify.client",
                title: t.title, artist: t.artist,
                durationMs: t.durationMs)
            let t0 = Date()
            fputs("eval: [\(t.id)] \(t.title) — fetching\n", stderr)
            let report = await service.fetch(track: track)
            let elapsed = Int(Date().timeIntervalSince(t0) * 1000)
            fputs("eval: [\(t.id)] done in \(elapsed) ms\n", stderr)
            results.append(score(t, report: report, elapsedMs: elapsed))
        }

        // Table
        for r in results {
            let row = r.id.padded(to: 5) + " "
                + r.title.padded(to: 42) + " "
                + r.compactStatuses.padded(to: 22) + " "
                + ("\(r.chosenSource)/\(r.chosenSync)").padded(to: 14) + " "
                + ("tr=\(r.translations)\(r.backfilled > 0 ? "(+\(r.backfilled))" : "") cov=\(r.coverage)")
                .padded(to: 22) + " "
                + (r.passed ? "PASS" : "FAIL \(r.failWhy ?? "")")
            print(row)
            for w in r.warnings { print("      warn: \(w)") }
        }

        // Summary
        let passed = results.filter(\.passed).count
        let wantSyl = results.filter { $0.expectedSync == "syllable" }
        let gotSyl = wantSyl.filter { $0.chosenSync == "syllable" }
        var sourceHits: [String: Int] = [:]
        for r in results where r.chosenSource != "—" {
            sourceHits[r.chosenSource, default: 0] += 1
        }
        let errors = results.filter { $0.compactStatuses.contains("err") }
        print("")
        print("PASS \(passed)/\(results.count)  "
              + "word-level \(gotSyl.count)/\(wantSyl.count)  "
              + "chosen-by \(sourceHits.map { "\($0.key):\($0.value)" }.sorted().joined(separator: " "))"
              + (errors.isEmpty ? "" : "  errors: \(errors.count)"))

        if let jsonPath {
            var rows: [[String: Any]] = []
            for r in results {
                rows.append([
                    "id": r.id, "title": r.title,
                    "expected": r.expectedSync, "note": r.note,
                    "statuses": r.compactStatuses,
                    "chosenSource": r.chosenSource,
                    "chosenSync": r.chosenSync,
                    "translations": r.translations,
                    "backfilled": r.backfilled,
                    "coverage": r.coverage,
                    "warnings": r.warnings,
                    "pass": r.passed,
                    "failWhy": r.failWhy ?? NSNull(),
                    "elapsedMs": r.elapsedMs,
                ])
            }
            let obj: [String: Any] = [
                "pass": passed, "total": results.count,
                "wordLevelHits": gotSyl.count,
                "wordLevelExpected": wantSyl.count,
                "sourceHits": sourceHits,
                "tracks": rows,
            ]
            if let out = try? JSONSerialization.data(
                withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
                try? out.write(to: URL(fileURLWithPath: jsonPath))
            }
        }
    }

    /// Compact per-source status: `Q:syl N:line K:✗ L:line*`
    /// (`*` = versionMismatch).
    private static func compact(_ r: SourceReport) -> String {
        var s: String
        switch r.status {
        case .chosen:
            s = r.doc.map { shortSync($0.syncLevel) } ?? "ok"
        case .available(let w):
            s = w == "disagree"
                ? "split"
                : (r.doc.map { shortSync($0.syncLevel) } ?? "ok")
        case .noCandidates: s = "✗"
        case .allRejected: s = "rej"
        case .truncated: s = "trunc"
        case .versionMismatch:
            s = (r.doc.map { shortSync($0.syncLevel) } ?? "ok") + "*"
        case .instrumental: s = "instr"
        case .empty: s = "empty"
        case .pending: s = "…"
        case .error: s = "err"
        }
        return "\(r.source.tag):\(s)"
    }

    private static func shortSync(_ l: SyncLevel) -> String {
        switch l { case .syllable: "syl"; case .line: "line"; case .plain: "plain" }
    }

    private static func score(_ t: EvalTrack, report: LyricsFetchReport,
                              elapsedMs: Int) -> TrackResult {
        var chosenSource = "—", chosenSync = "none"
        var translations = 0, backfilled = 0, lineCount = 0
        var coverage = "—", warnings: [String] = []
        var statuses: [SourceReport] = []
        switch report.result {
        case .hit(let h):
            chosenSource = h.source.tag
            chosenSync = h.doc.syncLevel.rawValue
            translations = h.doc.lines.filter { $0.translation != nil }.count
            lineCount = h.doc.lines.count
            backfilled = h.backfill?.count ?? 0
            coverage = h.quality?.coverage.map {
                String(format: "%.0f%%", $0 * 100) } ?? "n/a"
            warnings = h.warnings
            statuses = h.statuses
        case .instrumental(let s):
            chosenSync = "instrumental"; statuses = s
        case .noResult(let reasons, let s):
            warnings = reasons; statuses = s
        case .failed(let s):
            warnings = ["all sources failed"]; statuses = s
        }

        let compactStr = LyricsSource.allCases.map { src in
            statuses.first { $0.source == src }.map { compact($0) }
                ?? "\(src.tag):—"
        }.joined(separator: " ")

        var passed = true, why = ""
        let expected = t.expect.sync
        let syncOK = switch expected {
        case "none": chosenSync == "none" || chosenSync == "instrumental"
        case "instrumental": chosenSync == "instrumental"
        default: chosenSync == expected
        }
        if !syncOK {
            passed = false
            why = "sync \(chosenSync) ≠ \(expected)"
        }
        if (t.expect.translation ?? false), chosenSync != "none",
           chosenSync != "instrumental" {
            if lineCount == 0 || Double(translations) / Double(lineCount) < 0.5 {
                passed = false
                why += (why.isEmpty ? "" : "; ")
                    + "translation \(translations)/\(lineCount)"
            }
        }
        return TrackResult(
            id: t.id, title: t.title, expectedSync: expected,
            note: t.expect.note ?? "",
            compactStatuses: compactStr,
            chosenSource: chosenSource, chosenSync: chosenSync,
            translations: translations, backfilled: backfilled,
            coverage: coverage, warnings: warnings,
            passed: passed, failWhy: why.isEmpty ? nil : why,
            elapsedMs: elapsedMs)
    }
}

private extension String {
    /// Display-width pad (CJK counts double) for the eval table.
    func padded(to width: Int) -> String {
        var w = 0
        for sc in unicodeScalars { w += (sc.value > 0x2E7F ? 2 : 1) }
        return w >= width ? self : self + String(repeating: " ", count: width - w)
    }
}
