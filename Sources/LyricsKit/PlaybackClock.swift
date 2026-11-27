import Foundation

/// Monotonic host clock in seconds (injectable as a plain Double everywhere).
public enum HostClock {
    public static func now() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9
    }
}

/// A position observation from a position source (AppleScript or MR anchor).
/// `host` is the monotonic host time the position refers to.
public struct ClockSample: Sendable, Hashable {
    public var position: Double   // seconds into the track
    public var host: Double       // monotonic host seconds
    public var rate: Double       // playback rate (0/1 for our players)
    public var playing: Bool
    public var isDiscontinuity: Bool  // track change: always hard-rebase

    public init(position: Double, host: Double, rate: Double,
                playing: Bool, isDiscontinuity: Bool = false) {
        self.position = position
        self.host = host
        self.rate = rate
        self.playing = playing
        self.isDiscontinuity = isDiscontinuity
    }
}

/// Anchor + extrapolation playback clock.
///
/// Samples rebase the anchor. |error| > 300 ms (or pause / resume / track
/// change) rebases instantly; smaller errors are absorbed by a ±5 % rate
/// correction that converges in ~1 s — position never runs backward while
/// playing.
public struct PlaybackClock: Sendable, Hashable {
    public private(set) var basePosition: Double = 0
    public private(set) var baseHost: Double = 0
    public private(set) var rate: Double = 1
    public private(set) var playing: Bool = false
    public private(set) var correction: Double = 0       // −0.05…+0.05
    public private(set) var correctionEndsHost: Double = 0

    public init() {}

    public func position(atHost host: Double) -> Double {
        guard playing else { return basePosition }
        let end = correctionEndsHost
        if correction != 0 {
            if host < end {
                return basePosition + (host - baseHost) * rate * (1 + correction)
            }
            let atEnd = basePosition + max(0, end - baseHost) * rate * (1 + correction)
            return atEnd + max(0, host - end) * rate
        }
        return basePosition + max(0, host - baseHost) * rate
    }

    /// Error between the clock's prediction at `host` and the sample.
    public func predictedError(of sample: ClockSample) -> Double {
        sample.position - position(atHost: sample.host)
    }

    public mutating func apply(sample: ClockSample) {
        let predicted = position(atHost: sample.host)
        let error = sample.position - predicted
        let hard = sample.isDiscontinuity
            || !sample.playing
            || !playing
            || abs(error) > 0.300
        if hard {
            basePosition = sample.position
            baseHost = sample.host
            correction = 0
            correctionEndsHost = sample.host
        } else {
            basePosition = predicted
            baseHost = sample.host
            correction = error.clamped(to: -0.05...0.05)
            let r = max(sample.rate, 0)
            correctionEndsHost = (correction != 0 && r > 0)
                ? sample.host + abs(error) / (abs(correction) * r)
                : sample.host
        }
        rate = sample.rate
        playing = sample.playing
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
