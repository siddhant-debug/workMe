import Foundation

struct ClockAnchor: Codable {
    /// Core Motion timestamp of the first sample (seconds since boot).
    var coreMotionTimestamp: Double
    /// Wall-clock time that sample arrived, ISO 8601 with time zone.
    var wallClock: String
}

struct SessionHeader: Codable {
    var formatVersion = 1
    var sessionId: String
    var deviceModel: String
    var watchOSVersion: String
    var wrist: String
    var crownSide: String
    /// Which motion API ran: "CMBatchedSensorManager" or "CMMotionManager". Set when motion starts.
    var motionApi: String?
    /// Samples per second measured while samples were arriving (gaps excluded). Set when the session ends.
    var measuredRateHz: Double?
    var batchedApiSupported: Bool
    var appVersion: String
    var clockAnchor: ClockAnchor?
    var complete: Bool
}

/// Writes one session folder: header.json, samples.csv, sets.csv (set marks, times only; header only if none), diagnostics.log.
/// activity.csv and headphones.csv are written into the same folder by their own loggers.
/// Samples are appended by the motion queue only.
final class SessionStore {
    static let sampleColumns = [
        "timestamp",
        "gravityX", "gravityY", "gravityZ",
        "userAccelerationX", "userAccelerationY", "userAccelerationZ",
        "rotationRateX", "rotationRateY", "rotationRateZ",
        "attitudeX", "attitudeY", "attitudeZ", "attitudeW",
    ]
    static let setColumns = ["setIndex", "start", "end", "exercise", "reps"]

    /// Where session folders go. A variable only so a test can point it at a temp folder.
    static var sessionsRoot: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sessions", isDirectory: true)

    let directory: URL
    let diagnostics: DiagnosticLog
    private(set) var header: SessionHeader
    private let samplesHandle: FileHandle
    private var buffer = ""
    private var lastFlush = Date()
    private let flushEvery: TimeInterval = 3
    private let headerLock = NSLock()

    init(header: SessionHeader) throws {
        self.header = header
        directory = Self.sessionsRoot.appendingPathComponent(header.sessionId, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let samplesURL = directory.appendingPathComponent(RecorderKeys.samplesFile)
        let setsURL = directory.appendingPathComponent(RecorderKeys.setsFile)
        try (Self.sampleColumns.joined(separator: ",") + "\n").write(to: samplesURL, atomically: true, encoding: .utf8)
        try (Self.setColumns.joined(separator: ",") + "\n").write(to: setsURL, atomically: true, encoding: .utf8)
        samplesHandle = try FileHandle(forWritingTo: samplesURL)
        try samplesHandle.seekToEnd()
        diagnostics = try DiagnosticLog(directory: directory)
        try writeHeader()
    }

    // MARK: header

    func writeHeader() throws {
        headerLock.lock()
        defer { headerLock.unlock() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(header)
        try data.write(to: directory.appendingPathComponent(RecorderKeys.headerFile), options: .atomic)
    }

    func setMotionApi(_ name: String) {
        headerLock.lock()
        header.motionApi = name
        headerLock.unlock()
        try? writeHeader()
    }

    func setClockAnchor(_ anchor: ClockAnchor) {
        headerLock.lock()
        header.clockAnchor = anchor
        headerLock.unlock()
        try? writeHeader()
    }

    func markComplete(measuredRateHz: Double?) {
        headerLock.lock()
        header.complete = true
        header.measuredRateHz = measuredRateHz
        headerLock.unlock()
        try? writeHeader()
    }

    // MARK: set marks (decision 0010)

    /// Rewrites sets.csv with the marked sets. Times only: exercise and reps stay empty (they come from plan.txt on the Mac).
    /// An open set (started, not ended) has an empty end. Called on every mark, so a crash keeps what was marked.
    func writeSets(_ marks: [(start: Double, end: Double?)]) {
        var text = Self.setColumns.joined(separator: ",") + "\n"
        for (index, mark) in marks.enumerated() {
            let end = mark.end.map { String(format: "%.6f", $0) } ?? ""
            text += "\(index + 1),\(String(format: "%.6f", mark.start)),\(end),,\n"
        }
        headerLock.lock()
        defer { headerLock.unlock() }
        try? text.write(to: directory.appendingPathComponent(RecorderKeys.setsFile), atomically: true, encoding: .utf8)
    }

    // MARK: samples (motion queue only)

    func appendSampleRow(_ row: String) {
        buffer += row
        buffer += "\n"
        if Date().timeIntervalSince(lastFlush) >= flushEvery { flushSamples() }
    }

    func flushSamples() {
        lastFlush = Date()
        guard !buffer.isEmpty, let data = buffer.data(using: .utf8) else { return }
        buffer = ""
        try? samplesHandle.write(contentsOf: data)
        try? samplesHandle.synchronize()
    }

    /// One CSV row, every number with 6 decimals. The sensor values are float32, so nothing real is lost,
    /// and the file is about half the size before compression.
    static func row(_ values: [Double]) -> String {
        values.map { String(format: "%.6f", $0) }.joined(separator: ",")
    }

    /// Closes the files. Compresses samples.csv to samples.csv.z first (blocking: call off the main thread).
    /// If compressing fails the error goes to the log and samples.csv is sent as it is.
    func finishSamples(compress: Bool = true) {
        try? samplesHandle.close()
        if compress { compressSamples() }
    }

    func close(compress: Bool = true) {
        finishSamples(compress: compress)
        diagnostics.close()
    }

    private func compressSamples() {
        let source = directory.appendingPathComponent(RecorderKeys.samplesFile)
        let target = directory.appendingPathComponent(RecorderKeys.samplesCompressedFile)
        let started = Date()
        do {
            try SampleCompressor.compress(source, to: target)
            let before = Self.size(source), after = Self.size(target)
            diagnostics.log("compress: samples.csv \(before / 1024) KB -> samples.csv.z \(after / 1024) KB "
                + "in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        } catch {
            try? FileManager.default.removeItem(at: target)
            diagnostics.log("compress: FAILED (\(error)); sending samples.csv uncompressed")
        }
    }

    private static func size(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int) ?? 0
    }
}
