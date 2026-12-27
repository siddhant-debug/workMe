public struct Sample: Equatable, Sendable {
    /// Seconds since the device booted (Core Motion timestamp).
    public let timestamp: Double

    /// Gravity vector, in g. Its size is about 1. It is not a unit direction.
    public let gravityX: Double
    public let gravityY: Double
    public let gravityZ: Double

    /// Acceleration from the user's movement, gravity removed, in g.
    public let userAccelerationX: Double
    public let userAccelerationY: Double
    public let userAccelerationZ: Double

    /// Rotation speed, in radians per second.
    public let rotationRateX: Double
    public let rotationRateY: Double
    public let rotationRateZ: Double

    /// Orientation as a quaternion, order x, y, z, w (matches CMQuaternion). Unitless.
    public let attitudeX: Double
    public let attitudeY: Double
    public let attitudeZ: Double
    public let attitudeW: Double

    public init(
        timestamp: Double,
        gravityX: Double, gravityY: Double, gravityZ: Double,
        userAccelerationX: Double, userAccelerationY: Double, userAccelerationZ: Double,
        rotationRateX: Double, rotationRateY: Double, rotationRateZ: Double,
        attitudeX: Double, attitudeY: Double, attitudeZ: Double, attitudeW: Double
    ) {
        self.timestamp = timestamp
        self.gravityX = gravityX
        self.gravityY = gravityY
        self.gravityZ = gravityZ
        self.userAccelerationX = userAccelerationX
        self.userAccelerationY = userAccelerationY
        self.userAccelerationZ = userAccelerationZ
        self.rotationRateX = rotationRateX
        self.rotationRateY = rotationRateY
        self.rotationRateZ = rotationRateZ
        self.attitudeX = attitudeX
        self.attitudeY = attitudeY
        self.attitudeZ = attitudeZ
        self.attitudeW = attitudeW
    }
}
