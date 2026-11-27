import Foundation

// lyricsctl — Spike B: are the Chinese lyric sources alive today?
//   lyricsctl probe  --title T --artist A [--album X] [--duration-ms N]
//   lyricsctl search --title T --artist A [--album X] [--duration-ms N]
//   lyricsctl fetch  --source qq|netease|kugou|lrclib --id ID
//                    [--mid M] [--accesskey K] [--raw]

setvbuf(stdout, nil, _IONBF, 0)

struct Args {
    var values: [String: String] = [:]
    init(_ argv: [String]) {
        var i = 0
        while i < argv.count {
            if argv[i].hasPrefix("--"), i + 1 < argv.count, !argv[i + 1].hasPrefix("--") {
                values[String(argv[i].dropFirst(2))] = argv[i + 1]
                i += 2
            } else if argv[i].hasPrefix("--") {
                values[String(argv[i].dropFirst(2))] = "true"
                i += 1
            } else { i += 1 }
        }
    }
    func opt(_ k: String) -> String? { values[k] }
    func has(_ k: String) -> Bool { values[k] != nil }
}

var argv = Array(CommandLine.arguments.dropFirst())
let command = argv.isEmpty ? "probe" : argv.removeFirst()
let args = Args(argv)

func makeQuery() throws -> TrackQuery {
    guard let title = args.opt("title") else {
        throw LyricsError.malformed("missing --title")
    }
    return TrackQuery(
        title: title,
        artists: (args.opt("artist") ?? "").split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        },
        album: args.opt("album"),
        durationMs: args.opt("duration-ms").flatMap(Int.init)
    )
}

struct ProbeOutcome {
    var status: String
    var candidateDesc: String = "-"
    var syncLevel: String = "-"
    var lineCount = 0
    var syllableCount = 0
    var translationCount = 0
    var firstLines: [String] = []
    var raw: String?
}

func describe(_ c: LyricsSearchCandidate) -> String {
    var d = "\(c.title)–\(c.artists.joined(separator: "&"))"
    if let ms = c.durationMs { d += "–\(ms)ms" }
    return d
}

func lyricLines(_ doc: LyricsDocument) -> [LyricLineInfo] {
    doc.lines.filter { !$0.isSpacer }
}

func stats(from doc: LyricsDocument, raw: String) -> (sync: String, lines: Int, syl: Int, first: [String]) {
    let lines = lyricLines(doc)
    var syl = 0
    for l in lines { syl += l.syllables.count }
    let sync: String
    switch doc.syncType {
    case .syllableSynced: sync = lines.contains(where: { $0.hasWordTiming }) ? "syllable" : "line"
    case .lineSynced: sync = "line"
    case .unsynced: sync = "plain"
    }
    let first = lines.filter { !$0.text.isEmpty }.prefix(2).map { $0.text }
    return (sync, lines.count, syl, Array(first))
}

