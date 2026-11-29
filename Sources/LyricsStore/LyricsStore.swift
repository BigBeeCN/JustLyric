import Foundation
import SQLite3
import LyricsKit
import LyricsSources

/// Persistent lyrics library (P2c §2): result cache, manual overrides,
/// per-track timing offsets. SQLite3 (system library) behind an actor —
/// actor isolation serializes all handle access (no @unchecked).
public actor LyricsStore {

    public static let defaultPath =
        NSHomeDirectory()
        + "/Library/Application Support/JustLyric/library.sqlite"

    /// TTLs per result kind.
    public static let ttlHit: TimeInterval = 30 * 86400
    public static let ttlNoResult: TimeInterval = 86400
    /// Cache lookups fail when |stored − queried duration| exceeds this.
    public static let durationToleranceMs = 3_500

    /// sqlite3* isn't Sendable; this immutable box lets nonisolated
    /// helpers reach it. Every call site is inside an actor-isolated
    /// public method (all synchronous), so access stays serialized.
    private struct DBHandle: @unchecked Sendable {
        let ptr: OpaquePointer
    }
    private nonisolated let db: DBHandle
    private let now: @Sendable () -> TimeInterval

    public init(path: String = LyricsStore.defaultPath,
                now: @Sendable @escaping () -> TimeInterval = {
                    Date().timeIntervalSince1970 }) throws {
        self.now = now
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: dir, withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open(path, &handle) == SQLITE_OK, let handle else {
            throw LyricsError.provider("sqlite open failed: \(path)")
        }
        self.db = DBHandle(ptr: handle)
        // Schema runs on the raw handle: the actor isn't fully initialized
        // yet, so the isolated `exec` helper isn't available here.
        var err: UnsafeMutablePointer<CChar>?
        let schema = """
            CREATE TABLE IF NOT EXISTS lyrics_cache(
              song_key TEXT PRIMARY KEY, duration_ms INTEGER,
              result_kind TEXT, source TEXT, candidate_json TEXT,
              doc_json TEXT, warnings_json TEXT, reasons_json TEXT,
              statuses_json TEXT, pipeline_version INTEGER,
              fetched_at REAL);
            CREATE TABLE IF NOT EXISTS overrides(
              song_key TEXT PRIMARY KEY, source TEXT,
              candidate_json TEXT, created_at REAL);
            CREATE TABLE IF NOT EXISTS track_offsets(
              song_key TEXT PRIMARY KEY, offset_ms INTEGER);
            """
        guard sqlite3_exec(handle, schema, nil, nil, &err) == SQLITE_OK else {
            let msg = err.map { String(cString: $0) } ?? "?"
            sqlite3_free(err)
            sqlite3_close(handle)
            throw LyricsError.provider("sqlite schema: \(msg)")
        }
    }

    deinit { sqlite3_close(db.ptr) }

    // MARK: - Cache

    /// Returns the cached entry iff it exists, is fresh (TTL per kind),
    /// matches `LyricsPipeline.cacheVersion`, and the stored duration is
    /// within 3.5 s of the queried one (when both known).
    public func cached(songKey: String,
                       durationMs: Int?) -> CachedEntry? {
        guard let stmt = prepare(
            "SELECT result_kind,source,candidate_json,doc_json,"
            + "warnings_json,reasons_json,statuses_json,fetched_at,"
            + "duration_ms,pipeline_version FROM lyrics_cache"
            + " WHERE song_key=?") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, songKey)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        guard let kind = CachedKind(rawValue: text(stmt, 0) ?? "") else {
            return nil }
        let version = Int(sqlite3_column_int(stmt, 9))
        guard version == LyricsPipeline.cacheVersion else { return nil }
        let fetchedAt = sqlite3_column_double(stmt, 7)
        let ttl = kind == .noResult ? Self.ttlNoResult : Self.ttlHit
        guard now() - fetchedAt < ttl else { return nil }

        let storedDur = sqlite3_column_type(stmt, 8) == SQLITE_NULL
            ? nil : Int(sqlite3_column_int64(stmt, 8))
        if let storedDur, let durationMs,
           abs(storedDur - durationMs) > Self.durationToleranceMs {
            return nil
        }
        let source = text(stmt, 1).flatMap(LyricsSource.init(rawValue:))
        return CachedEntry(
            kind: kind, source: source,
            candidate: decode(text(stmt, 2)),
            doc: decode(text(stmt, 3)),
            warnings: decode(text(stmt, 4)) ?? [],
            reasons: decode(text(stmt, 5)) ?? [],
            statuses: (decode(text(stmt, 6)) as [StatusSnapshot]? ?? [])
                .map(\.report),
            fetchedAt: fetchedAt)
    }

    /// Write/replace a cache row from a finished pipeline result.
    public func store(songKey: String, durationMs: Int?,
                      result: PipelineResult) {
        var kind: CachedKind
        var source: LyricsSource?
        var candidate: LyricsSearchCandidate?
        var doc: LyricsDocument?
        var warnings: [String] = []
        var reasons: [String] = []
        var statuses: [SourceReport] = []
        switch result {
        case .hit(let h):
            kind = .hit; source = h.source; candidate = h.candidate
            doc = h.doc; warnings = h.warnings; statuses = h.statuses
        case .instrumental(let s):
            kind = .instrumental; statuses = s
        case .noResult(let r, let s):
            kind = .noResult; reasons = r; statuses = s
        case .failed:
            return          // never cache a full failure
        }
        guard let stmt = prepare(
            "INSERT OR REPLACE INTO lyrics_cache(song_key,duration_ms,"
            + "result_kind,source,candidate_json,doc_json,warnings_json,"
            + "reasons_json,statuses_json,pipeline_version,fetched_at)"
            + " VALUES(?,?,?,?,?,?,?,?,?,?,?)") else { return }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, songKey)
        bindOptInt(stmt, 2, durationMs)
        bind(stmt, 3, kind.rawValue)
        bind(stmt, 4, source?.rawValue)
        bind(stmt, 5, encode(candidate))
        bind(stmt, 6, encode(doc))
        bind(stmt, 7, encode(warnings))
        bind(stmt, 8, encode(reasons))
        bind(stmt, 9, encode(statuses.map(StatusSnapshot.init)))
        sqlite3_bind_int(stmt, 10, Int32(LyricsPipeline.cacheVersion))
        sqlite3_bind_double(stmt, 11, now())
        sqlite3_step(stmt)
    }

    // MARK: - Overrides

    public func override(for songKey: String) -> OverrideRecord? {
        guard let stmt = prepare(
            "SELECT source,candidate_json,created_at FROM overrides"
            + " WHERE song_key=?") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, songKey)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let src = text(stmt, 0).flatMap(LyricsSource.init(rawValue:)),
              let cand: LyricsSearchCandidate = decode(text(stmt, 1))
        else { return nil }
        return OverrideRecord(source: src, candidate: cand,
                              createdAt: sqlite3_column_double(stmt, 2))
    }

    public func setOverride(songKey: String, source: LyricsSource,
                            candidate: LyricsSearchCandidate) {
        guard let stmt = prepare(
            "INSERT OR REPLACE INTO overrides(song_key,source,"
            + "candidate_json,created_at) VALUES(?,?,?,?)") else { return }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, songKey)
        bind(stmt, 2, source.rawValue)
        bind(stmt, 3, encode(candidate))
        sqlite3_bind_double(stmt, 4, now())
        sqlite3_step(stmt)
    }

    /// Also drops the cache row: a manual pick must never linger as the
    /// automatic choice once the override is gone.
    public func clearOverride(songKey: String) {
        execSimple("DELETE FROM overrides WHERE song_key='"
                   + escape(songKey) + "'")
        execSimple("DELETE FROM lyrics_cache WHERE song_key='"
                   + escape(songKey) + "'")
    }

    // MARK: - Offsets

    public func offset(for songKey: String) -> Int? {
        guard let stmt = prepare(
            "SELECT offset_ms FROM track_offsets WHERE song_key=?")
        else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, songKey)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int(stmt, 0))
    }

    /// ms == 0 deletes the row (reset).
    public func setOffset(songKey: String, ms: Int) {
        if ms == 0 {
            execSimple("DELETE FROM track_offsets WHERE song_key='"
                       + escape(songKey) + "'")
            return
        }
        execSimple("INSERT OR REPLACE INTO track_offsets(song_key,"
                   + "offset_ms) VALUES('\(escape(songKey))',\(ms))")
    }

    // MARK: - Maintenance

    public func stats() -> StoreStats {
        func count(_ sql: String) -> Int {
            guard let s = prepare(sql) else { return 0 }
            defer { sqlite3_finalize(s) }
            return sqlite3_step(s) == SQLITE_ROW
                ? Int(sqlite3_column_int(s, 0)) : 0
        }
        return StoreStats(
            hits: count("SELECT COUNT(*) FROM lyrics_cache"
                        + " WHERE result_kind='hit'"),
            instrumentals: count("SELECT COUNT(*) FROM lyrics_cache"
                                 + " WHERE result_kind='instrumental'"),
            noResults: count("SELECT COUNT(*) FROM lyrics_cache"
                             + " WHERE result_kind='noResult'"),
            overrides: count("SELECT COUNT(*) FROM overrides"),
            offsets: count("SELECT COUNT(*) FROM track_offsets"))
    }

    public func clearAll() {
        execSimple("DELETE FROM lyrics_cache")
        execSimple("DELETE FROM overrides")
        execSimple("DELETE FROM track_offsets")
    }

    // MARK: - SQLite helpers

    private nonisolated func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db.ptr, sql, nil, nil, &err) == SQLITE_OK else {
            let msg = err.map { String(cString: $0) } ?? "?"
            sqlite3_free(err)
            throw LyricsError.provider("sqlite: \(msg)")
        }
    }

    private nonisolated func execSimple(_ sql: String) {
        sqlite3_exec(db.ptr, sql, nil, nil, nil)
    }

    private nonisolated func prepare(_ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        return sqlite3_prepare_v2(db.ptr, sql, -1, &stmt, nil) == SQLITE_OK
            ? stmt : nil
    }

    private nonisolated func bind(_ stmt: OpaquePointer?, _ i: Int32,
                      _ s: String?) {
        if let s {
            sqlite3_bind_text(stmt, i, s, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, i)
        }
    }

    private nonisolated func bindOptInt(_ stmt: OpaquePointer?, _ i: Int32,
                            _ v: Int?) {
        if let v { sqlite3_bind_int64(stmt, i, Int64(v)) }
        else { sqlite3_bind_null(stmt, i) }
    }

    private nonisolated func text(_ stmt: OpaquePointer?, _ i: Int32) -> String? {
        guard let p = sqlite3_column_text(stmt, i) else { return nil }
        return String(cString: p)
    }

    private nonisolated func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "'", with: "''")
    }

    private nonisolated func encode<T: Encodable>(_ v: T?) -> String? {
        guard let v,
              let d = try? JSONEncoder().encode(v) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private nonisolated func decode<T: Decodable>(_ s: String?) -> T? {
        guard let s, let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(
    -1, to: sqlite3_destructor_type.self)
