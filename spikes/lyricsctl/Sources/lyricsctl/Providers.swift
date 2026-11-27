import Foundation

// MARK: - QQ 音乐 (word-synced QRC)
// Ported from Test/2 Providers/LyricProviders.swift — real response shape is
// `body.item_song`; lyrics via lyric_download.fcg (3DES+zlib QRC) with
// fcg_query_lyric_new.fcg (LRC) fallback.

struct QQMusicProvider: LyricsProviding {
    let source: LyricsSource = .qqMusic

    private let http: LyricsHTTPClient
    init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    struct QQBundle {
        var lyric: String?       // QRC word-synced (or LRC fallback)
        var translation: String? // ts payload
        var isWordSynced: Bool
    }

    func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        let keyword = "\(query.title) \(query.artistString)".trimmingCharacters(in: .whitespaces)
        let payload: [String: Any] = [
            "comm": [
                "ct": "11", "v": "20080508",
                "tmeLoginType": "0", "tmeLoginMethod": "0"
            ],
            "music.search.SearchCgiService.DoSearchForQQMusicMobile": [
                "module": "music.search.SearchCgiService",
                "method": "DoSearchForQQMusicMobile",
                "param": [
                    "query": keyword,
                    "search_type": 0,
                    "num_per_page": 20,
                    "page_num": 1
                ]
            ]
        ]
        let raw = try await http.postJSON(
            "https://u6.y.qq.com/cgi-bin/musicu.fcg",
            json: payload,
            headers: ["Referer": "https://y.qq.com/", "User-Agent": UA]
        )
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider("QQ search: non-JSON response: \(String(raw.prefix(120)))")
        }
        if let code = json["code"] as? Int, code != 0 {
            throw LyricsError.provider("QQ search code=\(code): \(String(raw.prefix(160)))")
        }

        let moduleKey = "music.search.SearchCgiService.DoSearchForQQMusicMobile"
        var items: [[String: Any]] = []
        if let module = json[moduleKey] as? [String: Any],
           let data = module["data"] as? [String: Any],
           let body = data["body"] as? [String: Any] {
            if let list = body["item_song"] as? [[String: Any]] {
                items = list
            } else if let song = body["song"] as? [String: Any],
                      let list = song["list"] as? [[String: Any]] {
                items = list
            }
        }

        return items.compactMap { item in
            let mid = item["mid"] as? String ?? ""
            let id = (item["id"] as? NSNumber)?.stringValue ?? ""
            guard !mid.isEmpty || !id.isEmpty else { return nil }
            let title = (item["title"] as? String) ?? (item["name"] as? String) ?? query.title
            let artists: [String]
            if let singer = item["singer"] as? [[String: Any]] {
                artists = singer.compactMap { $0["name"] as? String }
            } else if let author = item["author"] as? String {
                artists = [author]
            } else {
                artists = query.artists
            }
            let albumName = (item["album"] as? [String: Any])?["title"] as? String
            let intervalSeconds = (item["interval"] as? NSNumber)?.intValue
            return LyricsSearchCandidate(
                id: id.isEmpty ? mid : id,
                title: title, artists: artists, album: albumName,
                durationMs: intervalSeconds.map { $0 * 1000 },
                hasWordTiming: true,
                extra: ["mid": mid, "id": id]
            )
        }
    }

    func fetchLyrics(_ candidate: LyricsSearchCandidate) async throws -> String? {
        try await fetchLyricsBundle(candidate).lyric
    }

    func fetchLyricsBundle(_ candidate: LyricsSearchCandidate) async throws -> QQBundle {
        let id = candidate.extra["id"] ?? candidate.id
        if let bundle = try await fetchViaDownload(id: id), bundle.lyric != nil {
            return bundle
        }
        if let lrc = try await fetchViaQuery(mid: candidate.extra["mid"] ?? candidate.id) {
            return QQBundle(lyric: lrc, translation: nil, isWordSynced: false)
        }
        return QQBundle(lyric: nil, translation: nil, isWordSynced: false)
    }

    /// lyric_download.fcg — encrypted QRC (word timing) + ts (translation).
    private func fetchViaDownload(id: String) async throws -> QQBundle? {
        let body = "version=15&miniversion=82&lrctype=4&musicid=\(id)"
        let raw = try await http.send(
            "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg",
            method: "POST",
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Referer": "https://y.qq.com/",
                "User-Agent": UA
            ],
            body: Data(body.utf8)
        )
        let xml = raw
            .replacingOccurrences(of: "<!--", with: "")
            .replacingOccurrences(of: "-->", with: "")

        var lyric: String?
        var translation: String?
        for tag in ["content", "contentts", "contentroma"] {
            guard let regex = try? NSRegularExpression(
                pattern: "<\(tag)[^>]*><!\\[CDATA\\[(.*?)\\]\\]></\(tag)>",
                options: [.dotMatchesLineSeparators]
            ), let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
                  let range = Range(match.range(at: 1), in: xml) else { continue }
            let payload = String(xml[range])
            guard !payload.isEmpty else { continue }

            var text: String?
            if payload.hasPrefix("[") || payload.hasPrefix("{") {
                text = payload                    // plaintext LRC / JSON
            } else {
                text = QQQrcDecrypter.decryptLyrics(payload)   // 3DES + zlib
            }
            guard let value = text, !value.isEmpty else { continue }
            switch tag {
            case "content":
                if value.contains("没有填词的纯音乐") {
                    return QQBundle(lyric: nil, translation: nil, isWordSynced: false)
                }
                lyric = value
            case "contentts":
                translation = value
            default:
                break
            }
        }
        guard lyric != nil || translation != nil else { return nil }
        let isWord = lyric?.range(of: #"\(\d+,\d+\)"#, options: .regularExpression) != nil
        return QQBundle(lyric: lyric, translation: translation, isWordSynced: isWord)
    }

    /// fcg_query_lyric_new.fcg — LRC fallback.
    private func fetchViaQuery(mid: String) async throws -> String? {
        let params = [
            "callback": "MusicJsonCallback_lrc",
            "pcachetime": String(Int(Date().timeIntervalSince1970 * 1000)),
            "songmid": mid,
            "g_tk": "5381",
            "jsonpCallback": "MusicJsonCallback_lrc",
            "loginUin": "0",
            "hostUin": "0",
            "format": "jsonp",
            "inCharset": "utf8",
            "outCharset": "utf8",
            "notice": "0",
            "platform": "yqq",
            "needNewCode": "0"
        ].map { "\($0.key)=\(http.percentEncode($0.value))" }.joined(separator: "&")

        let raw = try await http.send(
            "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
            method: "POST",
            headers: [
                "Referer": "https://y.qq.com/",
                "User-Agent": UA,
                "Content-Type": "application/x-www-form-urlencoded"
            ],
            body: Data(params.utf8)
        )
        guard let json = LyricsHTTPClient.json(raw) else { return nil }
        return decodeField(json["lyric"])
    }

    private func decodeField(_ value: Any?) -> String? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        if let data = Data(base64Encoded: s), let decoded = String(data: data, encoding: .utf8) {
            return decoded
        }
        return s
    }

    private let UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
}
