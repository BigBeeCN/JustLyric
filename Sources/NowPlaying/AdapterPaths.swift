import Foundation

/// Filesystem locations of the vendored adapter.
/// Two layouts: vendor dir (`src/bin/*.pl`, `build/MediaRemoteAdapter.framework`)
/// and app bundle (`MediaRemoteAdapter.framework`, `*.pl`, testclient together).
public struct AdapterPaths: Sendable, Hashable {
    public var script: String
    public var framework: String
    public var testClient: String

    public init(script: String, framework: String, testClient: String) {
        self.script = script
        self.framework = framework
        self.testClient = testClient
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: script)
            && FileManager.default.fileExists(atPath: framework + "/MediaRemoteAdapter")
    }

    /// Locate under `baseDir`, trying both layouts. Paths are absolutized:
    /// the perl adapter's `dl_load_file` cannot load relative framework paths.
    public static func locate(baseDir: String) -> AdapterPaths? {
        let base = URL(fileURLWithPath: baseDir).standardized.path
        let vendor = AdapterPaths(
            script: base + "/src/bin/mediaremote-adapter.pl",
            framework: base + "/build/MediaRemoteAdapter.framework",
            testClient: base + "/build/MediaRemoteAdapterTestClient")
        if vendor.exists { return vendor }
        let bundle = AdapterPaths(
            script: base + "/mediaremote-adapter.pl",
            framework: base + "/MediaRemoteAdapter.framework",
            testClient: base + "/MediaRemoteAdapterTestClient")
        if bundle.exists { return bundle }
        return nil
    }

    /// Inside a built .app bundle.
    public static func inAppBundle(_ bundle: Bundle = .main) -> AdapterPaths? {
        guard let res = bundle.resourceURL else { return nil }
        return locate(baseDir: res.appendingPathComponent("MediaRemoteAdapter").path)
    }
}
