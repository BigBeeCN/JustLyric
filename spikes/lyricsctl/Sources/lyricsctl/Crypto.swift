import Foundation
import CryptoKit
import Compression
import CommonCrypto

// MARK: - MD5

enum MD5 {
    public static func hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func data(_ string: String) -> Data {
        Data(Insecure.MD5.hash(data: Data(string.utf8)))
    }
}

// MARK: - AES-128 (ECB / CBC) via CommonCrypto

enum AES128 {

    public enum AESMode {
        case ecb
        case cbc(iv: Data)
    }

    public static func ecbEncrypt(_ input: Data, key: Data) throws -> Data {
        try crypt(input, key: key, mode: .ecb, operation: CCOperation(kCCEncrypt))
    }

    public static func ecbDecrypt(_ input: Data, key: Data) throws -> Data {
        try crypt(input, key: key, mode: .ecb, operation: CCOperation(kCCDecrypt))
    }

    public static func cbcEncrypt(_ input: Data, key: Data, iv: Data) throws -> Data {
        try crypt(input, key: key, mode: .cbc(iv: iv), operation: CCOperation(kCCEncrypt))
    }

    public static func cbcDecrypt(_ input: Data, key: Data, iv: Data) throws -> Data {
        try crypt(input, key: key, mode: .cbc(iv: iv), operation: CCOperation(kCCDecrypt))
    }

    private static func crypt(_ input: Data, key: Data, mode: AESMode,
                              operation: CCOperation) throws -> Data {
        var outLength = 0
        var outBytes = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
        var options: CCOptions = CCOptions(kCCOptionPKCS7Padding)
        let outCapacity = outBytes.count
        let inputCount = input.count
        let keyCount = key.count

        let status: CCCryptorStatus
        switch mode {
        case .ecb:
            options |= CCOptions(kCCOptionECBMode)
            status = outBytes.withUnsafeMutableBytes { outPtr in
                input.withUnsafeBytes { inPtr in
                    key.withUnsafeBytes { keyPtr in
                        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES128), options,
                                keyPtr.baseAddress, keyCount,
                                nil,
                                inPtr.baseAddress, inputCount,
                                outPtr.baseAddress, outCapacity, &outLength)
                    }
                }
            }
        case .cbc(let iv):
            status = outBytes.withUnsafeMutableBytes { outPtr in
                input.withUnsafeBytes { inPtr in
                    key.withUnsafeBytes { keyPtr in
                        iv.withUnsafeBytes { ivPtr in
                            CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES128), options,
                                    keyPtr.baseAddress, keyCount,
                                    ivPtr.baseAddress,
                                    inPtr.baseAddress, inputCount,
                                    outPtr.baseAddress, outCapacity, &outLength)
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

// MARK: - Zlib / raw deflate inflate

enum Zlib {

    /// Inflates `data`, trying the common framing variants:
    /// zlib (RFC 1950) wrapper, raw deflate, and zlib without the checksum.
    public static func inflate(_ data: Data) -> Data? {
        if let result = inflateRaw(data) { return result }
        if data.count > 2, let result = inflateRaw(data.dropFirst(2)) { return result }
        if data.count > 6, let result = inflateRaw(data.dropFirst(2).dropLast(4)) { return result }
        return nil
    }

    private static func inflateRaw(_ data: Data) -> Data? {
        let dummyOut = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        let dummyIn = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer {
            dummyOut.deallocate()
            dummyIn.deallocate()
        }
        var stream = compression_stream(dst_ptr: dummyOut, dst_size: 0,
                                        src_ptr: dummyIn, src_size: 0, state: nil)
        var status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard status != COMPRESSION_STATUS_ERROR else { return nil }
        defer { compression_stream_destroy(&stream) }

        let dstSize = max(1024, data.count * 8)
        var output = Data()
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstSize)
        defer { dstBuffer.deallocate() }

        return data.withUnsafeBytes { (srcPtr: UnsafeRawBufferPointer) -> Data? in
            guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return nil }
            stream.src_ptr = srcBase
            stream.src_size = data.count

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = dstSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = dstSize - stream.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return output
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return nil
                }
                if stream.src_size == 0 && produced == 0 {
                    return output.isEmpty ? nil : output
                }
            }
        }
    }
}
