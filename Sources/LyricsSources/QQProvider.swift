import Foundation
import LyricsKit

/// QQ Music lyric source: search → lyric_download.fcg → custom 3DES → zlib →
/// QRC (word-synced). Ported from spikes/lyricsctl Providers.swift (Test/2
/// origin; verified live 2026-11-27).
public struct QQProvider: LyricsProvider {
    public init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }
    private let http: LyricsHTTPClient

    private static let UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"

    // MARK: - Search

    public func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate] {
        let keyword = "\(query.title) \(query.artistString)"
            .trimmingCharacters(in: .whitespaces)
        let moduleKey = "music.search.SearchCgiService.DoSearchForQQMusicMobile"
        let payload: [String: Any] = [
            "comm": [
                "ct": "11", "v": "20080508",
                "tmeLoginType": "0", "tmeLoginMethod": "0"
            ],
            moduleKey: [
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
            headers: ["Referer": "https://y.qq.com/", "User-Agent": Self.UA]
        )
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider(
                "QQ search: non-JSON response: \(String(raw.prefix(120)))")
        }
        if let code = json["code"] as? Int, code != 0 {
            throw LyricsError.provider(
                "QQ search code=\(code): \(String(raw.prefix(160)))")
        }

        var items: [[String: Any]] = []
        if let module = json[moduleKey] as? [String: Any],
           let data = module["data"] as? [String: Any],
           let body = data["body"] as? [String: Any] {
            if let list = body["item_song"] as? [[String: Any]] {
                items = list                    // real shape is body.item_song
            } else if let song = body["song"] as? [String: Any],
                      let list = song["list"] as? [[String: Any]] {
                items = list
            }
        }

        return items.compactMap { item in
            let mid = item["mid"] as? String ?? ""
            let id = (item["id"] as? NSNumber)?.stringValue ?? ""
            guard !mid.isEmpty || !id.isEmpty else { return nil }
            let title = (item["title"] as? String)
                ?? (item["name"] as? String) ?? query.title
            let artists: [String]
            if let singer = item["singer"] as? [[String: Any]] {
                artists = singer.compactMap { $0["name"] as? String }
            } else {
                artists = [(item["author"] as? String) ?? query.artistString]
            }
            let albumName = (item["album"] as? [String: Any])?["title"] as? String
            let interval = (item["interval"] as? NSNumber)?.intValue
            return LyricsSearchCandidate(
                id: id.isEmpty ? mid : id,
                title: title, artists: artists, album: albumName,
                durationMs: interval.map { $0 * 1000 },
                extra: ["mid": mid, "id": id]
            )
        }
    }

    // MARK: - Fetch

    // MARK: - LyricsProvider

    public var source: LyricsSource { .qq }

    public func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
        let (lyric, translation, instrumental) = try await fetchLyricText(
            id: c.extra["id"] ?? c.id, mid: c.extra["mid"] ?? c.id)
        if instrumental { return .instrumental }
        guard let lyric, !lyric.isEmpty else { return .empty }
        return .lyrics(RawLyrics(
            format: QrcParser.looksSynced(lyric) ? .qrc : .lrc,
            text: lyric, translation: translation))
    }

    /// lyric_download.fcg — returns (lyric, translation, instrumental).
    /// `content`/`contentts` are CDATA; QRC payloads are hex → 3DES → zlib.
    /// "没有填词的纯音乐" ⇒ instrumental.
    public func fetchLyricText(id: String, mid: String) async throws -> (lyric: String?, translation: String?, instrumental: Bool) {
        let body = "version=15&miniversion=82&lrctype=4&musicid=\(id)"
        let raw = try await http.send(
            "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg",
            method: "POST",
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Referer": "https://y.qq.com/",
                "User-Agent": Self.UA
            ],
            body: Data(body.utf8)
        )
        let xml = raw
            .replacingOccurrences(of: "<!--", with: "")
            .replacingOccurrences(of: "-->", with: "")

        var lyric: String?
        var translation: String?
        for tag in ["content", "contentts"] {
            guard let payload = Self.cdata(tag, in: xml), !payload.isEmpty else { continue }
            var text: String?
            if payload.hasPrefix("[") || payload.hasPrefix("{") {
                text = payload                    // plaintext LRC / JSON
            } else {
                text = QQQrcDecrypter.decryptLyrics(payload)
            }
            guard let value = text, !value.isEmpty else { continue }
            if tag == "content" {
                if value.contains("没有填词的纯音乐") {
                    return (nil, translation, true)
                }
                lyric = value
            } else {
                translation = value
            }
        }
        if !QrcParser.looksSynced(lyric ?? ""),
           let lrc = try await fetchViaQuery(mid: mid) {
            lyric = lrc
        }
        return (lyric, translation, false)
    }

    /// fcg_query_lyric_new.fcg — LRC fallback when download gives no word sync.
    private func fetchViaQuery(mid: String) async throws -> String? {
        let params = [
            "callback": "MusicJsonCallback_lrc",
            "pcachetime": String(Int(Date().timeIntervalSince1970 * 1000)),
            "songmid": mid,
            "g_tk": "5381",
            "jsonpCallback": "MusicJsonCallback_lrc",
            "loginUin": "0", "hostUin": "0",
            "format": "jsonp", "inCharset": "utf8", "outCharset": "utf8",
            "notice": "0", "platform": "yqq", "needNewCode": "0"
        ].map { "\($0.key)=\(http.percentEncode($0.value))" }.joined(separator: "&")

        let raw = try await http.send(
            "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
            method: "POST",
            headers: [
                "Referer": "https://y.qq.com/",
                "User-Agent": Self.UA,
                "Content-Type": "application/x-www-form-urlencoded"
            ],
            body: Data(params.utf8)
        )
        guard let json = LyricsHTTPClient.json(raw),
              let s = json["lyric"] as? String, !s.isEmpty else { return nil }
        if let data = Data(base64Encoded: s),
           let decoded = String(data: data, encoding: .utf8) {
            return decoded
        }
        return s
    }

    private static func cdata(_ tag: String, in xml: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<\(tag)[^>]*><!\\[CDATA\\[(.*?)\\]\\]></\(tag)>",
            options: [.dotMatchesLineSeparators]
        ), let match = regex.firstMatch(
            in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let range = Range(match.range(at: 1), in: xml) else { return nil }
        return String(xml[range])
    }
}
