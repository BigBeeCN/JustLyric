/// 维度匹配档位（Lyricify-Lyrics-Helper S2 §2.1：Perfect=7 VeryHigh=6
/// High=5 Medium=4 Low=2 NoMatch=0）。Ported from
/// ~/Projects/Test/3 LyricsCore/Matching (Apache-2.0).
public enum MatchLevel: Int, Codable, Sendable, Hashable, Comparable {
    case noMatch = 0
    case low = 2
    case medium = 4
    case high = 5
    case veryHigh = 6
    case perfect = 7

    public static func < (lhs: MatchLevel, rhs: MatchLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public typealias NameMatch = MatchLevel
public typealias ArtistMatch = MatchLevel
public typealias DurationMatch = MatchLevel
