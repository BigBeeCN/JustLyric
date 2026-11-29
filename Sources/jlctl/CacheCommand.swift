import Foundation
import LyricsKit
import LyricsSources
import LyricsStore

// MARK: - cache / override subcommands

private func argValue(_ args: [String], _ name: String) -> String? {
    if let i = args.firstIndex(of: "--\(name)"), i + 1 < args.count {
        return args[i + 1]
    }
    return args.first(where: { $0.hasPrefix("--\(name)=") })
        .flatMap { $0.components(separatedBy: "=").last }
}

private func openStore(_ dbPath: String?) -> LyricsStore {
    do {
        return try LyricsStore(
            path: dbPath ?? LyricsStore.defaultPath)
    } catch {
        fputs("cache: cannot open DB: \(error)\n", stderr)
        exit(2)
    }
}

enum CacheCommand {
    static func run(args: [String], dbPath: String?) async {
        let sub = args.first ?? "stats"
        let store = openStore(dbPath)
        switch sub {
        case "stats":
            let s = await store.stats()
            print("hits=\(s.hits) instrumentals=\(s.instrumentals)"
                  + " noResults=\(s.noResults)"
                  + " overrides=\(s.overrides) offsets=\(s.offsets)")
        case "clear":
            await store.clearAll()
            print("cleared")
        case "show":
            guard let t = argValue(args, "title"),
                  let a = argValue(args, "artist") else {
                fputs("usage: jlctl cache show --title T --artist A\n",
                      stderr); exit(2)
            }
            let key = SongKey.key(title: t, artist: a)
            print("key: \(key)")
            if let e = await store.cached(songKey: key, durationMs: nil) {
                print("kind=\(e.kind.rawValue)"
                      + " source=\(e.source?.rawValue ?? "-")"
                      + " lines=\(e.doc?.lines.count ?? 0)"
                      + " sync=\(e.doc?.syncLevel.rawValue ?? "-")"
                      + " fetched=\(Date(timeIntervalSince1970: e.fetchedAt))")
                for w in e.warnings { print("  warn: \(w)") }
                for r in e.reasons { print("  reason: \(r)") }
            } else {
                print("no cache entry (or expired/mismatched)")
            }
            if let o = await store.override(for: key) {
                print("override: \(o.source.rawValue)"
                      + " \(o.candidate.title) — "
                      + "\(o.candidate.artists.joined(separator: ", "))")
            }
            if let off = await store.offset(for: key) {
                print("offset: \(off) ms")
            }
        default:
            fputs("usage: jlctl cache stats|clear|show\n", stderr)
            exit(2)
        }
    }
}

enum OverrideCommand {
    static func run(args: [String], dbPath: String?) async {
        let sub = args.first ?? ""
        let store = openStore(dbPath)
        switch sub {
        case "set":
            guard let t = argValue(args, "title"),
                  let a = argValue(args, "artist"),
                  let srcName = argValue(args, "source"),
                  let src = LyricsSource(rawValue: srcName),
                  let candID = argValue(args, "candidate-id")
            else {
                fputs("usage: jlctl override set --title T --artist A"
                      + " --source qq|netease|kugou|lrclib"
                      + " --candidate-id ID\n", stderr)
                exit(2)
            }
            // The provider needs the full candidate (extras like accesskey
            // /mid) — re-search the source and match by id.
            guard let provider = LyricsPipeline.liveProviders
                .first(where: { $0.source == src }) else {
                fputs("no provider for \(srcName)\n", stderr); exit(2)
            }
            let q = TrackQuery(title: t, artists: [a])
            let cands = (try? await provider.search(q)) ?? []
            // Kugou ids are numeric; QQ ids/mids live in `extra` too.
            guard let cand = cands.first(where: {
                $0.id == candID
                    || $0.extra.values.contains(candID)
            }) else {
                fputs("candidate \(candID) not found on \(srcName) "
                      + "(\(cands.count) candidates)\n", stderr)
                for c in cands.prefix(8) {
                    fputs("  \(c.id) \(c.title) — "
                          + "\(c.artists.joined(separator: ", "))\n", stderr)
                }
                exit(2)
            }
            let key = SongKey.key(title: t, artist: a)
            await store.setOverride(songKey: key, source: src,
                                    candidate: cand)
            print("override set: \(key) → \(src.rawValue)"
                  + " \(cand.title) — "
                  + "\(cand.artists.joined(separator: ", "))"
                  + " (id=\(cand.id))")
        case "clear":
            guard let t = argValue(args, "title"),
                  let a = argValue(args, "artist") else {
                fputs("usage: jlctl override clear --title T --artist A\n",
                      stderr); exit(2)
            }
            let key = SongKey.key(title: t, artist: a)
            await store.clearOverride(songKey: key)
            print("override cleared: \(key)")
        default:
            fputs("usage: jlctl override set|clear\n", stderr)
            exit(2)
        }
    }
}
