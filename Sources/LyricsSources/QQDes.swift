import Foundation

/// Faithful Swift port of `Lyricify-Lyrics-Helper/Decrypter/Qrc/DESHelper.cs`
/// (Apache-2.0) — a hand-rolled 3DES implementation with QQ-specific quirks
/// (e.g. the `0xfffffff0` rotation mask in `KeySchedule`). CommonCrypto's 3DES
/// does **not** reproduce QQ's QRC payloads; this port does.
///
/// Ported verbatim so behaviour matches byte-for-byte.
enum QQDesHelper {

    static let ENCRYPT: UInt32 = 1
    static let DECRYPT: UInt32 = 0

    // MARK: - Bit helpers

    @inline(__always)
    static func BITNUM(_ a: [UInt8], _ b: Int, _ c: Int) -> UInt32 {
        (UInt32(a[b / 32 * 4 + 3 - (b % 32) / 8]) >> UInt32(7 - (b % 8)) & 0x01) << UInt32(c)
    }

    @inline(__always)
    static func BITNUMINTR(_ a: UInt32, _ b: Int, _ c: Int) -> UInt8 {
        UInt8((((a >> UInt32(31 - b)) & 0x00000001) << UInt32(c)) & 0xFF)
    }

    @inline(__always)
    static func BITNUMINTL(_ a: UInt32, _ b: Int, _ c: Int) -> UInt32 {
        ((a << UInt32(b)) & 0x80000000) >> UInt32(c)
    }

    @inline(__always)
    static func SBOXBIT(_ a: UInt8) -> Int {
        Int((UInt32(a) & 0x20) | ((UInt32(a) & 0x1F) >> 1) | ((UInt32(a) & 0x01) << 4))
    }

    // MARK: - S-boxes

    static let sbox1: [UInt8] = [
        14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
        0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
        4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
        15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13
    ]
    static let sbox2: [UInt8] = [
        15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
        3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5,
        0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
        13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9
    ]
    static let sbox3: [UInt8] = [
        10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
        13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
        13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
        1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12
    ]
    static let sbox4: [UInt8] = [
        7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
        13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
        10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
        3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14
    ]
    static let sbox5: [UInt8] = [
        2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
        14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
        4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
        11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3
    ]
    static let sbox6: [UInt8] = [
        12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
        10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
        9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
        4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13
    ]
    static let sbox7: [UInt8] = [
        4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
        13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
        1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
        6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12
    ]
    static let sbox8: [UInt8] = [
        13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
        1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
        7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
        2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11
    ]

    // MARK: - Key schedule

    static func keySchedule(_ key: [UInt8], _ schedule: inout [[UInt8]], _ mode: UInt32) {
        var i: UInt32 = 0
        var j: UInt32 = 0
        var toGen: UInt32 = 0
        var C: UInt32 = 0
        var D: UInt32 = 0
        let keyRndShift: [UInt32] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
        let keyPermC: [Int] = [
            56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17,
            9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35
        ]
        let keyPermD: [Int] = [
            62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21,
            13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3
        ]
        let keyCompression: [Int] = [
            13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9,
            22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1,
            40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47,
            43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31
        ]

        var idx = 0
        var jj: UInt32 = 31
        while idx < 28 {
            C |= BITNUM(key, keyPermC[idx], Int(jj))
            idx += 1
            jj -= 1
        }
        idx = 0
        jj = 31
        while idx < 28 {
            D |= BITNUM(key, keyPermD[idx], Int(jj))
            idx += 1
            jj -= 1
        }

        i = 0
        while i < 16 {
            C = ((C << keyRndShift[Int(i)]) | (C >> (28 - keyRndShift[Int(i)]))) & 0xfffffff0
            D = ((D << keyRndShift[Int(i)]) | (D >> (28 - keyRndShift[Int(i)]))) & 0xfffffff0

            toGen = (mode == DECRYPT) ? (15 - i) : i

            for k in 0..<6 { schedule[Int(toGen)][k] = 0 }

            j = 0
            while j < 24 {
                schedule[Int(toGen)][Int(j / 8)] |= BITNUMINTR(C, keyCompression[Int(j)], Int(7 - (j % 8)))
                j += 1
            }
            while j < 48 {
                schedule[Int(toGen)][Int(j / 8)] |= BITNUMINTR(D, keyCompression[Int(j)] - 27, Int(7 - (j % 8)))
                j += 1
            }
            i += 1
        }
    }