func probeQQ(_ c: LyricsSearchCandidate) async throws -> ProbeOutcome {
    let bundle = try await QQMusicProvider().fetchLyricsBundle(c)
    var out = ProbeOutcome(status: "hit", candidateDesc: describe(c))
    guard let lyric = bundle.lyric, !lyric.isEmpty else {
        out.status = "noResult"
        return out
    }
    out.raw = lyric
    let isQrc = lyric.range(of: #"\(\d+,\d+\)"#, options: .regularExpression) != nil
    let doc = isQrc ? SyllableParsers.parseQrc(lyric) : LrcParser.parse(lyric)
    let s = stats(from: doc, raw: lyric)
    out.syncLevel = s.sync; out.lineCount = s.lines
    out.syllableCount = s.syl; out.firstLines = s.first
    if let ts = bundle.translation, !ts.isEmpty {
        let td = LrcParser.parse(ts)
        out.translationCount = lyricLines(td).filter { !$0.text.isEmpty }.count
        if out.translationCount == 0 {
            out.translationCount = ts.split(separator: "\n").filter { !$0.isEmpty }.count
        }
    }
    return out
}

func probeNetease(_ c: LyricsSearchCandidate) async throws -> ProbeOutcome {
    let bundle = try await NeteaseProvider().fetchLyricsBundle(c)
    var out = ProbeOutcome(status: "hit", candidateDesc: describe(c))
    let lyric = bundle.yrc ?? bundle.lrc
    guard let lyric, !lyric.isEmpty else { out.status = "noResult"; return out }
    out.raw = lyric
    let doc = bundle.yrc != nil ? SyllableParsers.parseYrc(lyric) : LrcParser.parse(lyric)
    let s = stats(from: doc, raw: lyric)
    out.syncLevel = s.sync; out.lineCount = s.lines
    out.syllableCount = s.syl; out.firstLines = s.first
    if let t = bundle.translation, !t.isEmpty {
        let td = LrcParser.parse(t)
        out.translationCount = lyricLines(td).filter { !$0.text.isEmpty }.count
    }
    return out
}

func probeKugou(_ c: LyricsSearchCandidate) async throws -> ProbeOutcome {
    var out = ProbeOutcome(status: "hit", candidateDesc: describe(c))
    guard let krc = try await KugouProvider().fetchLyrics(c), !krc.isEmpty else {
        out.status = "noResult"; return out
    }
    out.raw = krc
    let doc = SyllableParsers.parseKrc(krc)
    let s = stats(from: doc, raw: krc)
    out.syncLevel = s.sync; out.lineCount = s.lines
    out.syllableCount = s.syl; out.firstLines = s.first
    out.translationCount = lyricLines(doc).filter { $0.translation != nil }.count
    return out
}

func probeLRCLIB(_ c: LyricsSearchCandidate) async throws -> ProbeOutcome {
    var out = ProbeOutcome(status: "hit", candidateDesc: describe(c))
    guard let lrc = try await LRCLIBProvider().fetchLyrics(c), !lrc.isEmpty else {
        out.status = "noResult"; return out
    }
    out.raw = lrc
    let doc = LrcParser.parse(lrc)
    var s = stats(from: doc, raw: lrc)
    if s.lines == 0 {
        // Unsynced plain lyrics.
        let plainLines = lrc.split(separator: "\n").map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        s = ("plain", plainLines.count, 0, Array(plainLines.prefix(2)))
    }
    out.syncLevel = s.sync; out.lineCount = s.lines
    out.syllableCount = s.syl; out.firstLines = s.first
    return out
}

func searchAll(_ query: TrackQuery) async -> [(LyricsSource, Result<[LyricsSearchCandidate], Error>)] {
    let providers: [(LyricsSource, any LyricsProviding)] = [
        (.qqMusic, QQMusicProvider()), (.netease, NeteaseProvider()),
        (.kugou, KugouProvider()), (.lrclib, LRCLIBProvider())
    ]
    var out: [(LyricsSource, Result<[LyricsSearchCandidate], Error>)] = []
    await withTaskGroup(of: (LyricsSource, Result<[LyricsSearchCandidate], Error>).self) { g in
        for (src, p) in providers {
            g.addTask {
                do { return (src, .success(try await p.search(query))) }
                catch { return (src, .failure(error)) }
            }
        }
        for await r in g { out.append(r) }
    }
    return out.sorted { $0.0.rawValue < $1.0.rawValue }
}

func printProbeRow(_ src: LyricsSource, _ o: ProbeOutcome) {
    let first2 = o.firstLines.joined(separator: " / ")
    print(String(format: "%-14@ | %-28@ | %@ | %-8@ | %3d lines | %4d syl | %3d trans | %@",
                 (src.rawValue as NSString), (o.status as NSString),
                 o.candidateDesc, (o.syncLevel as NSString),
                 o.lineCount, o.syllableCount, o.translationCount, first2))
}

switch command {
case "search":
    let q = try makeQuery()
    for (src, result) in await searchAll(q) {
        switch result {
        case .success(let list):
            print("\(src.rawValue): \(list.count) candidates")
            for c in list.prefix(5) {
                print("   \(describe(c)) [id=\(c.id)]")
            }
        case .failure(let e):
            print("\(src.rawValue): error: \(e)")
        }
    }

case "probe":
    let q = try makeQuery()
    print("probe: \(q.title) — \(q.artistString)")
    for (src, result) in await searchAll(q) {
        switch result {
        case .failure(let e):
            printProbeRow(src, ProbeOutcome(status: "error:\(e)"))
        case .success(let list):
            guard let top = list.first else {
                printProbeRow(src, ProbeOutcome(status: "noResult"))
                continue
            }
            do {
                let out: ProbeOutcome
                switch src {
                case .qqMusic: out = try await probeQQ(top)
                case .netease: out = try await probeNetease(top)
                case .kugou: out = try await probeKugou(top)
                case .lrclib: out = try await probeLRCLIB(top)
                }
                printProbeRow(src, out)
                if let dir = args.opt("dump"), let raw = out.raw {
                    let name = "\(q.title)_\(q.artistString)_\(src.rawValue).txt"
                        .replacingOccurrences(of: "/", with: "-")
                    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                    try? raw.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8)
                }
            } catch {
                printProbeRow(src, ProbeOutcome(status: "error:\(error)",
                                              candidateDesc: describe(top)))
            }
        }
    }

case "fetch":
    guard let srcName = args.opt("source"), let id = args.opt("id") else {
        throw LyricsError.malformed("fetch needs --source and --id")
    }
    var extra: [String: String] = [:]
    if let m = args.opt("mid") { extra["mid"] = m }
    if let k = args.opt("accesskey") { extra["accesskey"] = k }
    if let i = args.opt("songid") { extra["id"] = i }
    let candidate = LyricsSearchCandidate(id: id, title: "", artists: [], extra: extra)
    let raw: String?
    switch srcName {
    case "qq", "qqmusic":
        let b = try await QQMusicProvider().fetchLyricsBundle(candidate)
        raw = (b.lyric ?? "") + (b.translation.map { "\n\n--- translation ---\n" + $0 } ?? "")
    case "netease":
        let b = try await NeteaseProvider().fetchLyricsBundle(candidate)
        raw = (b.yrc ?? b.lrc ?? "")
            + (b.translation.map { "\n\n--- translation ---\n" + $0 } ?? "")
    case "kugou":
        raw = try await KugouProvider().fetchLyrics(candidate)
    case "lrclib":
        raw = try await LRCLIBProvider().fetchLyrics(candidate)
    default:
        throw LyricsError.malformed("unknown source \(srcName)")
    }
    print(raw ?? "nil")

default:
    fputs("usage: lyricsctl {probe|search|fetch} [--title --artist ...]\n", stderr)
    exit(2)
}
