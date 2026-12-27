import Foundation

/// The activity.csv format: what the system thinks the wearer does. Timestamps are seconds since boot,
/// the same clock as samples.csv. Kept apart from ActivityLogger so it can be tested on the Mac.
enum ActivityFormat {
    static let columns = ["timestamp", "stationary", "walking", "running", "automotive", "cycling", "unknown", "confidence"]

    /// One CSV row. Flags are 0 or 1, confidence is 0 (low), 1 (medium) or 2 (high).
    static func row(timestamp: Double, stationary: Bool, walking: Bool, running: Bool,
                    automotive: Bool, cycling: Bool, unknown: Bool, confidence: Int) -> String {
        let flags = [stationary, walking, running, automotive, cycling, unknown].map { $0 ? "1" : "0" }
        return ([String(format: "%.6f", timestamp)] + flags + [String(confidence)]).joined(separator: ",")
    }
}
