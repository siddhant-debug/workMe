import Foundation

/// Appends timestamped lines to diagnostics.log in the session folder. Safe from any thread.
/// Each line: wall clock, seconds since boot (the same clock as the sample timestamps), message.
final class DiagnosticLog {
    private let handle: FileHandle
    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = .current
        return f
    }()

    init(directory: URL) throws {
        let url = directory.appendingPathComponent(RecorderKeys.diagnosticsFile)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
    }

    func log(_ message: String) {
        let uptime = String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
        let line = "\(formatter.string(from: Date())) up=\(uptime) \(message)\n"
        lock.lock()
        defer { lock.unlock() }
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.synchronize()
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        try? handle.close()
    }
}
