import Testing
import Foundation
@testable import LyricsSources

/// Ported from Test/3 NameComparatorTests / MatchScorerTests (Lyricify-
/// Lyrics-Helper, Apache-2.0) — XCTest → swift-testing.
struct NameComparatorTests {

    @Test func perfectAndHantHans() {
        #expect(CompareName("Hello", "hello") == .perfect)
        #expect(CompareName("周杰倫", "周杰伦") == .perfect)
    }

    @Test func acousticVeryHigh() {
        #expect(CompareName("Song (Acoustic Version)", "Song (Acoustic)") == .veryHigh)
    }

    /// D24 钉死回归：字面移植后 "Song - Live" vs "Song (Live)" 不等 →
    /// LCS 9/11≈81.8% → High，不是 VeryHigh。
    @Test func dashToParenPinnedRegression() {
        #expect(CompareName("Song - Live", "Song (Live)") == .high)
        #expect(CompareName("Song - Live", "Song (Live") == .veryHigh)
    }

    @Test func specialCompare() {
        #expect(CompareName("Album (Deluxe)", "Album") == .veryHigh)
        #expect(CompareName("Song (Explicit)", "Song") == .veryHigh)
        #expect(CompareName("Song (feat. Someone)", "Song") == .veryHigh)
        #expect(CompareName("Song (with Someone)", "Song") == .veryHigh)
        #expect(CompareName("Album (Bonus Track)", "Album") == .veryHigh)
    }

    @Test func duoSpecial() {
        #expect(CompareName("Song (feat. X)", "Song (Explicit)") == .high)
    }

    /// D23：双边基名相等 → High（此前会经 LCS 92% 误判 VeryHigh）。
    @Test func singleSpecialBothSidesFeat() {
        #expect(CompareName("Song (feat A)", "Song (feat B)") == .high)
        #expect(CompareName("Song (feat A)", "Song (feat B)") != .veryHigh)
    }

    @Test func bracketsCompare() {
        #expect(CompareName("Song (Live)", "Song") == .medium)
    }

    @Test func positionalMatch() {
        #expect(CompareName("abcde", "abcdX") == .high)
    }

    @Test func lcsLadderBoundaries() {
        #expect(NameComparatorTier.tier(forTextSimilarity: 90) == .high)
        #expect(NameComparatorTier.tier(forTextSimilarity: 90.01) == .veryHigh)
        #expect(NameComparatorTier.tier(forTextSimilarity: 80) == .medium)
        #expect(NameComparatorTier.tier(forTextSimilarity: 80.01) == .high)
        #expect(NameComparatorTier.tier(forTextSimilarity: 68) == .low)
        #expect(NameComparatorTier.tier(forTextSimilarity: 68.01) == .medium)
        #expect(NameComparatorTier.tier(forTextSimilarity: 55) == .noMatch)
        #expect(NameComparatorTier.tier(forTextSimilarity: 55.01) == .low)
    }

    @Test func emptyReturnsNil() {
        #expect(CompareName("", "abc") == nil)
        #expect(CompareName("abc", "") == nil)
    }

    @Test func durationBoundaries() {
        #expect(CompareDuration(1000, 1000) == .perfect)
        #expect(CompareDuration(1000, 1299) == .veryHigh)
        #expect(CompareDuration(1000, 1300) == .high)
        #expect(CompareDuration(1000, 2500) == .low)
        #expect(CompareDuration(1000, 4499) == .low)
        #expect(CompareDuration(1000, 4500) == .noMatch)
        #expect(CompareDuration(nil, 1000) == nil)
        #expect(CompareDuration(0, 1000) == nil)
    }

    @Test func artistRules() {
        #expect(CompareArtist(["周杰伦"], ["周杰伦", "费玉清"]) == .high)
        #expect(CompareArtist(["周杰倫"], ["周杰伦", "费玉清"]) == .high)
        #expect(CompareArtist(["x", "y"], ["x", "y"]) == .perfect)
        let a = ["a", "b", "c", "d", "e", "f", "g", "h"]
        #expect(CompareArtist(a, a + ["群星"]) == .veryHigh)
        #expect(CompareArtist(["a", "b", "c", "d", "e", "f"], ["群星"]) == .veryHigh)
        var b = a; b.removeLast(2); b.append(contentsOf: ["z1", "z2"])
        #expect(CompareArtist(a, b) == .high)
        #expect(CompareArtist(["abcd"], ["ab", "x"]) == .high)
        #expect(CompareArtist(["abcd"], ["bc", "x"]) == .medium)
        #expect(CompareArtist(["a"], ["b", "c", "a"]) == .medium)
        #expect(CompareArtist(["a", "b", "c", "d"], ["a", "b", "e", "f"]) == .low)
        #expect(CompareArtist(["a", "b", "c", "d"], ["e", "f", "g", "h"]) == .noMatch)
    }
}

struct MatchScorerTests {

    @Test func goldenExample1() {
        let input = MatchScorer.MatchInput(
            name: .high, artist: .perfect, album: .veryHigh,
            duration: .medium)
        // raw = 5 + 7 + 2.4 + 4 = 18.4; base = 14 + 2.8 + 7 = 23.8
        #expect(abs(MatchScorer.score(input) - 19.48235294117647) < 1e-6)
        #expect(MatchScorer.tier(for: MatchScorer.score(input)) == .veryHigh)
    }

    @Test func tierBoundaries() {
        #expect(MatchScorer.tier(for: 19.0) == .high)
        #expect(MatchScorer.tier(for: 19.000001) == .veryHigh)
        #expect(MatchScorer.tier(for: 21.0) == .veryHigh)
        #expect(MatchScorer.tier(for: 21.000001) == .perfect)
        #expect(MatchScorer.tier(for: 15.0) == .medium)
        #expect(MatchScorer.tier(for: 15.000001) == .prettyHigh)
    }

    @Test func allPerfect() {
        let input = MatchScorer.MatchInput(
            name: .perfect, artist: .perfect, album: .perfect,
            albumArtist: .perfect, duration: .perfect)
        #expect(abs(MatchScorer.score(input) - 25.2) < 1e-6)
        #expect(MatchScorer.tier(for: MatchScorer.score(input)) == .perfect)
    }

    @Test func singleDimension() {
        let input = MatchScorer.MatchInput(name: .medium)
        #expect(abs(MatchScorer.score(input) - 7.2) < 1e-6)
        #expect(MatchScorer.tier(for: MatchScorer.score(input)) == .veryLow)
    }

    @Test func albumArtistWeight() {
        let input = MatchScorer.MatchInput(name: .perfect,
                                         albumArtist: .perfect)
        #expect(abs(MatchScorer.score(input) - 13.745454545454546) < 1e-6)
        #expect(MatchScorer.tier(for: MatchScorer.score(input)) == .medium)
    }

    @Test func candidateRanking() {
        let candidates = [
            MatchCandidate(score: 10, sourcePriority: 1, offsetMs: 100, supportsSyllable: true),
            MatchCandidate(score: 20, sourcePriority: 3, offsetMs: 0, supportsSyllable: false),
            MatchCandidate(score: 20, sourcePriority: 1, offsetMs: 200, supportsSyllable: true),
            MatchCandidate(score: 20, sourcePriority: 1, offsetMs: 50, supportsSyllable: false),
        ]
        let ranked = CandidateRanker.rank(candidates)
        #expect(ranked.map(\.score) == [20, 20, 20, 10])
        #expect(ranked.map(\.offsetMs) == [50, 200, 0, 100])
    }
}
