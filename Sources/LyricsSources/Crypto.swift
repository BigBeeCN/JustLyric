import Foundation
import CryptoKit
import LyricsKit
import CommonCrypto

/// Crypto helpers for provider protocols, ported from
/// spikes/lyricsctl Crypto.swift (verified live in P0).
enum MD5 {
    static func hex(_ string: String) -> String {
        Insecure.MD5.hash(data: Data(string.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// AES-128 via CommonCrypto (NetEase eapi uses ECB).
enum AES128 {
    enum Mode {
        case ecb
        case cbc(iv: Data)
    }

    static func ecbEncrypt(_ input: Data, key: Data) throws -> Data {
        try crypt(input, key: key, mode: .ecb, operation: CCOperation(kCCEncrypt))
    }

    private static func crypt(_ input: Data, key: Data, mode: Mode,
                              operation: CCOperation) throws -> Data {
        var outLength = 0
        var outBytes = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
        var options = CCOptions(kCCOptionPKCS7Padding)
        let capacity = outBytes.count
        let status: CCCryptorStatus
        switch mode {
        case .ecb:
            options |= CCOptions(kCCOptionECBMode)
            status = outBytes.withUnsafeMutableBytes { out in
                input.withUnsafeBytes { `in` in
                    key.withUnsafeBytes { k in
                        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES128),
                                options, k.baseAddress, key.count, nil,
                                `in`.baseAddress, input.count,
                                out.baseAddress, capacity, &outLength)
                    }
                }
            }
        case .cbc(let iv):
            status = outBytes.withUnsafeMutableBytes { out in
                input.withUnsafeBytes { `in` in
                    key.withUnsafeBytes { k in
                        iv.withUnsafeBytes { v in
                            CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES128),
                                    options, k.baseAddress, key.count,
                                    v.baseAddress,
                                    `in`.baseAddress, input.count,
                                    out.baseAddress, capacity, &outLength)
                        }
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw LyricsError.provider("AES crypt failed (\(status))")
        }
        return Data(outBytes.prefix(outLength))
    }
}
