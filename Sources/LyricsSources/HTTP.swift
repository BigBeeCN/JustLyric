import Foundation
import LyricsKit

/// Ported from spikes/lyricsctl HTTP.swift (Test/2 origin).
public struct LyricsHTTPClient: Sendable {
    public init() {}

    public func get(_ urlString: String,
                    headers: [String: String] = [:]) async throws -> String {
        try await send(urlString, method: "GET", headers: headers, body: nil)
    }

    public func postForm(_ urlString: String, form: [String: String],
                         headers: [String: String] = [:]) async throws -> String {
        let body = form
            .map { "\($0.key)=\(percentEncode($0.value))" }
            .joined(separator: "&")
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/x-www-form-urlencoded"
        return try await send(urlString, method: "POST", headers: allHeaders,
                              body: Data(body.utf8))
    }

    public func postJSON(_ urlString: String, json: Any,
                         headers: [String: String] = [:]) async throws -> String {
        let data = try JSONSerialization.data(withJSONObject: json, options: [])
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/json"
        return try await send(urlString, method: "POST",
                              headers: allHeaders, body: data)
    }

    public func sendVerbose(_ urlString: String, method: String,
                            headers: [String: String],
                            body: Data?) async throws -> (String, Int) {
        guard let url = URL(string: urlString) else {
            throw LyricsError.network("Invalid URL: \(urlString)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6       // spec: 6 s per-request timeout
        config.timeoutIntervalForResource = 30
        let (data, response) = try await URLSession(configuration: config).data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw LyricsError.network("Invalid encoding for \(urlString) (HTTP \(code))")
        }
        return (text, code)
    }

    public func send(_ urlString: String, method: String,
                     headers: [String: String], body: Data?) async throws -> String {
        let (text, code) = try await sendVerbose(urlString, method: method,
                                                 headers: headers, body: body)
        if !(200..<300).contains(code) {
            throw LyricsError.network(
                "HTTP \(code) for \(urlString) :: \(String(text.prefix(160)))")
        }
        return text
    }

    public func percentEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    /// Unwraps JSONP only when the body actually wraps (parens in titles are
    /// not a JSONP wrap — the spike-era bug).
    public static func unwrapJsonp(_ raw: String) -> String {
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

    public static func json(_ raw: String) -> [String: Any]? {
        let unwrapped = unwrapJsonp(raw)
        guard let data = unwrapped.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }
}
