import Foundation
import Compression

/// Zlib / raw-deflate inflate via Compression framework.
/// Ported from spikes/lyricsctl Crypto.swift (Test/2 origin).
public enum Zlib {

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
        var status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE,
                                             COMPRESSION_ZLIB)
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
                status = compression_stream_process(
                    &stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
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
