import CoreMotion
import Foundation

/// Records AirPods head motion to headphones.csv (decision 0011). No UI, never blocks the session.
/// The file is created with its header at once, so it is always sent: if no supported AirPods are available
/// or connected, it holds only the header and the reason goes to diagnostics.log.
/// `timestamp` is the Core Motion timestamp (seconds since boot, the property MotionLogger writes to samples.csv);
/// `uptime` is systemUptime when the update arrived, so the Mac can measure the delay between the two.
final class HeadphoneLogger: NSObject, CMHeadphoneMotionManagerDelegate {
    private let manager = CMHeadphoneMotionManager()
    private let queue = OperationQueue()
    private let handle: FileHandle?
    private let log: (String) -> Void
    private var count = 0
    private var started = false

    init(directory: URL, log: @escaping (String) -> Void) {
        self.log = log
        queue.maxConcurrentOperationCount = 1
        let url = directory.appendingPathComponent(RecorderKeys.headphonesFile)
        let header = (HeadphoneFormat.columns.joined(separator: ",") + "\n").data(using: .utf8)
        FileManager.default.createFile(atPath: url.path, contents: header)
        handle = try? FileHandle(forWritingTo: url)
        try? handle?.seekToEnd()
        super.init()
        manager.delegate = self
    }

    func start() {
        guard manager.isDeviceMotionAvailable else {
            log("headphones: not available on this watch (headphones.csv has only its header)")
            return
        }
        log("headphones: starting, authorization \(CMHeadphoneMotionManager.authorizationStatus().rawValue)")
        started = true
        // Updates start now. Core Motion delivers once supported AirPods are connected, also when that happens later.
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                self.log("headphones: error \(error.localizedDescription)")
                return
            }
            guard let motion else { return }
            self.write(motion, arrivedAt: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func write(_ m: CMDeviceMotion, arrivedAt uptime: Double) {
        let q = m.attitude.quaternion
        let values: [Double] = [
            m.gravity.x, m.gravity.y, m.gravity.z,
            m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z,
            m.rotationRate.x, m.rotationRate.y, m.rotationRate.z,
            q.x, q.y, q.z, q.w,
        ]
        let row = HeadphoneFormat.row(timestamp: m.timestamp, uptime: uptime, motion: values,
                                      location: HeadphoneFormat.location(rawValue: m.sensorLocation.rawValue))
        guard !row.isEmpty else { return }
        if count == 0 { log("headphones: first update at uptime \(String(format: "%.3f", uptime))") }
        try? handle?.write(contentsOf: Data((row + "\n").utf8))
        count += 1
    }

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        log("headphones: connected")
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        log("headphones: disconnected")
    }

    func stop() {
        if started { manager.stopDeviceMotionUpdates() }
        queue.waitUntilAllOperationsAreFinished()
        try? handle?.synchronize()
        try? handle?.close()
        log("headphones: stopped, \(count) updates")
    }
}
