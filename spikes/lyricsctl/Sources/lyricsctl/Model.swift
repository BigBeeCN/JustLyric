import Foundation

// Minimal lyric model for the probe CLI — trimmed port of
// Test/2 Lyrics/Model/LyricsModel.swift (drops Codable/resolver bits).

enum LyricsFormat: String {
    case lrc, qrc, yrc, krc, lyricifyLines, lyricifySyllable,
         appleSyllable, musixmatch, spotify, unknown
}

enum SyncType: String {
    case lineSynced, syllableSynced, unsynced
}

struct TrackMetadata {
    var title: String?
    var artist: String?
    var album: String?
    var durationMs: Int?
    var id: String?
    var isrc: String?
    init(title: String? = nil, artist: String? = nil, album: String? = nil,
         durationMs: Int? = nil, id: String? = nil, isrc: String? = nil) {
        self.title = title; self.artist = artist; self.album = album
        self.durationMs = durationMs; self.id = id; self.isrc = isrc
    }
}

struct SyllableInfo {
    var text: String
    var start: Int
    var end: Int
    var duration: Int { max(0, end - start) }
}

enum DuetAlignment: Int {
    case unspecified = 0, left = 1, right = 2
}

enum BackgroundVocalState: Int {
    case unset = 0, no = 3, yes = 6
}

final class BackgroundVocalBox {
    var line: LyricLineInfo
    init(_ line: LyricLineInfo) { self.line = line }
}

struct LyricLineInfo {
    var syllables: [SyllableInfo]
    var translation: String?
    var romanization: String?
    var duet: DuetAlignment
    var backgroundVocalState: BackgroundVocalState
    var isTitle: Bool
    var isSpacer: Bool
    private var backgroundVocalsBox: BackgroundVocalBox?

    var backgroundVocals: LyricLineInfo? {
        get { backgroundVocalsBox?.line }
        set { backgroundVocalsBox = newValue.map(BackgroundVocalBox.init) }
    }

    init(syllables: [SyllableInfo], translation: String? = nil,
         romanization: String? = nil, backgroundVocals: LyricLineInfo? = nil,
         duet: DuetAlignment = .unspecified,
         backgroundVocalState: BackgroundVocalState = .unset,
         isTitle: Bool = false, isSpacer: Bool = false) {
        self.syllables = syllables
        self.translation = translation
        self.romanization = romanization
        self.backgroundVocalsBox = backgroundVocals.map(BackgroundVocalBox.init)
        self.duet = duet
        self.backgroundVocalState = backgroundVocalState
        self.isTitle = isTitle
        self.isSpacer = isSpacer
    }

    init(text: String, start: Int, end: Int, translation: String? = nil,
         romanization: String? = nil, backgroundVocals: LyricLineInfo? = nil,
         duet: DuetAlignment = .unspecified,
         backgroundVocalState: BackgroundVocalState = .unset,
         isTitle: Bool = false, isSpacer: Bool = false) {
        self.init(syllables: [SyllableInfo(text: text, start: start, end: end)],
                  translation: translation, romanization: romanization,
                  backgroundVocals: backgroundVocals, duet: duet,
                  backgroundVocalState: backgroundVocalState,
                  isTitle: isTitle, isSpacer: isSpacer)
    }

    var start: Int { syllables.first?.start ?? 0 }
    var end: Int { syllables.last?.end ?? start }
    var duration: Int { max(0, end - start) }
    var text: String { syllables.map(\.text).joined() }
    var hasWordTiming: Bool { syllables.count > 1 }

    var isBracketed: Bool {
        let t = text
        guard !t.isEmpty else { return false }
        return ["(", "（"].contains(t.first!) && [")", "）"].contains(t.last!)
    }
}

struct LyricsDocument {
    var metadata: TrackMetadata = TrackMetadata()
    var lines: [LyricLineInfo] = []
    var format: LyricsFormat = .unknown
    var syncType: SyncType = .lineSynced
    var attributes: [String: String] = [:]
    var appliedOffsetMs: Int = 0
    var provider: String?

    var isWordSynced: Bool { syncType == .syllableSynced }
}

enum LyricsError: Error, CustomStringConvertible {
    case malformed(String)
    case unsupportedFormat(String)
    case provider(String)
    case network(String)
    case notFound
    case instrumental

    var description: String {
        switch self {
        case .malformed(let s): return "Malformed lyrics: \(s)"
        case .unsupportedFormat(let s): return "Unsupported format: \(s)"
        case .provider(let s): return "Provider error: \(s)"
        case .network(let s): return "Network error: \(s)"
        case .notFound: return "Lyrics not found"
        case .instrumental: return "Instrumental track"
        }
    }
}
