import Compression
import Foundation

/// Compresses and decompresses a file in 1 MB pieces, so memory stays small for a 150 MB file.
/// The output is raw deflate (RFC 1951, what Apple's COMPRESSION_ZLIB writes).
/// Python reads it with zlib.decompress(data, -15).
enum SampleCompressor {
    enum Failure: Error {
        case cannotStart
        case failed
        case truncated
    }

    static func compress(_ source: URL, to destination: URL, chunk: Int = 1 << 20) throws {
        try run(source, destination, encode: true, chunk: chunk)
    }

    static func decompress(_ source: URL, to destination: URL, chunk: Int = 1 << 20) throws {
        try run(source, destination, encode: false, chunk: chunk)
    }

    /// Writes to destination.part and renames it, so a failure never leaves a half file under the real name.
    private static func run(_ source: URL, _ destination: URL, encode: Bool, chunk: Int) throws {
        let fm = FileManager.default
        let part = destination.appendingPathExtension("part")
        try? fm.removeItem(at: part)
        guard fm.createFile(atPath: part.path, contents: nil) else { throw Failure.cannotStart }
        do {
            let input = try FileHandle(forReadingFrom: source)
            let output = try FileHandle(forWritingTo: part)
            defer {
                try? input.close()
                try? output.close()
            }
            try process(input, output, encode: encode, chunk: chunk)
        } catch {
            try? fm.removeItem(at: part)
            throw error
        }
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: part, to: destination)
    }

    private static func process(_ input: FileHandle, _ output: FileHandle, encode: Bool, chunk: Int) throws {
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }
        var stream = compression_stream(dst_ptr: placeholder, dst_size: 0,
                                        src_ptr: UnsafePointer(placeholder), src_size: 0, state: nil)
        let operation = encode ? COMPRESSION_STREAM_ENCODE : COMPRESSION_STREAM_DECODE
        guard compression_stream_init(&stream, operation, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw Failure.cannotStart
        }
        defer { compression_stream_destroy(&stream) }

        let out = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { out.deallocate() }
        var finished = false

        while !finished {
            let data = try input.read(upToCount: chunk) ?? Data()
            let atEnd = data.isEmpty
            let flags = atEnd ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            var idleCalls = 0
            try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(placeholder)
                stream.src_size = data.count
                repeat {
                    stream.dst_ptr = out
                    stream.dst_size = chunk
                    let status = compression_stream_process(&stream, flags)
                    guard status == COMPRESSION_STATUS_OK || status == COMPRESSION_STATUS_END else {
                        throw Failure.failed
                    }
                    let produced = chunk - stream.dst_size
                    if produced > 0 {
                        try output.write(contentsOf: Data(bytes: out, count: produced))
                        idleCalls = 0
                    } else {
                        idleCalls += 1
                    }
                    if status == COMPRESSION_STATUS_END { finished = true }
                    // Decoding a cut-off file never reaches END; stop instead of looping.
                    if atEnd && !finished && idleCalls >= 2 { throw Failure.truncated }
                } while !finished && (atEnd || stream.src_size > 0 || stream.dst_size == 0)
            }
        }
    }
}
