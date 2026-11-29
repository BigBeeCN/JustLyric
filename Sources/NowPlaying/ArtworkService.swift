import Foundation
import AppKit
import LyricsKit

/// Track artwork: Spotify via `artworkUrl` from the JXA helper (fetched
/// over HTTP, in-memory LRU of ~20), every other player via one
/// `mediaremote-adapter get --bundle-id` WITH artwork on track change.
/// Missing artwork ⇒ nil ⇒ neutral fallback palette — never error spam.
@Observable
@MainActor
public final class ArtworkService {
    public private(set) var image: NSImage?

    private var cache: [String: NSImage] = [:]
    private var lru: [String] = []       // oldest first
    private var task: Task<Void, Never>?
    /// A fetch is running — polls must not cancel+restart it every
    /// ~250 ms or the image never lands (seen live: perpetual cancel).
    private var inFlight = false
    private var gen = 0
    private var lastKey = ""

    /// Track-generation bump: clear the image, start the non-Spotify
    /// path (adapter get with artwork). Spotify waits for `noteURL`.
    func trackChanged(_ ref: TrackRef?, generation: Int,
                      paths: AdapterPaths?) {
        task?.cancel()
        inFlight = false
        image = nil
        gen = generation
        guard let ref, let paths else { return }
        if ref.playerBundleID == "com.spotify.client" {
            lastKey = "spotify|\(ref.key)"
            if let img = cached(lastKey) { image = img }
            return   // URL arrives via noteURL
        }
        lastKey = "adapter|\(ref.playerBundleID)|\(ref.key)"
        if let img = cached(lastKey) { image = img; return }
        let key = lastKey, g = generation, bid = ref.playerBundleID
        inFlight = true
        task = Task { [weak self] in
            let entries = await AdapterGet.entries(
                bundleID: bid, paths: paths, includeArtwork: true)
            guard !Task.isCancelled, let self else { return }
            self.inFlight = false
            for d in entries.dicts {
                if let b64 = d["artworkData"] as? String,
                   let data = Data(base64Encoded: b64),
                   let img = NSImage(data: data) {
                    if self.gen == g {
                        self.image = img
                        self.store(key, img)
                    }
                    return
                }
            }
        }
    }

    /// Spotify artwork URL arrived with an AS poll — fetch if it is for
    /// the current track and we do not have an image yet.
    func noteURL(_ u: String, trackGeneration: Int) {
        guard trackGeneration == gen,
              lastKey.hasPrefix("spotify|"), image == nil,
              !inFlight, let url = URL(string: u) else { return }
        if let img = cached(u) { image = img; store(lastKey, img); return }
        let key = lastKey, g = gen
        inFlight = true
        task = Task { [weak self] in
            defer { self?.inFlight = false }
            guard let (data, _) = try? await URLSession.shared
                .data(from: url), !Task.isCancelled,
                  let img = NSImage(data: data), let self else { return }
            if self.gen == g {
                self.image = img
                self.store(u, img); self.store(key, img)
            }
        }
    }

    private func cached(_ k: String) -> NSImage? {
        guard let img = cache[k] else { return nil }
        lru.removeAll { $0 == k }; lru.append(k)
        return img
    }
    private func store(_ k: String, _ img: NSImage) {
        cache[k] = img; lru.append(k)
        while lru.count > 20 {
            let old = lru.removeFirst(); cache.removeValue(forKey: old)
        }
    }
}
