import Foundation

/// User switches for the P5 lyric surfaces — persisted to UserDefaults
/// as JSON under one key (tolerant decode so older blobs keep working).
/// P5b/P5c fields slot in as new properties with defaults.
@MainActor @Observable
public final class SurfaceSettings {
    public static let defaultsKey = "surfaces.settings.v1"

    public var menuBarOn = true { didSet { save() } }
    public var desktopOn = false { didSet { save() } }
    public var islandOn = false { didSet { save() } }
    public var hideWhenPaused = true { didSet { save() } }
    /// Menu bar lyric width cap (pt); longer lines scroll.
    public var menuBarMaxWidth: Double = 360 { didSet { save() } }

    private struct Persisted: Codable {
        var menuBarOn: Bool?
        var desktopOn: Bool?
        var islandOn: Bool?
        var hideWhenPaused: Bool?
        var menuBarMaxWidth: Double?
    }

    public init() {
        guard let d = UserDefaults.standard.data(forKey: Self.defaultsKey),
              let p = try? JSONDecoder().decode(Persisted.self, from: d)
        else { return }
        menuBarOn = p.menuBarOn ?? true
        desktopOn = p.desktopOn ?? false
        islandOn = p.islandOn ?? false
        hideWhenPaused = p.hideWhenPaused ?? true
        menuBarMaxWidth = p.menuBarMaxWidth ?? 360
    }

    private func save() {
        let p = Persisted(
            menuBarOn: menuBarOn, desktopOn: desktopOn,
            islandOn: islandOn, hideWhenPaused: hideWhenPaused,
            menuBarMaxWidth: menuBarMaxWidth)
        if let d = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(d, forKey: Self.defaultsKey)
        }
    }
}
