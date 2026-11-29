import Foundation
import LyricsKit
import LyricsSources

/// What a cache row represents.
public enum CachedKind: String, Sendable, Codable {
    case hit, instrumental, noResult
}

/// A fresh, version-compatible cache row ready to display.
public struct CachedEntry: Sendable {
    public var kind: CachedKind
    /// Chosen source (hit/instrumental rows).
    public var source: LyricsSource?
    public var candidate: LyricsSearchCandidate?
    public var doc: LyricsDocument?
    public var warnings: [String]
    public var reasons: [String]           // noResult rows
    public var statuses: [SourceReport]    // status shells (no docs)
    public var fetchedAt: TimeInterval
}

/// Compact, Codable snapshot of a SourceReport for `statuses_json`
/// (display fidelity only — docs/candidates live in their own columns).
public struct StatusSnapshot: Sendable, Codable {
    public var source: LyricsSource
    public var status: String
    public var detail: String?
    public var score: Double?
    public var sync: String?

    public init(_ r: SourceReport) {
        source = r.source
        score = r.score
        sync = r.doc?.syncLevel.rawValue
        switch r.status {
        case .chosen: status = "chosen"; detail = nil
        case .available(let w): status = "available"; detail = w
        case .noCandidates: status = "noCandidates"; detail = nil
        case .allRejected(let w): status = "allRejected"; detail = w
        case .truncated: status = "truncated"; detail = nil
        case .versionMismatch: status = "versionMismatch"; detail = nil
        case .instrumental: status = "instrumental"; detail = nil
        case .empty: status = "empty"; detail = nil
        case .error(let e): status = "error"; detail = e
        case .pending: status = "pending"; detail = nil
        }
    }

    public var report: SourceReport {
        let st: SourceStatus
        switch status {
        case "chosen": st = .chosen
        case "available": st = .available(detail ?? "")
        case "noCandidates": st = .noCandidates
        case "allRejected": st = .allRejected(detail ?? "")
        case "truncated": st = .truncated
        case "versionMismatch": st = .versionMismatch
        case "instrumental": st = .instrumental
        case "empty": st = .empty
        case "error": st = .error(detail ?? "")
        default: st = .empty
        }
        return SourceReport(source: source, status: st, score: score)
    }
}

public struct OverrideRecord: Sendable {
    public var source: LyricsSource
    public var candidate: LyricsSearchCandidate
    public var createdAt: TimeInterval
}

public struct StoreStats: Sendable {
    public var hits: Int
    public var instrumentals: Int
    public var noResults: Int
    public var overrides: Int
    public var offsets: Int
}
