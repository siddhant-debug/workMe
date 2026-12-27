import Foundation

/// The headphones.csv format (decision 0011): AirPods head motion recorded on the watch.
/// `timestamp` is the Core Motion timestamp (seconds since boot, the property samples.csv uses too);
/// `uptime` is the watch's systemUptime when the row arrived, so the Mac can measure the delay.
/// The motion columns are the samples.csv columns after `timestamp`, same names and order.
/// Kept apart from HeadphoneLogger so it can be tested on the Mac.
enum HeadphoneFormat {
    static let motionColumns = [
        "gravityX", "gravityY", "gravityZ",
        "userAccelerationX", "userAccelerationY", "userAccelerationZ",
        "rotationRateX", "rotationRateY", "rotationRateZ",
        "attitudeX", "attitudeY", "attitudeZ", "attitudeW",
    ]
    static let columns = ["timestamp", "uptime"] + motionColumns + ["location"]

    /// One CSV row, 6 decimals. `motion` must hold the 13 motion values in `motionColumns` order;
    /// anything else gives an empty string (never a guessed row).
    static func row(timestamp: Double, uptime: Double, motion: [Double], location: String) -> String {
        guard motion.count == motionColumns.count else { return "" }
        let numbers = ([timestamp, uptime] + motion).map { String(format: "%.6f", $0) }
        return (numbers + [location]).joined(separator: ",")
    }

    /// Which bud the update came from: CMDeviceMotion.SensorLocation raw value 1 = left, 2 = right, otherwise default.
    static func location(rawValue: Int) -> String {
        switch rawValue {
        case 1: return "left"
        case 2: return "right"
        default: return "default"
        }
    }
}
