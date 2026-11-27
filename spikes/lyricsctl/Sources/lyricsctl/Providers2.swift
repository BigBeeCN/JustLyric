import Foundation

// MARK: - 网易云音乐 (YRC word-synced + LRC + translation)
// eapi: AES-128-ECB + MD5, params = UPPERCASE hex, `-36cd479b6b5-` separators,
// device `header` JSON inside the payload + Cookie header (see TESTING-REPORT §3).

struct NeteaseProvider: LyricsProviding {
    let source: LyricsSource = .netease
    private let http: LyricsHTTPClient
    private let eapi = NeteaseEapi()
    init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        let keyword = "\(query.title) \(query.artistString)".trimmingCharacters(in: .whitespaces)
        let body: [String: Any] = ["s": keyword, "type": 1, "limit": 20, "offset": 0]
        let encrypted = try eapi.encrypt(
            url: "https://interface.music.163.com/eapi/cloudsearch/pc", payload: body)
        let raw = try await http.postForm(
            "https://interface.music.163.com/eapi/cloudsearch/pc",
            form: ["params": encrypted],
            headers: ["User-Agent": UA, "Referer": "https://music.163.com/",
                      "Cookie": NeteaseEapi.cookie]
        )
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider("NetEase search: non-JSON: \(String(raw.prefix(160)))")
        }
        guard let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { song in
            guard let id = (song["id"] as? NSNumber)?.stringValue else { return nil }
            let artists = (song["ar"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            return LyricsSearchCandidate(
                id: id,
                title: song["name"] as? String ?? query.title,
                artists: artists,
                album: (song["al"] as? [String: Any])?["name"] as? String,
                durationMs: (song["dt"] as? NSNumber)?.intValue,
                hasWordTiming: true
            )
        }
    }

    func fetchLyrics(_ candidate: LyricsSearchCandidate) async throws -> String? {
        let bundle = try await fetchLyricsBundle(candidate)
        return bundle.yrc ?? bundle.lrc
    }

    func fetchLyricsBundle(_ candidate: LyricsSearchCandidate) async throws -> NeteaseLyricsBundle {
        let body: [String: Any] = [
            "id": candidate.id, "lv": -1, "kv": -1, "tv": -1, "rv": -1, "yv": -1
        ]
        let encrypted = try eapi.encrypt(
            url: "https://interface3.music.163.com/eapi/song/lyric/v1", payload: body)
        let raw = try await http.postForm(
            "https://interface3.music.163.com/eapi/song/lyric/v1",
            form: ["params": encrypted],
            headers: ["User-Agent": UA, "Referer": "https://music.163.com/",
                      "Cookie": NeteaseEapi.cookie]
        )
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider("NetEase lyric: non-JSON: \(String(raw.prefix(160)))")
        }
        func field(_ key: String) -> String? {
            (json[key] as? [String: Any])?["lyric"] as? String
        }
        return NeteaseLyricsBundle(
            lrc: field("lrc"), yrc: field("yrc"),
            translation: field("tlyric"), romaji: field("romaji")
        )
    }

    private let UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
}

struct NeteaseLyricsBundle {
    var lrc: String?
    var yrc: String?
    var translation: String?
    var romaji: String?
}

/// NetEase `eapi` encryption (faithful port):
/// message = "{path}-36cd479b6b5-{json}-36cd479b6b5-{md5}"
/// params  = uppercase hex of AES-128-ECB(message, "e82ckenh8dichen8").
struct NeteaseEapi {
    static let apiKey = Array("e82ckenh8dichen8".utf8)

    func encrypt(url: String, payload: [String: Any]) throws -> String {
        let path = url
            .replacingOccurrences(of: "https://interface3.music.163.com/e", with: "/")
            .replacingOccurrences(of: "https://interface.music.163.com/e", with: "/")
        var body = payload
        body["header"] = deviceHeader()
        let jsonData = try JSONSerialization.data(withJSONObject: body, options: [])
        let json = String(data: jsonData, encoding: .utf8) ?? "{}"
        let digest = MD5.hex("nobody\(path)use\(json)md5forencrypt")
        let message = "\(path)-36cd479b6b5-\(json)-36cd479b6b5-\(digest)"
        let encrypted = try AES128.ecbEncrypt(Data(message.utf8), key: Data(Self.apiKey))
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
        return "__csrf=; appver=8.0.0; buildver=\(seconds); channel=; deviceId=; mobilename=; resolution=1920x1080; os=android; osver=; versioncode=140; MUSIC_U="
    }
}

// MARK: - 酷狗音乐 (KRC word-synced)
// Note: search result `id` can be a STRING or number; KRC word tuples are
// 3-segment `<rel,dur,0>` (see TESTING-REPORT §3).

