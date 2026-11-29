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

    /// Locked desktop panel is click-through and undraggable.
    public var desktopLocked = false { didSet { save() } }
    /// Clamped 20…64. Computed + private storage: a self-assigning
    /// didSet recurses forever under @Observable.
    public var desktopFontSize: Double {
        get { desktopFontSizeRaw }
        set {
            desktopFontSizeRaw = min(64, max(20, newValue))
            save()
        }
    }
    private var desktopFontSizeRaw: Double = 34
    public var secondLine: SecondLineMode = .next { didSet { save() } }
    /// Saved panel origins keyed by displayID — [x, y].
    public var desktopOrigins: [String: [Double]] = [:] {
        didSet { save() }
    }

    private struct Persisted: Codable {
        var menuBarOn: Bool?
        var desktopOn: Bool?
        var islandOn: Bool?
        var hideWhenPaused: Bool?
        var menuBarMaxWidth: Double?
        var desktopLocked: Bool?
        var desktopFontSize: Double?
        var secondLine: SecondLineMode?
        var desktopOrigins: [String: [Double]]?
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
        desktopLocked = p.desktopLocked ?? false
        desktopFontSizeRaw = min(64, max(20, p.desktopFontSize ?? 34))
        secondLine = p.secondLine ?? .next
        desktopOrigins = p.desktopOrigins ?? [:]
    }

    private func save() {
        let p = Persisted(
            menuBarOn: menuBarOn, desktopOn: desktopOn,
            islandOn: islandOn, hideWhenPaused: hideWhenPaused,
            menuBarMaxWidth: menuBarMaxWidth,
            desktopLocked: desktopLocked,
            desktopFontSize: desktopFontSize,
            secondLine: secondLine,
            desktopOrigins: desktopOrigins)
        if let d = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(d, forKey: Self.defaultsKey)
        }
    }
}
