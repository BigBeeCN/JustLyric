import Foundation
import SwiftUI

/// Live-tunable style shared by the main window and the Playground —
/// persisted to UserDefaults as JSON under one key.
@MainActor @Observable
public final class KaraokeStyleStore {
    public static let defaultsKey = "karaoke.style.v1"

    public var style: KaraokeStyle {
        didSet { save() }
    }

    public init() {
        if let d = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let s = try? JSONDecoder().decode(KaraokeStyle.self, from: d) {
            style = s
        } else {
            style = KaraokeStyle()
        }
    }

    public func reset() {
        style = KaraokeStyle()
    }

    public func json() -> String {
        guard let d = try? JSONEncoder().encode(style) else { return "{}" }
        return String(data: d, encoding: .utf8) ?? "{}"
    }

    private func save() {
        if let d = try? JSONEncoder().encode(style) {
            UserDefaults.standard.set(d, forKey: Self.defaultsKey)
        }
    }
}
