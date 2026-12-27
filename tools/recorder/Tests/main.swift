import Foundation

// Basic checks for the Recorder code that does not need a watch. Run: Tests/run_checks.sh
var failures = 0
func check(_ ok: Bool, _ message: String) {
    print((ok ? "PASS  " : "FAIL  ") + message)
    if !ok { failures += 1 }
}

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-checks-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

// ---- row formatting ----
let row = SessionStore.row([3408.329825394794, 0.016203472390770912, -0.9934328198432922])
check(row == "3408.329825,0.016203,-0.993433", "numbers are written with 6 decimals")
check(SessionStore.row([]) == "", "no values give an empty row")
check(SessionStore.row([0, -0.0000004]).hasPrefix("0.000000,"), "zero keeps its decimals")

// ---- file list logic ----
let all: Set<String> = ["header.json", "samples.csv", "samples.csv.z", "sets.csv", "diagnostics.log", "activity.csv", "headphones.csv"]
check(RecorderKeys.filesToSend(present: all) == ["header.json", "samples.csv.z", "sets.csv", "diagnostics.log", "activity.csv", "headphones.csv"],
      "compressed samples are sent instead of samples.csv, headphones.csv is sent last")
check(RecorderKeys.filesToSend(present: all.subtracting(["samples.csv.z"]))[1] == "samples.csv",
      "no .z file: samples.csv is sent")
check(RecorderKeys.filesToSend(present: all).count == RecorderKeys.filesPerSession, "always 6 files")
check(RecorderKeys.filesPerSession == 6, "a session has six files (decision 0011)")
check(RecorderKeys.allNames.contains("headphones.csv"), "the phone accepts headphones.csv")
check(RecorderKeys.status(present: all, complete: true) == "complete: 6/6 files", "all files and complete")
check(RecorderKeys.status(present: all, complete: false).contains("not finished"), "all files, not complete")
check(RecorderKeys.status(present: ["header.json", "samples.csv", "sets.csv"], complete: true)
        == "3/6 files, no diagnostics.log, activity.csv, headphones.csv (older build)",
      "older build without diagnostics.log, activity.csv and headphones.csv")
check(RecorderKeys.status(present: ["header.json", "samples.csv.z", "sets.csv", "diagnostics.log"], complete: true)
        == "4/6 files, no activity.csv, headphones.csv (older build)", "build 5 session without activity.csv is older, not partial")
check(RecorderKeys.status(present: ["header.json", "samples.csv.z", "sets.csv", "diagnostics.log", "activity.csv"], complete: true)
        == "5/6 files, no headphones.csv (older build)", "build 7 session without headphones.csv is older, not partial")
let partial = RecorderKeys.status(present: ["header.json"], complete: true)
check(partial == "partial: 1/6 files (missing samples.csv, sets.csv, diagnostics.log, activity.csv, headphones.csv)", "1/6 names the missing files: \(partial)")
check(RecorderKeys.status(present: ["header.json", "samples.csv.z", "sets.csv", "diagnostics.log", "activity.csv", "headphones.csv"], complete: true)
        == "complete: 6/6 files", "samples.csv.z counts as the samples file")
check(RecorderKeys.missing(present: []).count == 6, "empty folder misses 6")
check(RecorderKeys.status(present: ["sets.csv", "diagnostics.log", "activity.csv", "headphones.csv", "samples.csv.z"], complete: true).hasPrefix("partial"),
      "header.json missing is partial")
check(RecorderKeys.status(present: ["header.json", "samples.csv.z", "diagnostics.log", "activity.csv", "headphones.csv"], complete: true)
        .hasPrefix("partial: 5/6 files (missing sets.csv"), "sets.csv missing is partial, not older build")

// ---- activity.csv row ----
check(ActivityFormat.row(timestamp: 4964.8428174, stationary: false, walking: true, running: false,
                         automotive: false, cycling: false, unknown: false, confidence: 2)
        == "4964.842817,0,1,0,0,0,0,2", "activity row: timestamp, six flags, confidence")
check(ActivityFormat.columns.count == 8, "activity.csv has 8 columns")

// ---- headphones.csv row (decision 0011) ----
let motion: [Double] = [0.0123456789, -0.98, 0.1,      // gravity
                        0.01, -0.02, 0.03,             // userAcceleration
                        0.5, -0.25, 0.125,             // rotationRate
                        0.1, 0.2, 0.3, 0.9]            // attitude x y z w
check(HeadphoneFormat.columns.count == 16, "headphones.csv has 16 columns")
check(Array(HeadphoneFormat.columns.prefix(2)) == ["timestamp", "uptime"], "headphones.csv starts with timestamp, uptime")
check(Array(HeadphoneFormat.columns.dropFirst(2).prefix(13)) == Array(SessionStore.sampleColumns.dropFirst(1)),
      "headphones.csv motion columns are the samples.csv columns, same names and order")