    // MARK: - Permutations

    static func IP(_ state: inout [UInt32], _ input: [UInt8]) {
        state[0] = BITNUM(input, 57, 31) | BITNUM(input, 49, 30) | BITNUM(input, 41, 29) | BITNUM(input, 33, 28) |
            BITNUM(input, 25, 27) | BITNUM(input, 17, 26) | BITNUM(input, 9, 25) | BITNUM(input, 1, 24) |
            BITNUM(input, 59, 23) | BITNUM(input, 51, 22) | BITNUM(input, 43, 21) | BITNUM(input, 35, 20) |
            BITNUM(input, 27, 19) | BITNUM(input, 19, 18) | BITNUM(input, 11, 17) | BITNUM(input, 3, 16) |
            BITNUM(input, 61, 15) | BITNUM(input, 53, 14) | BITNUM(input, 45, 13) | BITNUM(input, 37, 12) |
            BITNUM(input, 29, 11) | BITNUM(input, 21, 10) | BITNUM(input, 13, 9) | BITNUM(input, 5, 8) |
            BITNUM(input, 63, 7) | BITNUM(input, 55, 6) | BITNUM(input, 47, 5) | BITNUM(input, 39, 4) |
            BITNUM(input, 31, 3) | BITNUM(input, 23, 2) | BITNUM(input, 15, 1) | BITNUM(input, 7, 0)

        state[1] = BITNUM(input, 56, 31) | BITNUM(input, 48, 30) | BITNUM(input, 40, 29) | BITNUM(input, 32, 28) |
            BITNUM(input, 24, 27) | BITNUM(input, 16, 26) | BITNUM(input, 8, 25) | BITNUM(input, 0, 24) |
            BITNUM(input, 58, 23) | BITNUM(input, 50, 22) | BITNUM(input, 42, 21) | BITNUM(input, 34, 20) |
            BITNUM(input, 26, 19) | BITNUM(input, 18, 18) | BITNUM(input, 10, 17) | BITNUM(input, 2, 16) |
            BITNUM(input, 60, 15) | BITNUM(input, 52, 14) | BITNUM(input, 44, 13) | BITNUM(input, 36, 12) |
            BITNUM(input, 28, 11) | BITNUM(input, 20, 10) | BITNUM(input, 12, 9) | BITNUM(input, 4, 8) |
            BITNUM(input, 62, 7) | BITNUM(input, 54, 6) | BITNUM(input, 46, 5) | BITNUM(input, 38, 4) |
            BITNUM(input, 30, 3) | BITNUM(input, 22, 2) | BITNUM(input, 14, 1) | BITNUM(input, 6, 0)
    }

