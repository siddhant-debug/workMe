import CoreMotion
import Foundation

/// Records what the system thinks the wearer is doing (stationary, walking, ...) to activity.csv.
/// It is an extra clue for labelling on the Mac. No UI. If the watch does not provide activity updates,
/// the file holds only its header line and the reason goes to diagnostics.log.
/// Timestamps are CMLogItem timestamps: seconds since boot, the same clock as samples.csv.
final class ActivityLogger {
    private let manager = CMMotionActivityManager()
    private let queue = OperationQueue()
    private let handle: FileHandle?
    private let log: (String) -> Void
    private var count = 0

    init(directory: URL, log: @escaping (String) -> Void) {
        self.log = log
        queue.maxConcurrentOperationCount = 1
        let url = directory.appendingPathComponent(RecorderKeys.activityFile)
        let header = (ActivityFormat.columns.joined(separator: ",") + "\n").data(using: .utf8)
        FileManager.default.createFile(atPath: url.path, contents: header)
        handle = try? FileHandle(forWritingTo: url)
        try? handle?.seekToEnd()
    }

    func start() {
        guard CMMotionActivityManager.isActivityAvailable() else {
            log("activity: not available on this watch (activity.csv has only its header)")
            return
        }
        log("activity: starting, authorization \(CMMotionActivityManager.authorizationStatus().rawValue)")
        manager.startActivityUpdates(to: queue) { [weak self] activity in
            guard let self, let activity else { return }
            self.write(activity)
        }
    }

    private func write(_ a: CMMotionActivity) {
        let row = ActivityFormat.row(timestamp: a.timestamp, stationary: a.stationary, walking: a.walking, running: a.running,
                           automotive: a.automotive, cycling: a.cycling, unknown: a.unknown,
                           confidence: a.confidence.rawValue)
        try? handle?.write(contentsOf: Data((row + "\n").utf8))
        count += 1
    }

    func stop() {
        manager.stopActivityUpdates()
        queue.waitUntilAllOperationsAreFinished()
        try? handle?.synchronize()
        try? handle?.close()
        log("activity: stopped, \(count) updates")
    }
}