check(HeadphoneFormat.columns.last == "location", "headphones.csv ends with location")
check(HeadphoneFormat.row(timestamp: 4964.8428174, uptime: 4964.9, motion: motion, location: "left")
        == "4964.842817,4964.900000,0.012346,-0.980000,0.100000,0.010000,-0.020000,0.030000,0.500000,-0.250000,0.125000,0.100000,0.200000,0.300000,0.900000,left",
      "headphones row: 6 decimals, motion in samples.csv order, location last")
check(HeadphoneFormat.row(timestamp: 1, uptime: 2, motion: motion, location: "right").split(separator: ",").count == 16, "a row has 16 fields")
check(HeadphoneFormat.row(timestamp: 1, uptime: 2, motion: [1, 2], location: "left") == "", "a row with the wrong number of values is empty, not guessed")
check(HeadphoneFormat.location(rawValue: 1) == "left" && HeadphoneFormat.location(rawValue: 2) == "right"
        && HeadphoneFormat.location(rawValue: 0) == "default" && HeadphoneFormat.location(rawValue: 9) == "default",
      "location: 1 left, 2 right, anything else default")

// ---- compressor ----
func write(_ name: String, _ data: Data) -> URL {
    let u = tmp.appendingPathComponent(name)
    try! data.write(to: u)
    return u
}
func roundTrip(_ name: String, _ data: Data, chunk: Int) -> (ok: Bool, packed: Int) {
    let src = write(name, data)
    let z = tmp.appendingPathComponent(name + ".z")
    let back = tmp.appendingPathComponent(name + ".back")
    do {
        try SampleCompressor.compress(src, to: z, chunk: chunk)
        try SampleCompressor.decompress(z, to: back, chunk: chunk)
    } catch { return (false, 0) }
    let packed = (try? FileManager.default.attributesOfItem(atPath: z.path)[.size] as? Int) ?? 0
    return ((try? Data(contentsOf: back)) == data, packed)
}

var rng = SystemRandomNumberGenerator()
var lines = ""
for i in 0..<20000 {
    lines += SessionStore.row([Double(i) * 0.005, Double.random(in: -1...1, using: &rng), Double.random(in: -1...1, using: &rng)]) + "\n"
}
let text = Data(lines.utf8)
let r1 = roundTrip("small.csv", text, chunk: 1 << 20)
check(r1.ok, "round trip, 1 MB chunks, \(text.count / 1024) KB")
check(r1.packed > 0 && r1.packed < text.count, "compressed file is smaller (\(r1.packed / 1024) KB)")
check(roundTrip("tiny-chunk.csv", text, chunk: 4096).ok, "round trip with 4 KB chunks (many pieces)")
check(roundTrip("odd-chunk.csv", text, chunk: 1000).ok, "round trip with 1000 byte chunks")
check(roundTrip("empty.csv", Data(), chunk: 1 << 20).ok, "empty file round trips")
check(roundTrip("one.csv", Data("a\n".utf8), chunk: 1 << 20).ok, "one-line file round trips")

var big = Data()
for _ in 0..<40 { big.append(text) }  // about 30 MB
let r2 = roundTrip("big.csv", big, chunk: 1 << 20)
check(r2.ok, "round trip of \(big.count / 1_000_000) MB")

// leaves only the real file
check(!exists(tmp.appendingPathComponent("small.csv.z.part")), "no .part file left after success")

// bad input
let garbage = write("garbage.z", Data((0..<5000).map { _ in UInt8.random(in: 0...255) }))
var failed = false
do { try SampleCompressor.decompress(garbage, to: tmp.appendingPathComponent("garbage.out")) } catch { failed = true }
check(failed, "garbage input throws")
check(!exists(tmp.appendingPathComponent("garbage.out")), "failed decompress leaves no output file")
check(!exists(tmp.appendingPathComponent("garbage.out.part")), "failed decompress leaves no .part file")

let packedData = try! Data(contentsOf: tmp.appendingPathComponent("small.csv.z"))
let cut = write("cut.z", packedData.prefix(packedData.count / 2))
failed = false
do { try SampleCompressor.decompress(cut, to: tmp.appendingPathComponent("cut.out")) } catch { failed = true }
check(failed, "a cut-off compressed file throws instead of looping")

failed = false
do { try SampleCompressor.compress(tmp.appendingPathComponent("does-not-exist"), to: tmp.appendingPathComponent("x.z")) } catch { failed = true }
check(failed && !exists(tmp.appendingPathComponent("x.z")), "missing source throws, no output")

// replaces an old destination
_ = write("old.z", Data("old".utf8))
try! SampleCompressor.compress(write("new.csv", text), to: tmp.appendingPathComponent("old.z"))
try! SampleCompressor.decompress(tmp.appendingPathComponent("old.z"), to: tmp.appendingPathComponent("old.back"))
check((try? Data(contentsOf: tmp.appendingPathComponent("old.back"))) == text, "existing destination is replaced")

