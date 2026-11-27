import Foundation

/// Binary search: the line active at `positionMs` — the last line whose
/// startMs <= position. nil when position precedes the first line.
public enum LineLocator {
    public static func index(at positionMs: Int, in lines: [LyricLine]) -> Int? {
        guard !lines.isEmpty, positionMs >= lines[0].startMs else { return nil }
        var lo = 0, hi = lines.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lines[mid].startMs <= positionMs { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }
}