struct KugouProvider: LyricsProviding {
    let source: LyricsSource = .kugou
    private let http: LyricsHTTPClient
    init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        let joined = "\(query.title) \(query.artistString)".trimmingCharacters(in: .whitespaces)
        // lyrics.kugou.com keyword search is exact-ish: title+artist often
        // yields 0 where title alone hits. Retry with the title only.
        for keyword in [joined, query.title] {
            let found = try await searchOnce(keyword: keyword, durationMs: query.durationMs, query: query)
            if !found.isEmpty { return found }
            if keyword == query.title { return [] }
        }
        return []
    }

    private func searchOnce(keyword: String, durationMs: Int?,
                            query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        var url = "https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=\(http.percentEncode(keyword))"
        if let duration = durationMs { url += "&duration=\(duration)" }
        let raw = try await http.get(url, headers: ["User-Agent": "KugouLyric/1.0"])
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider("Kugou search: non-JSON: \(String(raw.prefix(160)))")
        }
        guard let candidates = json["candidates"] as? [[String: Any]] else { return [] }
        return candidates.compactMap { item in
            let id: String
            if let s = item["id"] as? String { id = s }
            else if let n = item["id"] as? NSNumber { id = n.stringValue }
            else { id = "" }
            let accessKey = item["accesskey"] as? String ?? ""
            guard !id.isEmpty else { return nil }
            let singer = item["singer"] as? String ?? ""
            return LyricsSearchCandidate(
                id: id,
                title: item["song"] as? String ?? query.title,
                artists: singer.split(separator: ",").map(String.init),
                durationMs: (item["duration"] as? NSNumber)?.intValue,
                hasWordTiming: true,
                extra: ["accesskey": accessKey]
            )
        }
    }

    func fetchLyrics(_ candidate: LyricsSearchCandidate) async throws -> String? {
        let accessKey = candidate.extra["accesskey"] ?? ""
        let url = "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(candidate.id)&accesskey=\(http.percentEncode(accessKey))&fmt=krc&charset=utf8"
        let raw = try await http.get(url, headers: ["User-Agent": "KugouLyric/1.0"])
        guard let json = LyricsHTTPClient.json(raw),
              let content = json["content"] as? String else { return nil }
        return KrcDecrypter.decrypt(base64: content)
    }
}

/// KRC decrypter: base64 → drop 4-byte magic → XOR fixed key → zlib.
enum KrcDecrypter {
    static let key: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5e, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2d, 0xce, 0xd2, 0x6e, 0x69
    ]

    static func decrypt(base64: String) -> String? {
        guard let raw = Data(base64Encoded: base64), raw.count > 4 else { return nil }
        let data = raw.dropFirst(4)
        var out = [UInt8](repeating: 0, count: data.count)
        for (i, byte) in data.enumerated() {
            out[i] = byte ^ key[i % key.count]
        }
        guard let inflated = Zlib.inflate(Data(out)) else { return nil }
        var text = String(decoding: inflated, as: UTF8.self)
        if text.hasPrefix("\u{0}"), text.hasPrefix("\u{FEFF}") == false {
            text = String(text.dropFirst())
        }
        return text
    }
}

// MARK: - LRCLIB (community line-synced LRC)

struct LRCLIBProvider: LyricsProviding {
    let source: LyricsSource = .lrclib
    private let http: LyricsHTTPClient
    init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        var url = "https://lrclib.net/api/search?track_name=\(http.percentEncode(query.title))"
        if !query.artistString.isEmpty {
            url += "&artist_name=\(http.percentEncode(query.artistString))"
        }
        if let album = query.album { url += "&album_name=\(http.percentEncode(album))" }
        if let duration = query.durationMs { url += "&duration=\(duration / 1000)" }
        let raw = try await http.get(url, headers: [
            "User-Agent": "Lyricify-macOS (https://github.com/WXRIW/Lyricify-App)"
        ])
        guard let data = raw.data(using: .utf8),
              let items = try? JSONDecoder().decode([LRCLIBItem].self, from: data) else {
            return []
        }
        return items.map { item in
            LyricsSearchCandidate(
                id: String(item.id),
                title: item.trackName ?? query.title,
                artists: (item.artistName ?? "").split(separator: ",").map(String.init),
                album: item.albumName,
                durationMs: item.duration.map { Int($0 * 1000) },
                hasWordTiming: false
            )
        }
    }

    func fetchLyrics(_ candidate: LyricsSearchCandidate) async throws -> String? {
        let raw = try await http.get("https://lrclib.net/api/get/\(candidate.id)", headers: [
            "User-Agent": "Lyricify-macOS (https://github.com/WXRIW/Lyricify-App)"
        ])
        guard let data = raw.data(using: .utf8),
              let item = try? JSONDecoder().decode(LRCLIBItem.self, from: data) else { return nil }
        return item.syncedLyrics ?? item.plainLyrics
    }

    struct LRCLIBItem: Decodable {
        let id: Int
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let syncedLyrics: String?
        let plainLyrics: String?
    }
}
