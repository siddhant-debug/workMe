import Combine
import CoreMotion
import Foundation
import WatchKit

@MainActor
final class RecorderModel: ObservableObject {
    enum Phase {
        case idle
        case recording
        case ending
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var workoutStatus = "-"
    @Published private(set) var motionStatus = "-"
    @Published private(set) var errorMessage: String?
    /// Set marks (decision 0010): times on the Core Motion clock (seconds since boot). An open set has no end.
    @Published private(set) var marks: [(start: Double, end: Double?)] = []

    var inSet: Bool { marks.last.map { $0.end == nil } ?? false }

    let sender = SessionSender()

    private var store: SessionStore?
    private var logger: MotionLogger?
    private var activity: ActivityLogger?
    private var headphones: HeadphoneLogger?
    private let keepAlive = WorkoutKeepAlive()
    private var startedAt: Date?
    private var timer: Timer?
    private var senderObserver: AnyCancellable?

    init() {
        // Forward sender changes so the UI refreshes.
        senderObserver = sender.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: session

    func startSession() {
        guard phase == .idle else { return }
        errorMessage = nil
        let header = makeHeader()
        let store: SessionStore
        let logger: MotionLogger
        do {
            store = try SessionStore(header: header)
            logger = MotionLogger(store: store)
        } catch {
            errorMessage = "Could not create session folder"
            return
        }
        self.store = store
        self.logger = logger
        activity = ActivityLogger(directory: store.directory, log: { store.diagnostics.log($0) })
        headphones = HeadphoneLogger(directory: store.directory, log: { store.diagnostics.log($0) })

        let diagnostics = store.diagnostics
        diagnostics.log("session: start \(header.sessionId) app=\(header.appVersion) "
            + "device=\(header.deviceModel) watchOS=\(header.watchOSVersion) "
            + "batchedSupported=\(header.batchedApiSupported)")

        workoutStatus = "starting"
        motionStatus = "starting"
        keepAlive.log = { diagnostics.log($0) }
        keepAlive.onStatus = { [weak self] status in
            Task { @MainActor in self?.workoutStatus = status }
        }
        logger.onStatus = { [weak self] status in
            Task { @MainActor in self?.motionStatus = status }
        }

        elapsed = 0
        marks = []
        phase = .recording

        Task {
            do {
                try await keepAlive.start()
            } catch {
                diagnostics.log("workout: start FAILED: \(error.localizedDescription)")
                workoutStatus = "error: \(error.localizedDescription)"
            }
            // Motion starts either way, so the diagnostic log shows what the sensor does without a workout.
            logger.start()
            self.activity?.start()
            self.headphones?.start()
        }
        startedAt = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(start)
            }
        }
    }

    /// A pinch (double tap) or the Set button: starts a set, or ends the open one. Only while recording.
    func toggleSet() {
        guard phase == .recording, let store else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if inSet {
            marks[marks.count - 1].end = now
            WKInterfaceDevice.current().play(.stop)
            store.diagnostics.log("set: end \(marks.count) at \(String(format: "%.3f", now))")
        } else {
            marks.append((start: now, end: nil))
            WKInterfaceDevice.current().play(.start)
            store.diagnostics.log("set: start \(marks.count) at \(String(format: "%.3f", now))")
        }
        store.writeSets(marks)
    }

    func endSession() {
        guard phase == .recording, let store, let logger else { return }
        phase = .ending
        if inSet { store.diagnostics.log("set: session ended with set \(marks.count) still open") }
        store.writeSets(marks)
        timer?.invalidate()
        timer = nil
        store.diagnostics.log("session: End session pressed")
        let sessionId = store.header.sessionId

        logger.stop { measuredRate in
            store.markComplete(measuredRateHz: measuredRate)
            Task { @MainActor in
                // Compress while the workout session still keeps the app alive.
                self.workoutStatus = "saving"
                self.motionStatus = "compressing"
                let activity = self.activity
                let headphones = self.headphones
                await Task.detached(priority: .userInitiated) {
                    activity?.stop()
                    headphones?.stop()
                    store.finishSamples()
                }.value
                self.activity = nil
                self.headphones = nil
                await self.keepAlive.end()
                store.diagnostics.log("session: finished")
                store.close(compress: false)
                self.store = nil
                self.logger = nil
                self.workoutStatus = "-"
                self.motionStatus = "-"
                self.phase = .idle
                self.sender.send(sessionId: sessionId)
            }
        }
    }

    // MARK: diagnostics

    /// Called by the UI when the app moves between active, inactive and background.
    func logScenePhase(_ phase: String) {
        store?.diagnostics.log("app: scene phase \(phase)")
    }

    /// Called by the UI when the display dims or wakes.
    func logLuminance(reduced: Bool) {
        store?.diagnostics.log("app: display \(reduced ? "dimmed (always-on)" : "bright")")
    }

    // MARK: header

    private func makeHeader() -> SessionHeader {
        let device = WKInterfaceDevice.current()
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let id = formatter.string(from: Date()) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return SessionHeader(
            sessionId: id,
            deviceModel: machine,
            watchOSVersion: device.systemVersion,
            wrist: device.wristLocation == .left ? "left" : "right",
            crownSide: device.crownOrientation == .left ? "left" : "right",
            batchedApiSupported: CMBatchedSensorManager.isDeviceMotionSupported,
            appVersion: "\(version) (\(build))",
            clockAnchor: nil,
            complete: false
        )
    }
}