    static func invIP(_ state: [UInt32], _ output: inout [UInt8]) {
        output[3] = BITNUMINTR(state[1], 7, 7) | BITNUMINTR(state[0], 7, 6) | BITNUMINTR(state[1], 15, 5) |
            BITNUMINTR(state[0], 15, 4) | BITNUMINTR(state[1], 23, 3) | BITNUMINTR(state[0], 23, 2) |
            BITNUMINTR(state[1], 31, 1) | BITNUMINTR(state[0], 31, 0)

        output[2] = BITNUMINTR(state[1], 6, 7) | BITNUMINTR(state[0], 6, 6) | BITNUMINTR(state[1], 14, 5) |
            BITNUMINTR(state[0], 14, 4) | BITNUMINTR(state[1], 22, 3) | BITNUMINTR(state[0], 22, 2) |
            BITNUMINTR(state[1], 30, 1) | BITNUMINTR(state[0], 30, 0)

        output[1] = BITNUMINTR(state[1], 5, 7) | BITNUMINTR(state[0], 5, 6) | BITNUMINTR(state[1], 13, 5) |
            BITNUMINTR(state[0], 13, 4) | BITNUMINTR(state[1], 21, 3) | BITNUMINTR(state[0], 21, 2) |
            BITNUMINTR(state[1], 29, 1) | BITNUMINTR(state[0], 29, 0)

        output[0] = BITNUMINTR(state[1], 4, 7) | BITNUMINTR(state[0], 4, 6) | BITNUMINTR(state[1], 12, 5) |
            BITNUMINTR(state[0], 12, 4) | BITNUMINTR(state[1], 20, 3) | BITNUMINTR(state[0], 20, 2) |
            BITNUMINTR(state[1], 28, 1) | BITNUMINTR(state[0], 28, 0)

        output[7] = BITNUMINTR(state[1], 3, 7) | BITNUMINTR(state[0], 3, 6) | BITNUMINTR(state[1], 11, 5) |
            BITNUMINTR(state[0], 11, 4) | BITNUMINTR(state[1], 19, 3) | BITNUMINTR(state[0], 19, 2) |
            BITNUMINTR(state[1], 27, 1) | BITNUMINTR(state[0], 27, 0)

        output[6] = BITNUMINTR(state[1], 2, 7) | BITNUMINTR(state[0], 2, 6) | BITNUMINTR(state[1], 10, 5) |
            BITNUMINTR(state[0], 10, 4) | BITNUMINTR(state[1], 18, 3) | BITNUMINTR(state[0], 18, 2) |
            BITNUMINTR(state[1], 26, 1) | BITNUMINTR(state[0], 26, 0)

        output[5] = BITNUMINTR(state[1], 1, 7) | BITNUMINTR(state[0], 1, 6) | BITNUMINTR(state[1], 9, 5) |
            BITNUMINTR(state[0], 9, 4) | BITNUMINTR(state[1], 17, 3) | BITNUMINTR(state[0], 17, 2) |
            BITNUMINTR(state[1], 25, 1) | BITNUMINTR(state[0], 25, 0)

        output[4] = BITNUMINTR(state[1], 0, 7) | BITNUMINTR(state[0], 0, 6) | BITNUMINTR(state[1], 8, 5) |
            BITNUMINTR(state[0], 8, 4) | BITNUMINTR(state[1], 16, 3) | BITNUMINTR(state[0], 16, 2) |
            BITNUMINTR(state[1], 24, 1) | BITNUMINTR(state[0], 24, 0)
    }

    // MARK: - Round function

