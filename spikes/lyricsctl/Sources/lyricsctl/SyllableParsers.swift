import Foundation

// Word-synced parsers: QRC (QQ), YRC (NetEase), KRC (Kugou).
// Trimmed port of Test/2 Lyrics/Parsers/SyllableParsers.swift — drops the
// Lyricify Syllable / Lyricify Lines formats the spike does not need.

enum SyllableParsers {

    // QRC: `[start,duration]Word (start,duration)word(start,duration)`
    // The `(start,duration)` tuple belongs to the text *before* it.
    private static let qrcWordRegex = try! NSRegularExpression(
        pattern: "(.*?)\\((\\d+),(\\d+)\\)"
    )
    // YRC: `(start,duration,0)` tuples precede their word.
    private static let yrcWordRegex = try! NSRegularExpression(
        pattern: "\\((\\d+),(\\d+),\\d+\\)([^()]*)"
    )
    // KRC: real data is 3-segment `<rel,dur,0>`; 4-segment variants exist too.
    private static let krcWordRegex = try! NSRegularExpression(
        pattern: "<(\\d+),(\\d+)(?:,\\d+)*>([^<]*)"
    )

    static func parseTrailingTupleWords(_ line: String) -> [SyllableInfo] {
        var syllables: [SyllableInfo] = []
        let range = NSRange(line.startIndex..., in: line)
        for match in qrcWordRegex.matches(in: line, range: range) {
            guard let textR = Range(match.range(at: 1), in: line),
                  let startR = Range(match.range(at: 2), in: line),
                  let durR = Range(match.range(at: 3), in: line),
                  let start = Int(line[startR]), let dur = Int(line[durR]) else { continue }
            syllables.append(SyllableInfo(text: String(line[textR]), start: start, end: start + dur))
        }
        return syllables
    }

    // MARK: - QRC

    static func parseQrc(_ input: String) -> LyricsDocument {
        let (attributes, offset, body) = AttributeHeader.split(input)
        var metadata = TrackMetadata()
        if let ti = attributes["ti"] { metadata.title = ti }
        if let ar = attributes["ar"] { metadata.artist = ar }
        if let al = attributes["al"] { metadata.album = al }

        var lines: [LyricLineInfo] = []
        for raw in body.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let line = parseQrcLine(String(raw)) else { continue }
            lines.append(line)
        }
        if offset != 0 { OffsetHelper.apply(offset: -offset, to: &lines) }
        lines = BackgroundVocalFolder.fold(lines, trustExplicitState: false)

        return LyricsDocument(metadata: metadata, lines: lines, format: .qrc,
                              syncType: .syllableSynced, attributes: attributes,
                              appliedOffsetMs: offset)
    }

    static func parseQrcLine(_ raw: String) -> LyricLineInfo? {
        var line = raw
        if let bracket = line.firstIndex(of: "]") {
            line = String(line[line.index(after: bracket)...])
        }
        let syllables = parseTrailingTupleWords(line)
        guard !syllables.isEmpty else { return nil }
        return LyricLineInfo(syllables: syllables)
    }

    // MARK: - YRC

    /// `[start,duration](start,duration,0)Word …` — header credit lines are JSON.
    static func parseYrc(_ input: String) -> LyricsDocument {
        var lines: [LyricLineInfo] = []
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("{") {
                if let credit = YrcCreditLine.parse(line) {
                    lines.append(LyricLineInfo(text: credit.text,
                                               start: credit.timestamp,
                                               end: credit.timestamp,
                                               isTitle: true))
                }
                continue
            }
            guard let lyricLine = parseYrcLine(line) else { continue }
            lines.append(lyricLine)
        }
        lines = BackgroundVocalFolder.fold(lines, trustExplicitState: false)
        return LyricsDocument(lines: lines, format: .yrc, syncType: .syllableSynced)
    }

    static func parseYrcLine(_ raw: String) -> LyricLineInfo? {
        var line = raw
        if let bracket = line.firstIndex(of: "]") {
            line = String(line[line.index(after: bracket)...])
        }
        let range = NSRange(line.startIndex..., in: line)
        var syllables: [SyllableInfo] = []
        for match in yrcWordRegex.matches(in: line, range: range) {
            guard let startR = Range(match.range(at: 1), in: line),
                  let durR = Range(match.range(at: 2), in: line),
                  let textR = Range(match.range(at: 3), in: line),
                  let start = Int(line[startR]), let dur = Int(line[durR]) else { continue }
            let text = String(line[textR])
            guard !text.isEmpty else { continue }
            syllables.append(SyllableInfo(text: text, start: start, end: start + dur))
        }
        guard !syllables.isEmpty else { return nil }
        return LyricLineInfo(syllables: syllables)
    }

    struct YrcCreditLine {
        var timestamp: Int
        var text: String
        static func parse(_ json: String) -> YrcCreditLine? {
            guard let data = json.data(using: .utf8) else { return nil }
            struct Credit: Decodable { let tx: String? }
            struct Row: Decodable { let t: Int?; let c: [Credit]? }
            guard let row = try? JSONDecoder().decode(Row.self, from: data),
                  let credits = row.c else { return nil }
            return YrcCreditLine(timestamp: row.t ?? 0,
                                 text: credits.compactMap(\.tx).joined())
        }
    }

    // MARK: - KRC

    /// `[lineStart,lineDur,0,0]<wStart,wDur,0,0>word…` — word times relative to
    /// the line start. `[language:base64]` tag carries translations.
    static func parseKrc(_ input: String) -> LyricsDocument {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricLineInfo] = []
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            guard line.hasPrefix("["), line.count > 5,
                  let second = line.dropFirst().first, second.isNumber else { continue }
            if let parsed = parseKrcLine(line) { lines.append(parsed) }
        }
        if let langTag = extractKrcLanguageTag(normalized),
           let translations = KrcLanguagePayload.translations(from: langTag) {
            for i in 0..<min(lines.count, translations.count) {
                let t = translations[i]
                if t != "//" && !t.isEmpty { lines[i].translation = t }
            }
        }
        lines = BackgroundVocalFolder.fold(lines, trustExplicitState: false)
        return LyricsDocument(lines: lines, format: .krc, syncType: .syllableSynced)
    }

    static func parseKrcLine(_ line: String) -> LyricLineInfo? {
        guard let close = line.firstIndex(of: "]") else { return nil }
        let header = String(line[line.index(after: line.startIndex)..<close])
        let headerParts = header.split(separator: ",")
        guard let lineStart = Int(headerParts.first ?? "0") else { return nil }
        let body = String(line[line.index(after: close)...])
        let range = NSRange(body.startIndex..., in: body)
        var syllables: [SyllableInfo] = []
        for match in krcWordRegex.matches(in: body, range: range) {
            guard let startR = Range(match.range(at: 1), in: body),
                  let durR = Range(match.range(at: 2), in: body),
                  let textR = Range(match.range(at: 3), in: body),
                  let relStart = Int(body[startR]), let dur = Int(body[durR]) else { continue }
            let text = String(body[textR])
            guard !text.isEmpty else { continue }
            let start = lineStart + relStart
            syllables.append(SyllableInfo(text: text, start: start, end: start + dur))
        }
        guard !syllables.isEmpty else { return nil }
        return LyricLineInfo(syllables: syllables)
    }

    static func extractKrcLanguageTag(_ krc: String) -> String? {
        guard let open = krc.range(of: "[language:") else { return nil }
        let rest = krc[open.upperBound...]
        guard let close = rest.firstIndex(of: "]") else { return nil }
        return String(rest[rest.startIndex..<close])
    }
}

