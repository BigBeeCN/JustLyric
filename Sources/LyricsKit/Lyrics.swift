import Foundation

/// One sung unit (word / CJK char / romanized chunk) with absolute timing.
public struct Syllable: Sendable, Hashable {
    public var text: String
    public var startMs: Int
    public var durationMs: Int

    public init(text: String, startMs: Int, durationMs: Int) {
        self.text = text
        self.startMs = startMs
        self.durationMs = durationMs
    }

    public var endMs: Int { startMs + durationMs }
}

public struct LyricLine: Sendable, Hashable {
    public var startMs: Int
    public var durationMs: Int
    public var text: String
    public var syllables: [Syllable]

    public init(startMs: Int, durationMs: Int, text: String,
                syllables: [Syllable] = []) {
        self.startMs = startMs
        self.durationMs = durationMs
        self.text = text
        self.syllables = syllables
    }

    public var endMs: Int { startMs + durationMs }
}

public enum SyncLevel: String, Sendable, Hashable {
    case syllable, line, plain
}

public struct LyricsDocument: Sendable, Hashable {
    public var lines: [LyricLine]
    public var syncLevel: SyncLevel

    public init(lines: [LyricLine], syncLevel: SyncLevel) {
        self.lines = lines
        self.syncLevel = syncLevel
    }
}

public enum LyricsError: Error, Sendable, CustomStringConvertible {
    case malformed(String)
    case provider(String)
    case network(String)
    case notFound
    case instrumental

    public var description: String {
        switch self {
        case .malformed(let s): return "Malformed lyrics: \(s)"
        case .provider(let s): return "Provider error: \(s)"
        case .network(let s): return "Network error: \(s)"
        case .notFound: return "Lyrics not found"
        case .instrumental: return "Instrumental track"
        }
    }
}