    static func F(_ stateIn: UInt32, _ key: [UInt8]) -> UInt32 {
        var state = stateIn
        var lrgstate = [UInt8](repeating: 0, count: 6)
        var t1: UInt32 = 0
        var t2: UInt32 = 0

        t1 = BITNUMINTL(state, 31, 0) | ((state & 0xf0000000) >> 1) | BITNUMINTL(state, 4, 5) |
            BITNUMINTL(state, 3, 6) | ((state & 0x0f000000) >> 3) | BITNUMINTL(state, 8, 11) |
            BITNUMINTL(state, 7, 12) | ((state & 0x00f00000) >> 5) | BITNUMINTL(state, 12, 17) |
            BITNUMINTL(state, 11, 18) | ((state & 0x000f0000) >> 7) | BITNUMINTL(state, 16, 23)

        t2 = BITNUMINTL(state, 15, 0) | ((state & 0x0000f000) << 15) | BITNUMINTL(state, 20, 5) |
            BITNUMINTL(state, 19, 6) | ((state & 0x00000f00) << 13) | BITNUMINTL(state, 24, 11) |
            BITNUMINTL(state, 23, 12) | ((state & 0x000000f0) << 11) | BITNUMINTL(state, 28, 17) |
            BITNUMINTL(state, 27, 18) | ((state & 0x0000000f) << 9) | BITNUMINTL(state, 0, 23)

        lrgstate[0] = UInt8((t1 >> 24) & 0x000000ff)
        lrgstate[1] = UInt8((t1 >> 16) & 0x000000ff)
        lrgstate[2] = UInt8((t1 >> 8) & 0x000000ff)
        lrgstate[3] = UInt8((t2 >> 24) & 0x000000ff)
        lrgstate[4] = UInt8((t2 >> 16) & 0x000000ff)
        lrgstate[5] = UInt8((t2 >> 8) & 0x000000ff)

        for i in 0..<6 { lrgstate[i] ^= key[i] }

        state = (UInt32(sbox1[SBOXBIT(UInt8(lrgstate[0] >> 2))]) << 28) |
            (UInt32(sbox2[SBOXBIT(UInt8(((lrgstate[0] & 0x03) << 4) | (lrgstate[1] >> 4)))]) << 24) |
            (UInt32(sbox3[SBOXBIT(UInt8(((lrgstate[1] & 0x0f) << 2) | (lrgstate[2] >> 6)))]) << 20) |
            (UInt32(sbox4[SBOXBIT(UInt8(lrgstate[2] & 0x3f))]) << 16) |
            (UInt32(sbox5[SBOXBIT(UInt8(lrgstate[3] >> 2))]) << 12) |
            (UInt32(sbox6[SBOXBIT(UInt8(((lrgstate[3] & 0x03) << 4) | (lrgstate[4] >> 4)))]) << 8) |
            (UInt32(sbox7[SBOXBIT(UInt8(((lrgstate[4] & 0x0f) << 2) | (lrgstate[5] >> 6)))]) << 4) |
            UInt32(sbox8[SBOXBIT(UInt8(lrgstate[5] & 0x3f))])

        state = BITNUMINTL(state, 15, 0) | BITNUMINTL(state, 6, 1) | BITNUMINTL(state, 19, 2) |
            BITNUMINTL(state, 20, 3) | BITNUMINTL(state, 28, 4) | BITNUMINTL(state, 11, 5) |
            BITNUMINTL(state, 27, 6) | BITNUMINTL(state, 16, 7) | BITNUMINTL(state, 0, 8) |
            BITNUMINTL(state, 14, 9) | BITNUMINTL(state, 22, 10) | BITNUMINTL(state, 25, 11) |
            BITNUMINTL(state, 4, 12) | BITNUMINTL(state, 17, 13) | BITNUMINTL(state, 30, 14) |
            BITNUMINTL(state, 9, 15) | BITNUMINTL(state, 1, 16) | BITNUMINTL(state, 7, 17) |
            BITNUMINTL(state, 23, 18) | BITNUMINTL(state, 13, 19) | BITNUMINTL(state, 31, 20) |
            BITNUMINTL(state, 26, 21) | BITNUMINTL(state, 2, 22) | BITNUMINTL(state, 8, 23) |
            BITNUMINTL(state, 18, 24) | BITNUMINTL(state, 12, 25) | BITNUMINTL(state, 29, 26) |
            BITNUMINTL(state, 5, 27) | BITNUMINTL(state, 21, 28) | BITNUMINTL(state, 10, 29) |
            BITNUMINTL(state, 3, 30) | BITNUMINTL(state, 24, 31)

        return state
    }

    // MARK: - Block crypt

    static func crypt(_ input: [UInt8], _ output: inout [UInt8], _ key: [[UInt8]]) {
        var state: [UInt32] = [0, 0]
        IP(&state, input)
        var idx = 0
        while idx < 15 {
            let t = state[1]
            state[1] = F(state[1], key[idx]) ^ state[0]
            state[0] = t
            idx += 1
        }
        state[0] = F(state[1], key[15]) ^ state[0]
        invIP(state, &output)
    }

    // MARK: - 3DES key setup