// MARK: - Header attribute handling

enum AttributeHeader {
    /// Splits `[key:value]` headers off; returns (attributes, offsetMs, body).
    static func split(_ input: String) -> ([String: String], Int, String) {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var attributes: [String: String] = [:]
        var offset = 0
        var bodyLines: [String] = []
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let content = String(line[line.index(after: line.startIndex)..<close])
                // An attribute is `key:value` where the KEY is non-numeric.
                if let colon = content.firstIndex(of: ":"),
                   content[content.startIndex..<colon].allSatisfy({ !$0.isNumber }) {
                    let key = String(content[content.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
                    let value = String(content[content.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    attributes[key] = value
                    if key == "offset" { offset = Int(value) ?? 0 }
                    let rest = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                    if rest.isEmpty { continue }
                }
            }
            bodyLines.append(line)
        }
        return (attributes, offset, bodyLines.joined(separator: "\n"))
    }
}

enum OffsetHelper {
    static func apply(offset: Int, to lines: inout [LyricLineInfo]) {
        guard offset != 0 else { return }
        for i in lines.indices {
            for j in lines[i].syllables.indices {
                lines[i].syllables[j].start += offset
                lines[i].syllables[j].end += offset
            }
            if var bg = lines[i].backgroundVocals {
                for j in bg.syllables.indices {
                    bg.syllables[j].start += offset
                    bg.syllables[j].end += offset
                }
                lines[i].backgroundVocals = bg
            }
        }
    }
}

// MARK: - Background vocal folding (Lyricify bracket heuristic)

enum BackgroundVocalFolder {
    static func fold(_ input: [LyricLineInfo], trustExplicitState: Bool) -> [LyricLineInfo] {
        var list = input
        if trustExplicitState {
            var i = 1
            while i < list.count {
                if list[i].backgroundVocalState == .yes {
                    var bg = list[i]
                    bg.backgroundVocalState = .unset
                    list[i - 1].backgroundVocals = bg
                    list.remove(at: i)
                    i -= 1
                }
                i += 1
            }
        }
        func isMain(_ line: LyricLineInfo) -> Bool {
            switch line.backgroundVocalState {
            case .yes: return false
            case .no: return true
            case .unset: return !line.isBracketed
            }
        }
        var i = 1
        while i < list.count {
            let line = list[i]
            if line.backgroundVocalState == .unset, line.isBracketed {
                let previousIsMain = isMain(list[i - 1]) && list[i - 1].backgroundVocals == nil
                let nextIsNotBackground = (i + 1 >= list.count) ? true : isMain(list[i + 1])
                if previousIsMain, nextIsNotBackground {
                    var bg = line
                    bg.backgroundVocalState = .unset
                    list[i - 1].backgroundVocals = bg
                    list.remove(at: i)
                    i -= 1
                }
            }
            i += 1
        }
        for idx in list.indices where list[idx].backgroundVocalState == .no {
            list[idx].backgroundVocalState = .unset
        }
        return list
    }
}

// MARK: - KRC `[language:…]` payload

enum KrcLanguagePayload {
    struct Content: Decodable {
        let type: Int?
        let lyricContent: [[String]]?
    }
    struct Payload: Decodable {
        let content: [Content]?
    }
    static func translations(from base64: String) -> [String]? {
        guard let data = Data(base64Encoded: base64),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let content = payload.content else { return nil }
        guard let trans = content.first(where: { $0.type == 1 }),
              let rows = trans.lyricContent else { return nil }
        return rows.map { $0.first ?? "" }
    }
}
