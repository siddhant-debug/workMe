import Foundation

/// Names shared by the watch and the phone. The file format is the contract.
enum RecorderKeys {
    /// WatchConnectivity file metadata.
    static let sessionId = "sessionId"
    static let fileName = "fileName"
    /// Id of one send attempt. Results of an older attempt (cancelled or repeated transfers) are ignored.
    static let attempt = "attempt"

    /// The files in every session folder. sets.csv holds the set start and end marks
    /// made on the watch (exercise and reps empty, decision 0010); header only if no set was marked.
    static let headerFile = "header.json"
    static let samplesFile = "samples.csv"
    /// samples.csv compressed on the watch at End session (raw deflate). Sent instead of samples.csv.
    static let samplesCompressedFile = "samples.csv.z"
    static let setsFile = "sets.csv"
    static let diagnosticsFile = "diagnostics.log"
    /// What the system thinks the wearer does (walking, stationary). Same clock as samples.csv.
    static let activityFile = "activity.csv"
    /// AirPods head motion recorded on the watch (decision 0011). Header only if no AirPods were available.
    static let headphonesFile = "headphones.csv"

    /// Every file name the phone accepts.
    static let allNames = [headerFile, samplesFile, samplesCompressedFile, setsFile, diagnosticsFile, activityFile, headphonesFile]

    /// The six files of one session. The samples file counts once, compressed or not.
    static let filesPerSession = 6

    /// Files older builds did not write. A session without them is "older build", not "partial".
    static let optionalFiles = [diagnosticsFile, activityFile, headphonesFile]

    /// Which files the watch sends: the compressed samples file if it exists, otherwise samples.csv.
    static func filesToSend(present: Set<String>) -> [String] {
        [headerFile, present.contains(samplesCompressedFile) ? samplesCompressedFile : samplesFile,
         setsFile, diagnosticsFile, activityFile, headphonesFile]
    }

    /// Logical files not yet in a folder. Missing samples shows as "samples.csv".
    /// Older builds did not write diagnostics.log.
    static func missing(present: Set<String>) -> [String] {
        var result: [String] = []
        if !present.contains(headerFile) { result.append(headerFile) }
        if !present.contains(samplesFile) && !present.contains(samplesCompressedFile) { result.append(samplesFile) }
        if !present.contains(setsFile) { result.append(setsFile) }
        if !present.contains(diagnosticsFile) { result.append(diagnosticsFile) }
        if !present.contains(activityFile) { result.append(activityFile) }
        if !present.contains(headphonesFile) { result.append(headphonesFile) }
        return result
    }

    /// The line the phone shows for a session folder.
    static func status(present: Set<String>, complete: Bool) -> String {
        let missing = missing(present: present)
        let have = filesPerSession - missing.count
        if missing.contains(where: { !optionalFiles.contains($0) }) {
            return "partial: \(have)/\(filesPerSession) files (missing \(missing.joined(separator: ", ")))"
        }
        if !missing.isEmpty {
            return "\(have)/\(filesPerSession) files, no \(missing.joined(separator: ", ")) (older build)"
        }
        return complete ? "complete: \(filesPerSession)/\(filesPerSession) files"
            : "\(filesPerSession) files, recording not finished (complete=false)"
    }
}
