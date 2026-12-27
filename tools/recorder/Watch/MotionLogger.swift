import CoreMotion
import Foundation

/// Reads device motion and writes samples.csv rows. Uses CMBatchedSensorManager when the
/// watch supports it, otherwise CMMotionManager at 100 Hz. Values are stored exactly as
/// Core Motion gives them. A sample whose timestamp is not greater than the previous one
/// is dropped. Everything notable goes to diagnostics.log.
final class MotionLogger {
    static let batchedName = "CMBatchedSensorManager"
    static let classicName = "CMMotionManager"
    private static let classicRateHz = 100.0

    private let manager = CMMotionManager()
    private let batchedManager = CMBatchedSensorManager()
    private var usingBatched = false
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "recorder.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private let store: SessionStore
    private var log: DiagnosticLog { store.diagnostics }

    /// Called with a short status ("starting", "running", "error: ...") from any thread.
    var onStatus: ((String) -> Void)?

    // Motion queue only.
    private var lastTimestamp: Double?
    private var sampleCount = 0
    private var droppedCount = 0
    private var batchCount = 0
    private var runIntervals = 0  // intervals between samples that were at most 0.1 s apart
    private var runSeconds = 0.0
    private var lastHeartbeat = ProcessInfo.processInfo.systemUptime
    private let heartbeatEvery: TimeInterval = 30
    private let gapThreshold = 1.0

    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = .current
        return f
    }()

    init(store: SessionStore) {
        self.store = store
    }

    func start() {
        let batchedSupported = CMBatchedSensorManager.isDeviceMotionSupported
        if batchedSupported {
            usingBatched = true
            store.setMotionApi(Self.batchedName)
            log.log("motion: using \(Self.batchedName) (isDeviceMotionSupported=true); rate is chosen by the system")
            batchedManager.startDeviceMotionUpdates { [weak self] batch, error in
                guard let self else { return }
                if let error {
                    self.log.log("motion: batched error: \(error.localizedDescription)")
                    self.onStatus?("error: \(error.localizedDescription)")
                }
                guard let batch else { return }
                self.queue.addOperation {
                    self.batchCount += 1
                    if self.batchCount == 1 { self.log.log("motion: first batch, \(batch.count) samples") }
                    for m in batch { self.handle(m) }
                }
            }
        } else if manager.isDeviceMotionAvailable {
            store.setMotionApi(Self.classicName)
            log.log("motion: using \(Self.classicName) at \(Int(Self.classicRateHz)) Hz (batched isDeviceMotionSupported=false)")
            manager.deviceMotionUpdateInterval = 1.0 / Self.classicRateHz
            manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
                if let error { self?.log.log("motion: error: \(error.localizedDescription)") }
                guard let self, let m = motion else { return }
                self.handle(m)
            }
        } else {
            log.log("motion: no device motion available")
            onStatus?("error: no motion sensor")
            return
        }
        onStatus?("starting")

        // If nothing arrives, say so in the log and on the watch.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.queue.addOperation {
                guard let self, self.lastTimestamp == nil else { return }
                self.log.log("motion: no samples 5 s after start")
                self.onStatus?("error: no samples")
            }
        }
    }

    /// Stops updates, flushes samples.csv, then calls completion on the motion queue with the
    /// measured sample rate (nil if fewer than two samples arrived back to back).
    func stop(completion: @escaping (Double?) -> Void) {
        if usingBatched { batchedManager.stopDeviceMotionUpdates() }
        manager.stopDeviceMotionUpdates()
        queue.addOperation { [self] in
            store.flushSamples()
            let rate = runSeconds > 0 ? Double(runIntervals) / runSeconds : nil
            log.log("motion: stopped, samples=\(sampleCount) dropped=\(droppedCount) "
                + "measuredRateHz=\(rate.map { String(format: "%.1f", $0) } ?? "n/a")")
            completion(rate)
        }
    }

    // Motion queue only.
    private func handle(_ m: CMDeviceMotion) {
        let t = m.timestamp
        if let last = lastTimestamp {
            if t <= last {
                droppedCount += 1
                return
            }
            let gap = t - last
            if gap > gapThreshold {
                log.log(String(format: "motion: gap of %.1f s ending at sample time %.3f", gap, t))
            } else if gap <= 0.1 {
                runIntervals += 1
                runSeconds += gap
            }
        } else {
            store.setClockAnchor(ClockAnchor(coreMotionTimestamp: t, wallClock: isoFormatter.string(from: Date())))
            log.log("motion: first sample at sample time \(t)")
            onStatus?("running")
        }
        lastTimestamp = t
        sampleCount += 1

        let g = m.gravity
        let a = m.userAcceleration
        let r = m.rotationRate
        let q = m.attitude.quaternion
        store.appendSampleRow(SessionStore.row([t, g.x, g.y, g.z, a.x, a.y, a.z, r.x, r.y, r.z, q.x, q.y, q.z, q.w]))

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastHeartbeat >= heartbeatEvery {
            lastHeartbeat = now
            log.log("motion: heartbeat samples=\(sampleCount) batches=\(batchCount) lastSampleTime=\(t)")
        }
    }
}
