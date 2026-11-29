import Foundation
import LyricsKit

/// 酷狗音乐 — lyrics.kugou.com/search + download → KRC (word-synced).
/// Keyword retries: joined → simplified → punctuation-stripped (kugou's
/// search is exact-ish; 繁体/标点 kills it). Ported from spikes/lyricsctl
/// Providers2.swift (verified live in P0).
public struct KugouProvider: LyricsProvider {
    public let source: LyricsSource = .kugou
    private let http: LyricsHTTPClient
    public init(http: LyricsHTTPClient = LyricsHTTPClient()) { self.http = http }

    public func search(_ q: SearchQuery) async throws -> [LyricsSearchCandidate] {
        let joined = "\(q.title) \(q.artistString)"
            .trimmingCharacters(in: .whitespaces)
        let simplified = TextNormalize.fold(joined)
        let stripped = simplified.components(
            separatedBy: CharacterSet.punctuationCharacters).joined()
        var seen = Set<String>()
        for keyword in [joined, simplified, stripped, q.title] {
            guard !keyword.isEmpty, seen.insert(keyword).inserted else {
                continue
            }
            let found = try await searchOnce(
                keyword: keyword, durationMs: q.durationMs, query: q)
            if !found.isEmpty { return found }
        }
        return []
    }

    private func searchOnce(keyword: String, durationMs: Int?,
                            query: SearchQuery) async throws -> [LyricsSearchCandidate] {
        var url = "https://lyrics.kugou.com/search?ver=1&man=yes&client=pc"
            + "&keyword=\(http.percentEncode(keyword))"
        if let duration = durationMs { url += "&duration=\(duration)" }
        let raw = try await http.get(url, headers: ["User-Agent": "KugouLyric/1.0"])
        guard let json = LyricsHTTPClient.json(raw) else {
            throw LyricsError.provider(
                "Kugou search: non-JSON: \(String(raw.prefix(160)))")
        }
        guard let candidates = json["candidates"] as? [[String: Any]] else {
            return []
        }
        return candidates.compactMap { item in
            let id: String
            if let s = item["id"] as? String { id = s }
            else if let n = item["id"] as? NSNumber { id = n.stringValue }
            else { return nil }
            let accessKey = item["accesskey"] as? String ?? ""
            guard !id.isEmpty else { return nil }
            let singer = item["singer"] as? String ?? ""
            return LyricsSearchCandidate(
                id: id,
                title: item["song"] as? String ?? query.title,
                artists: singer.split(separator: ",").map(String.init),
                durationMs: (item["duration"] as? NSNumber)?.intValue,
                extra: ["accesskey": accessKey])
        }
    }

    public func fetch(_ c: LyricsSearchCandidate) async throws -> FetchedLyrics {
        let accessKey = c.extra["accesskey"] ?? ""
        let url = "https://lyrics.kugou.com/download?ver=1&client=pc"
            + "&id=\(c.id)&accesskey=\(http.percentEncode(accessKey))"
            + "&fmt=krc&charset=utf8"
        let raw = try await http.get(url, headers: ["User-Agent": "KugouLyric/1.0"])
        guard let json = LyricsHTTPClient.json(raw),
              let content = json["content"] as? String,
              let krc = KrcDecrypter.decrypt(base64: content),
              !krc.isEmpty else { return .empty }
        return .lyrics(RawLyrics(format: .krc, text: krc))
    }
}

/// KRC decrypter: base64 → drop 4-byte magic → XOR fixed key → zlib.
enum KrcDecrypter {
    static let key: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5e, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2d, 0xce, 0xd2, 0x6e, 0x69
    ]

    static func decrypt(base64: String) -> String? {
        guard let raw = Data(base64Encoded: base64), raw.count > 4 else {
            return nil
        }
        let data = raw.dropFirst(4)
        var out = [UInt8](repeating: 0, count: data.count)
        for (i, byte) in data.enumerated() {
            out[i] = byte ^ key[i % key.count]
        }
        guard let inflated = Zlib.inflate(Data(out)) else { return nil }
        var text = String(decoding: inflated, as: UTF8.self)
        if text.hasPrefix("\u{0}"), !text.hasPrefix("\u{FEFF}") {
            text = String(text.dropFirst())
        }
        return text
    }
}
