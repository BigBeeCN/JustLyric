/// 多候选排序（Lyricify-Lyrics-Helper S2 §2.5 移植：
/// 档位降序 → 源优先级 → offset/逐字能力）。
public struct MatchCandidate: Sendable, Hashable {
    public var score: Double
    public var sourcePriority: Int
    public var offsetMs: Int
    public var supportsSyllable: Bool

    public init(score: Double, sourcePriority: Int, offsetMs: Int,
                supportsSyllable: Bool) {
        self.score = score
        self.sourcePriority = sourcePriority
        self.offsetMs = offsetMs
        self.supportsSyllable = supportsSyllable
    }
}

public enum CandidateRanker {
    /// 排序：档位降序 → 源优先级升序 → |offset| 升序 → 逐字能力优先。
    public static func rank(_ candidates: [MatchCandidate]) -> [MatchCandidate] {
        candidates.sorted(by: isOrderedBefore)
    }

    /// 按候选键排序任意元素（编排器回映射用）。
    public static func rank<T>(_ items: [T],
                               by key: (T) -> MatchCandidate) -> [T] {
        items.sorted { isOrderedBefore(key($0), key($1)) }
    }

    /// 比较器（档位↓ → 源优先级↑ → |offset|↑ → 逐字优先）。
    private static func isOrderedBefore(_ lhs: MatchCandidate,
                                        _ rhs: MatchCandidate) -> Bool {
        let lhsTier = MatchScorer.tier(for: lhs.score)
        let rhsTier = MatchScorer.tier(for: rhs.score)
        if lhsTier != rhsTier { return lhsTier > rhsTier }
        if lhs.sourcePriority != rhs.sourcePriority {
            return lhs.sourcePriority < rhs.sourcePriority
        }
        if lhs.offsetMs != rhs.offsetMs {
            return abs(lhs.offsetMs) < abs(rhs.offsetMs)
        }
        return lhs.supportsSyllable && !rhs.supportsSyllable
    }
}
