import Foundation

/// Completeness snapshot of a cleaned document — coverage vs track length
/// is the truncation signal (After Hours once parsed to 2 lines on QQ).
public struct Quality: Sendable, Hashable {
    public var syncLevel: SyncLevel
    /// Non-empty body lines.
    public var lineCount: Int
    /// Fraction of lines carrying syllables.
    public var syllableLineRatio: Double
    /// Last non-empty line end / track duration; nil without a duration.
    public var coverage: Double?
    public var suspectTruncated: Bool

    public init(syncLevel: SyncLevel, lineCount: Int,
                syllableLineRatio: Double, coverage: Double?,
                suspectTruncated: Bool) {
        self.syncLevel = syncLevel
        self.lineCount = lineCount
        self.syllableLineRatio = syllableLineRatio
        self.coverage = coverage
        self.suspectTruncated = suspectTruncated
    }
}

public enum LyricsQuality {

    public static func assess(_ doc: LyricsDocument,
                              trackDurationMs: Int?) -> Quality {
        let nonEmpty = doc.lines.filter {
            !$0.text.trimmingCharacters(in: .whitespaces).isEmpty
        }
        let withSyl = doc.lines.filter { !$0.syllables.isEmpty }.count
        var coverage: Double?
        if let d = trackDurationMs, d > 0,
           let lastEnd = nonEmpty.map(\.endMs).max() {
            coverage = Double(lastEnd) / Double(d)
        }
        let dur = trackDurationMs ?? 0
        let truncated =
            (dur >= 60_000 && (coverage ?? 1) < 0.5)
            || (dur >= 90_000 && nonEmpty.count < 8)
        return Quality(
            syncLevel: doc.syncLevel,
            lineCount: nonEmpty.count,
            syllableLineRatio: doc.lines.isEmpty
                ? 0 : Double(withSyl) / Double(doc.lines.count),
            coverage: coverage,
            suspectTruncated: truncated)
    }
}
