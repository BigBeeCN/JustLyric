import Foundation

/// One sung unit (word / CJK char / romanized chunk) with absolute timing.
public struct Syllable: Sendable, Hashable, Codable {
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

public struct LyricLine: Sendable, Hashable, Codable {
    public var startMs: Int
    public var durationMs: Int
    public var text: String
    public var syllables: [Syllable]
    /// Translated text (from an LRC sidecar, a KRC language payload, or a
    /// translation line the cleaner pulled out of the body).
    public var translation: String?

    public init(startMs: Int, durationMs: Int, text: String,
                syllables: [Syllable] = [], translation: String? = nil) {
        self.startMs = startMs
        self.durationMs = durationMs
        self.text = text
        self.syllables = syllables
        self.translation = translation
    }

    public var endMs: Int { startMs + durationMs }

    /// Whole line wrapped in `(...)`/`（...）` ⇒ background vocal.
    public var isBackgroundVocal: Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count > 2, let open = t.first, let close = t.last
        else { return false }
        return (open == "(" && close == ")")
            || (open == "（" && close == "）")
    }
}

public enum SyncLevel: String, Sendable, Hashable, Codable {
    case syllable, line, plain
}

public struct LyricsDocument: Sendable, Hashable, Codable {
    public var lines: [LyricLine]
    public var syncLevel: SyncLevel
    /// Credit/title lines removed from the body (YRC JSON headers, cleaner
    /// exiles) — kept in order for display elsewhere.
    public var credits: [String]

    public init(lines: [LyricLine], syncLevel: SyncLevel,
                credits: [String] = []) {
        self.lines = lines
        self.syncLevel = syncLevel
        self.credits = credits
    }
}

/// A source's lyric payload before parsing. `translation` is the LRC text
/// as providers deliver it (QQ `contentts`, NetEase tlyric).
public struct RawLyrics: Sendable, Hashable {
    public enum RawFormat: String, Sendable, Hashable {
        case qrc, yrc, krc, lrc, plain
    }
    public var format: RawFormat
    public var text: String
    public var translation: String?

    public init(format: RawFormat, text: String,
                translation: String? = nil) {
        self.format = format
        self.text = text
        self.translation = translation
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
