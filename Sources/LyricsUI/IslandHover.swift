import Foundation

/// Two-stage hover state machine for the island (P5 feedback spec):
/// pointer enters the shape → `peek` instantly; dwelling ≥300 ms
/// inside → `expanded`; leaving from peek → `compact`; leaving from
/// expanded → a 0.4 s `exiting` hold, then `collapsing` (content
/// fades ~100 ms while the shape stays) before the shape shrinks to
/// `compact`. Re-entering during exiting/collapsing cancels back to
/// expanded. Timestamps are injected — pure and testable.
public struct IslandHoverMachine: Sendable, Hashable {
    public enum Stage: String, Sendable, Hashable {
        case compact, peek, expanded, exiting, collapsing
        /// The shape is at its expanded extent (incl. while leaving).
        public var shapeExpanded: Bool {
            self == .expanded || self == .exiting || self == .collapsing
        }
        /// Expanded content is visible (fades out in .collapsing).
        public var showsContent: Bool {
            self == .expanded || self == .exiting
        }
    }

    /// Transitions worth a haptic tick.
    public enum Event: Sendable, Hashable {
        case peek, expanded
    }

    /// Dwell time inside the shape before full expansion.
    public static let dwell: Double = 0.3
    /// Hold before collapsing once the pointer leaves.
    public static let exitHold: Double = 0.4
    /// Content fade-out window before the shape shrinks.
    public static let fadeOut: Double = 0.1

    public private(set) var stage = Stage.compact
    private var enteredAt = 0.0
    private var deadline = 0.0

    public init() {}

    @discardableResult
    public mutating func update(inside: Bool, now: Double) -> Event? {
        switch stage {
        case .compact:
            if inside {
                stage = .peek
                enteredAt = now
                return .peek
            }
        case .peek:
            if !inside {
                stage = .compact
            } else if now - enteredAt >= Self.dwell {
                stage = .expanded
                return .expanded
            }
        case .expanded:
            if !inside {
                stage = .exiting
                deadline = now + Self.exitHold
            }
        case .exiting:
            if inside {
                stage = .expanded
                return .expanded
            }
            if now >= deadline {
                stage = .collapsing
                deadline = now + Self.fadeOut
            }
        case .collapsing:
            if inside {
                stage = .expanded
                return .expanded
            }
            if now >= deadline { stage = .compact }
        }
        return nil
    }

    public mutating func reset() { stage = .compact }
}
