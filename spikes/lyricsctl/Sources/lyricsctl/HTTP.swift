import Foundation

// Ported from Test/2 Providers/LyricsProvider.swift (query/candidate/HTTP only).

enum LyricsSource: String, CaseIterable {
    case qqMusic, netease, kugou, lrclib

    var displayName: String {
        switch self {
        case .qqMusic: return "QQ 音乐"
        case .netease: return "网易云音乐"
        case .kugou: return "酷狗音乐"
        case .lrclib: return "LRCLIB"
        }
    }
}

struct TrackQuery {
    var title: String
    var artists: [String]
    var album: String?
    var durationMs: Int?
    var artistString: String { artists.joined(separator: ", ") }
}

struct LyricsSearchCandidate {
    var id: String
    var title: String
    var artists: [String]
    var album: String?
    var durationMs: Int?
    var hasWordTiming: Bool = false
    var extra: [String: String] = [:]
}

protocol LyricsProviding {
    var source: LyricsSource { get }
    func search(_ query: TrackQuery) async throws -> [LyricsSearchCandidate]
    func fetchLyrics(_ candidate: LyricsSearchCandidate) async throws -> String?
}

struct LyricsHTTPClient {
    func get(_ urlString: String,
             headers: [String: String] = [:]) async throws -> String {
        try await send(urlString, method: "GET", headers: headers, body: nil)
    }

    func postForm(_ urlString: String, form: [String: String],
                  headers: [String: String] = [:]) async throws -> String {
        var body = form
            .map { "\($0.key)=\(percentEncode($0.value))" }
            .joined(separator: "&")
        body = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? body
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/x-www-form-urlencoded"
        return try await send(urlString, method: "POST", headers: allHeaders,
                              body: Data(body.utf8))
    }

    func postJSON(_ urlString: String, json: Any,
                  headers: [String: String] = [:]) async throws -> String {
        let data = try JSONSerialization.data(withJSONObject: json, options: [])
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/json"
        return try await send(urlString, method: "POST", headers: allHeaders, body: data)
    }

    /// Like `send` but returns the status code too (probe visibility).
    func sendVerbose(_ urlString: String, method: String,
                     headers: [String: String], body: Data?) async throws -> (String, Int) {
        guard let url = URL(string: urlString) else {
            throw LyricsError.network("Invalid URL: \(urlString)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let (data, response) = try await URLSession(configuration: config).data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw LyricsError.network("Invalid encoding for \(urlString) (HTTP \(code))")
        }
        return (text, code)
    }

    func send(_ urlString: String, method: String,
              headers: [String: String], body: Data?) async throws -> String {
        let (text, code) = try await sendVerbose(urlString, method: method,
                                                 headers: headers, body: body)
        if !(200..<300).contains(code) {
            throw LyricsError.network("HTTP \(code) for \(urlString) :: \(String(text.prefix(160)))")
        }
        return text
    }

    func percentEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    /// Unwraps JSONP (`callback({...})` → `{...}`); pure JSON is returned as-is
    /// (parens in song titles must not be treated as a JSONP wrap).
    static func unwrapJsonp(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("{") || s.hasPrefix("[") { return s }
        if let open = s.firstIndex(of: "(") {
            s = String(s[s.index(after: open)...])
        }
        if let lastClose = s.lastIndex(of: ")") {
            s = String(s[s.startIndex..<lastClose])
        }
        return s
    }

    static func json(_ raw: String) -> [String: Any]? {
        let unwrapped = unwrapJsonp(raw)
        guard let data = unwrapped.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }
}