    /// C# 映射（保真）：
    /// ENCRYPT: KeySchedule(key[0..], s0, E), KeySchedule(key[8..], s1, D), KeySchedule(key[16..], s2, E)
    /// DECRYPT: KeySchedule(key[0..], s2, D), KeySchedule(key[8..], s1, E), KeySchedule(key[16..], s0, D)
    static func tripleDESKeySetup(_ key: [UInt8], _ schedule: inout [[[UInt8]]], _ mode: UInt32) {
        if mode == ENCRYPT {
            keySchedule(Array(key[0..<8]), &schedule[0], mode)
            keySchedule(Array(key[8..<16]), &schedule[1], DECRYPT)
            keySchedule(Array(key[16..<24]), &schedule[2], mode)
        } else {
            keySchedule(Array(key[0..<8]), &schedule[2], mode)
            keySchedule(Array(key[8..<16]), &schedule[1], ENCRYPT)
            keySchedule(Array(key[16..<24]), &schedule[0], mode)
        }
    }

    static func tripleDESCrypt(_ input: [UInt8], _ output: inout [UInt8], _ schedule: [[[UInt8]]]) {
        var temp = [UInt8](repeating: 0, count: 8)
        var temp2 = [UInt8](repeating: 0, count: 8)
        crypt(input, &temp, schedule[0])
        crypt(temp, &temp2, schedule[1])
        crypt(temp2, &output, schedule[2])
    }

    static func newSchedule() -> [[[UInt8]]] {
        [[[UInt8]]](repeating: [[UInt8]](repeating: [UInt8](repeating: 0, count: 6), count: 16), count: 3)
    }
}

/// QRC lyric decrypter: hex → QQ 3DES → zlib → (optional inner XML).
/// Port of `Decrypter/Qrc/Decrypter.cs` (Apache-2.0).
enum QQQrcDecrypter {
    static let qqKey = [UInt8]("!@#)(*$%123ZXC!@!@#)(NHL".utf8)

    static func decryptLyrics(_ encryptedHex: String) -> String? {
        var bytes = [UInt8]()
        var idx = encryptedHex.startIndex
        while idx < encryptedHex.endIndex {
            let next = encryptedHex.index(idx, offsetBy: 2, limitedBy: encryptedHex.endIndex) ?? encryptedHex.endIndex
            let chunk = String(encryptedHex[idx..<next])
            if let b = UInt8(chunk, radix: 16) { bytes.append(b) }
            idx = next
        }
        guard !bytes.isEmpty else { return nil }

        var schedule = QQDesHelper.newSchedule()
        QQDesHelper.tripleDESKeySetup(qqKey, &schedule, QQDesHelper.DECRYPT)

        var data = [UInt8](repeating: 0, count: bytes.count + 8)
        var i = 0
        while i < bytes.count {
            var temp = [UInt8](repeating: 0, count: 8)
            var block = [UInt8](repeating: 0, count: 8)
            let n = min(8, bytes.count - i)
            block.replaceSubrange(0..<n, with: bytes[i..<i + n])
            QQDesHelper.tripleDESCrypt(block, &temp, schedule)
            for j in 0..<8 where i + j < bytes.count {
                data[i + j] = temp[j]
            }
            i += 8
        }

        guard let unzipped = Zlib.inflate(Data(data)) else { return nil }
        var content = String(decoding: unzipped, as: UTF8.self)
        if content.hasPrefix("\u{feff}") { content = String(content.dropFirst()) }

        return unwrapLyricXML(content)
    }

    /// Inner XML wrapper: `<Lyric_1 … LyricContent="…"/>`. QQ does NOT escape
    /// `"` inside the attribute (e.g. `Jason "DaHeala" Quenneville` in After
    /// Hours), so the value runs to the LAST `"/>`, not the first quote.
    static func unwrapLyricXML(_ content: String) -> String {
        guard content.contains("<?xml"),
              let open = content.range(of: "LyricContent=\""),
              let close = content.range(of: "\"/>", options: .backwards),
              close.lowerBound >= open.upperBound else { return content }
        return String(content[open.upperBound..<close.lowerBound])
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
