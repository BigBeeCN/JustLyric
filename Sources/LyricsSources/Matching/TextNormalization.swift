import Foundation
import LyricsKit

/// 名称归一化（Lyricify-Lyrics-Helper S2 §2.2 步骤 1）：lowercase、trim、
/// 繁→简、`’→'`、`，→,`、`（）→()`、`[]→()`。
///
/// Deviation: the original uses OpenCC t2s *phrase-level* conversion
/// (词组级); we use TextNormalize.fold (ICU "Hant-Hans", char-level +
/// fullwidth→halfwidth). Known difference class: rare phrase-mapped
/// words (e.g. 乾/干 senses) can fold differently — accepted since the
/// alias table and duration checks dominate real candidate sets.
public func NormalizeName(_ text: String) -> String {
    var result = TextNormalize.fold(text)
    result = result.trimmingCharacters(in: .whitespacesAndNewlines)
    result = result.replacingOccurrences(of: "’", with: "'")
    result = result.replacingOccurrences(of: "，", with: ",")
    result = result.replacingOccurrences(of: "（", with: "(")
    result = result.replacingOccurrences(of: "）", with: ")")
    result = result.replacingOccurrences(of: "[", with: "(")
    result = result.replacingOccurrences(of: "]", with: ")")
    return result
}
