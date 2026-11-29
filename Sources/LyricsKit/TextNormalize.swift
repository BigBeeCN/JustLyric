import Foundation

/// Shared text folding for track identity and candidate matching.
/// fold: lowercase → fullwidth→halfwidth → Hant→Hans. Titles additionally
/// drop trailing `(…)`/`[…]`/`（…）`/`【…】` and "- Remaster…"-style suffixes,
/// then punctuation/space. Artists split on `, & / 、 ; feat. ft. x`.
public enum TextNormalize {

    /// lowercase → fullwidth→halfwidth → Hant→Hans.
    public static func fold(_ s: String) -> String {
        var t = s.lowercased()
        t = t.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? t
        t = t.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? t
        return t
    }

    private static let trailingParen = try! NSRegularExpression(
        pattern: "\\s*[\\(\\[（【][^\\)\\]）】]*[\\)\\]）】]\\s*$")
    private static let versionDash = try! NSRegularExpression(
        pattern: "\\s*-\\s*.*(remaster|version|edit|mix|live|cover|single|mono|acoustic|demo|deluxe|sped up|slowed).*$",
        options: [.caseInsensitive])

    /// Drop trailing `(…)`, `（…）`, `[…]`, `【…】` and version-ish "- suffix".
    public static func stripSuffixes(_ s: String) -> String {
        var t = s
        while let m = trailingParen.firstMatch(
                in: t, range: NSRange(t.startIndex..., in: t)),
              let r = Range(m.range, in: t),
              r.lowerBound > t.startIndex || m.range.length < t.count {
            t = String(t[..<r.lowerBound])
        }
        if let m = versionDash.firstMatch(
               in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range, in: t) {
            t = String(t[..<r.lowerBound])
        }
        return t
    }

    /// Fully normalized title: fold → strip suffixes → drop punctuation/space.
    public static func title(_ s: String) -> String {
        fold(stripSuffixes(s))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    /// Normalized artist name: fold → drop punctuation/space (no suffix strip).
    public static func artist(_ s: String) -> String {
        fold(s).components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    private static let artistSeparators = CharacterSet(
        charactersIn: ",&/、;")
    private static let featSplitter = try! NSRegularExpression(
        pattern: "\\s+(?:feat\\.?|ft\\.?|x)\\s+", options: [.caseInsensitive])

    /// Raw split of an artist line — keeps original casing for display.
    public static func splitArtists(_ s: String) -> [String] {
        s.components(separatedBy: artistSeparators)
            .flatMap { part in
                featSplitter.stringByReplacingMatches(
                    in: part, range: NSRange(part.startIndex..., in: part),
                    withTemplate: "|").components(separatedBy: "|")
            }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Normalized artist set from raw artist strings (folds first so
    /// fullwidth separators split too).
    public static func artistSet(_ artists: [String]) -> Set<String> {
        var out = Set<String>()
        for a in artists {
            for p in splitArtists(fold(a)) {
                let n = p.components(
                    separatedBy: CharacterSet.alphanumerics.inverted).joined()
                if !n.isEmpty { out.insert(n) }
            }
        }
        return out
    }
}
