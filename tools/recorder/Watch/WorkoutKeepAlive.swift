import Foundation
import HealthKit

/// Runs an HKWorkoutSession (traditional strength training) so the app stays alive
/// with the screen off for the whole recording. Every state change and error goes to
/// the diagnostic log. The session counts as started only once the system reports .running.
final class WorkoutKeepAlive: NSObject, HKWorkoutSessionDelegate {
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    /// Set before start(). Called from any thread.
    var log: (String) -> Void = { _ in }
    /// Short status for the watch: "starting", "running", "paused", "ended", "error: ...".
    var onStatus: (String) -> Void = { _ in }

    func start() async throws {
        log("workout: requesting Health authorization")
        try await healthStore.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
        let auth = healthStore.authorizationStatus(for: HKObjectType.workoutType())
        log("workout: authorization status for workouts = \(Self.name(of: auth))")

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor

        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        session.delegate = self
        self.session = session
        self.builder = builder
        log("workout: session created, state=\(Self.name(of: session.state))")

        let startDate = Date()
        session.startActivity(with: startDate)
        log("workout: startActivity called, state=\(Self.name(of: session.state))")
        try await builder.beginCollection(at: startDate)
        log("workout: builder beginCollection finished, state=\(Self.name(of: session.state))")

        // The state change to .running arrives through the delegate. If it does not, say so.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, let session = self.session, session.state != .running else { return }
            self.log("workout: NOT running 5 s after start, state=\(Self.name(of: session.state))")
            self.onStatus("error: not running (\(Self.name(of: session.state)))")
        }
    }

    func end() async {
        log("workout: ending session")
        session?.end()
        let endDate = Date()
        do {
            try await builder?.endCollection(at: endDate)
            _ = try await builder?.finishWorkout()
            log("workout: workout saved")
        } catch {
            log("workout: end/save error: \(error.localizedDescription)")
        }
        session = nil
        builder = nil
    }

    // MARK: HKWorkoutSessionDelegate

    func workoutSession(_ workoutSession: HKWorkoutSession,
                        didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState,
                        date: Date) {
        log("workout: state \(Self.name(of: fromState)) -> \(Self.name(of: toState))")
        switch toState {
        case .running: onStatus("running")
        case .paused: onStatus("error: paused by system")
        case .stopped, .ended: onStatus("ended")
        default: onStatus("starting")
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        log("workout: ERROR \(error.localizedDescription)")
        onStatus("error: \(error.localizedDescription)")
    }

    private static func name(of state: HKWorkoutSessionState) -> String {
        switch state {
        case .notStarted: return "notStarted"
        case .prepared: return "prepared"
        case .running: return "running"
        case .paused: return "paused"
        case .stopped: return "stopped"
        case .ended: return "ended"
        @unknown default: return "unknown(\(state.rawValue))"
        }
    }

    private static func name(of status: HKAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "notDetermined"
        case .sharingDenied: return "DENIED"
        case .sharingAuthorized: return "authorized"
        @unknown default: return "unknown(\(status.rawValue))"
        }
    }
}
