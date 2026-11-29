import Foundation
import LyricsKit

/// Publishes the current/next lyric line for the P5 single-line
/// surfaces (menu bar, desktop, island). Fed a doc's lines + a position
/// probe; a ~30 Hz change-guarded loop keeps only real changes —
/// surfaces never re-render just because time passed.
///
/// Between two lines the previous line stays current until the next
/// starts (same rule as the main window's LineLocator); before the
/// first line `current` is nil and `next` is the first line.
@MainActor @Observable
public final class CurrentLineModel {
    public private(set) var current: LyricLine?
    public private(set) var next: LyricLine?
    public private(set) var index: Int?

    private var task: Task<Void, Never>?

    public init() {}

    /// Pure index math, testable: last line started by `posMs`,
    /// nil before the first line.
    public nonisolated static func index(at posMs: Int,
                             in lines: [LyricLine]) -> Int? {
        LineLocator.index(at: posMs, in: lines)
    }

    /// Start (or restart) the probe loop for a new set of lines.
    /// `positionMs` is read live each tick.
    public func attach(lines: [LyricLine],
                       positionMs: @escaping () -> Double) {
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.update(positionMs: positionMs(), lines: lines)
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    public func detach() {
        task?.cancel()
        task = nil
        if current != nil || next != nil || index != nil {
            current = nil; next = nil; index = nil
        }
    }

    /// Change-guarded write — callers may invoke at any cadence.
    public func update(positionMs: Double, lines: [LyricLine]) {
        let i = Self.index(at: Int(positionMs.rounded()), in: lines)
        let newCurrent = i.map { lines[$0] }
        // Next real line after the current; before the first line the
        // first line is "next".
        let newNext: LyricLine?
        if let i, i + 1 < lines.count { newNext = lines[i + 1] }
        else if i == nil { newNext = lines.first }
        else { newNext = nil }
        if newCurrent != current { current = newCurrent }
        if newNext != next { next = newNext }
        if i != index { index = i }
    }
}