// a file for the Python check (run_checks.sh decodes it with zlib)
try? SampleCompressor.compress(write("for-python.csv", text), to: tmp.appendingPathComponent("for-python.csv.z"))
if let out = CommandLine.arguments.dropFirst().first {
    try? FileManager.default.removeItem(atPath: out)
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    try? FileManager.default.copyItem(at: tmp.appendingPathComponent("for-python.csv"), to: URL(fileURLWithPath: out + "/plain.csv"))
    try? FileManager.default.copyItem(at: tmp.appendingPathComponent("for-python.csv.z"), to: URL(fileURLWithPath: out + "/packed.z"))
}

// ---- SessionStore end to end ----
SessionStore.sessionsRoot = tmp.appendingPathComponent("Sessions")
let header = SessionHeader(sessionId: "20261111-000000-test", deviceModel: "Watch", watchOSVersion: "11",
                           wrist: "left", crownSide: "right", batchedApiSupported: true,
                           appVersion: "1.0 (4)", clockAnchor: nil, complete: false)
let store = try! SessionStore(header: header)
for i in 0..<5000 {
    store.appendSampleRow(SessionStore.row([100 + Double(i) * 0.005] + (0..<13).map { _ in Double.random(in: -1...1, using: &rng) }))
}
store.flushSamples()
store.markComplete(measuredRateHz: 199.6)
store.finishSamples()
store.close(compress: false)
let dir = store.directory
check(exists(dir.appendingPathComponent("samples.csv.z")), "finishSamples writes samples.csv.z")
check(exists(dir.appendingPathComponent("samples.csv")), "samples.csv stays on the watch")
let csv = try! String(contentsOf: dir.appendingPathComponent("samples.csv"), encoding: .utf8)
check(csv.split(separator: "\n").count == 5001, "header + 5000 rows in samples.csv")
let logText = try! String(contentsOf: dir.appendingPathComponent("diagnostics.log"), encoding: .utf8)
check(logText.contains("compress: samples.csv") && logText.contains("samples.csv.z"), "compression result is in diagnostics.log")
let unpacked = tmp.appendingPathComponent("unpacked.csv")
try! SampleCompressor.decompress(dir.appendingPathComponent("samples.csv.z"), to: unpacked)
check((try! Data(contentsOf: unpacked)) == (try! Data(contentsOf: dir.appendingPathComponent("samples.csv"))), "decompressed file equals samples.csv byte for byte")
let presentNow = Set(RecorderKeys.allNames.filter { exists(dir.appendingPathComponent($0)) })
check(RecorderKeys.status(present: presentNow.union(["activity.csv", "headphones.csv"]), complete: true) == "complete: 6/6 files", "a finished session reads as complete on the phone")
check(RecorderKeys.status(present: presentNow, complete: true) == "4/6 files, no activity.csv, headphones.csv (older build)", "without activity.csv and headphones.csv the phone says older build")
check(RecorderKeys.filesToSend(present: presentNow).contains("samples.csv.z"), "sender picks the compressed file")
let headerText = try! String(contentsOf: dir.appendingPathComponent("header.json"), encoding: .utf8)
check(headerText.contains("\"complete\" : true") && headerText.contains("199.6"), "header marked complete with the rate")

// compress failure falls back to samples.csv
let header2 = SessionHeader(sessionId: "20261111-000001-fail", deviceModel: "Watch", watchOSVersion: "11",
                            wrist: "left", crownSide: "right", batchedApiSupported: true,
                            appVersion: "1.0 (4)", clockAnchor: nil, complete: false)
let store2 = try! SessionStore(header: header2)
store2.appendSampleRow("1,2,3")
store2.flushSamples()
try? FileManager.default.removeItem(at: store2.directory.appendingPathComponent("samples.csv"))  // makes compressing fail
store2.finishSamples(compress: true)
store2.close(compress: false)
let log2 = (try? String(contentsOf: store2.directory.appendingPathComponent("diagnostics.log"), encoding: .utf8)) ?? ""
check(log2.contains("compress: FAILED"), "a failed compression is written to diagnostics.log")
check(!exists(store2.directory.appendingPathComponent("samples.csv.z")), "a failed compression leaves no samples.csv.z")

// ---- set marks (decision 0010) ----
let setsURL = store2.directory.appendingPathComponent("sets.csv")
func setsLines() -> [String] {
    ((try? String(contentsOf: setsURL, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}
check(setsLines() == ["setIndex,start,end,exercise,reps", ""], "no marks leaves sets.csv header-only")
store2.writeSets([(start: 3408.3298254, end: nil)])
check(setsLines() == ["setIndex,start,end,exercise,reps", "1,3408.329825,,,", ""], "an open set has an empty end, exercise and reps empty")
store2.writeSets([(start: 10, end: 32.5), (start: 100.25, end: 130)])
check(setsLines() == ["setIndex,start,end,exercise,reps", "1,10.000000,32.500000,,", "2,100.250000,130.000000,,", ""],
      "closed sets have both times with 6 decimals; a rewrite replaces the old rows")

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
