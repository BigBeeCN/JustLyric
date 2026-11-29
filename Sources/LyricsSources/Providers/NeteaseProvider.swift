import Foundation
import LyricsKit

/// 网易云音乐 — eapi cloudsearch/pc + eapi song/lyric/v1.
/// Prefers `yrc` (word-synced) + `ytlrc` translation, else `lrc` + `tlyric`.
/// `pureMusic`/`nolyric` ⇒ instrumental. Ported from spikes/lyricsctl
/// Providers2.swift (verified live in P0).
public struct NeteaseProvider: LyricsProvider {
    public let source: LyricsSource = .netease
    private let http: LyricsHTTPClient
    private let eapi = NeteaseEapi()
    public init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    private static let UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"

    public func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
        let keyword = "\(q.title) \(q.artistString)"
            .trimmingCharacters(in: .whitespaces)
        let body: [String: Any] = ["s": keyword, "type": 1, "limit": 20, "offset": 0]
        let encrypted = try eapi.encrypt(
            url: "https://interface.music.163.com/eapi/cloudsearch/pc",
            payload: body)
        let raw = try await http.postForm(
            "https://interface.music.163.com/eapi/cloudsearch/pc",
            form: ["params": encrypted],
            headers: ["User-Agent": Self.UA,
                      "Referer": "https://music.163.com/",
                      "Cookie": NeteaseEapi.cookie])
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider(
                "NetEase search: non-JSON: \(String(raw.prefix(160)))")
        }
        guard let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { song in
            guard let id = (song["id"] as? NSNumber)?.stringValue else {
                return nil
            }
            let artists = (song["ar"] as? [[String: Any]])?
                .compactMap { $0["name"] as? String } ?? []
            return LyricsSearchCandidate(
                id: id,
                title: song["name"] as? String ?? q.title,
                artists: artists,
                album: (song["al"] as? [String: Any])?["name"] as? String,
                durationMs: (song["dt"] as? NSNumber)?.intValue)
        }
    }

    public func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
        let body: [String: Any] = [
            "id": c.id, "lv": -1, "kv": -1, "tv": -1, "rv": -1, "yv": -1
        ]
        let encrypted = try eapi.encrypt(
            url: "https://interface3.music.163.com/eapi/song/lyric/v1",
            payload: body)
        let raw = try await http.postForm(
            "https://interface3.music.163.com/eapi/song/lyric/v1",
            form: ["params": encrypted],
            headers: ["User-Agent": Self.UA,
                      "Referer": "https://music.163.com/",
                      "Cookie": NeteaseEapi.cookie])
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider(
                "NetEase lyric: non-JSON: \(String(raw.prefix(160)))")
        }
        if (json["pureMusic"] as? Bool) == true
            || (json["nolyric"] as? Bool) == true {
            return .instrumental
        }
        func field(_ key: String) -> String? {
            (json[key] as? [String: Any])?["lyric"] as? String
        }
        if let yrc = field("yrc"), !yrc.isEmpty {
            return .lyrics(RawLyrics(format: .yrc, text: yrc,
                                   translation: field("ytlrc")))
        }
        if let lrc = field("lrc"), !lrc.isEmpty {
            return .lyrics(RawLyrics(format: .lrc, text: lrc,
                                   translation: field("tlyric")))
        }
        return .empty
    }
}

/// NetEase `eapi` encryption (faithful port):
/// message = "{path}-36cd479b6b5-{json}-36cd479b6b5-{md5}"
/// params  = uppercase hex of AES-128-ECB(message, "e82ckenh8dichen8").
struct NeteaseEapi {
    static let apiKey = Array("e82ckenh8dichen8".utf8)

    func encrypt(url: String, payload: [String: Any]) throws -> String {
        let path = url
            .replacingOccurrences(
                of: "https://interface3.music.163.com/e", with: "/")
            .replacingOccurrences(
                of: "https://interface.music.163.com/e", with: "/")
        var body = payload
        body["header"] = deviceHeader()
        let jsonData = try JSONSerialization.data(withJSONObject: body)
        let json = String(data: jsonData, encoding: .utf8) ?? "{}"
        let digest = MD5.hex("nobody\(path)use\(json)md5forencrypt")
        let message = "\(path)-36cd479b6b5-\(json)-36cd479b6b5-\(digest)"
        let encrypted = try AES128.ecbEncrypt(
            Data(message.utf8), key: Data(Self.apiKey))
        return encrypted.map { String(format: "%02X", $0) }.joined()
    }

    private func deviceHeader() -> [String: String] {
        let seconds = Int(Date().timeIntervalSince1970)
        let millis = Int(Date().timeIntervalSince1970 * 1000)
        return [
            "__csrf": "", "appver": "8.0.0", "buildver": String(seconds),
            "channel": "", "deviceId": "", "mobilename": "",
            "resolution": "1920x1080", "os": "android", "osver": "",
            "requestId": "\(millis)_0000", "versioncode": "140", "MUSIC_U": ""
        ]
    }

    static var cookie: String {
        let seconds = Int(Date().timeIntervalSince1970)
        return "__csrf=; appver=8.0.0; buildver=\(seconds); channel=;"
            + "deviceId=; mobilename=; resolution=1920x1080; os=android;"
            + "osver=; versioncode=140; MUSIC_U="
    }
}
