import XCTest
import WorkoutCore

final class SampleTests: XCTestCase {
    /// Base values 1 to 14, in initializer order.
    private let base: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]

    private func make(_ v: [Double]) -> Sample {
        Sample(
            timestamp: v[0],
            gravityX: v[1], gravityY: v[2], gravityZ: v[3],
            userAccelerationX: v[4], userAccelerationY: v[5], userAccelerationZ: v[6],
            rotationRateX: v[7], rotationRateY: v[8], rotationRateZ: v[9],
            attitudeX: v[10], attitudeY: v[11], attitudeZ: v[12], attitudeW: v[13]
        )
    }

    private func values(_ s: Sample) -> [Double] {
        [
            s.timestamp,
            s.gravityX, s.gravityY, s.gravityZ,
            s.userAccelerationX, s.userAccelerationY, s.userAccelerationZ,
            s.rotationRateX, s.rotationRateY, s.rotationRateZ,
            s.attitudeX, s.attitudeY, s.attitudeZ, s.attitudeW
        ]
    }

    // 1. Round-trip.
    func testRoundTripKeepsAll14Values() {
        let s = make(base)
        XCTAssertEqual(s.timestamp, 1)
        XCTAssertEqual(s.gravityX, 2)
        XCTAssertEqual(s.gravityY, 3)
        XCTAssertEqual(s.gravityZ, 4)
        XCTAssertEqual(s.userAccelerationX, 5)
        XCTAssertEqual(s.userAccelerationY, 6)
        XCTAssertEqual(s.userAccelerationZ, 7)
        XCTAssertEqual(s.rotationRateX, 8)
        XCTAssertEqual(s.rotationRateY, 9)
        XCTAssertEqual(s.rotationRateZ, 10)
        XCTAssertEqual(s.attitudeX, 11)
        XCTAssertEqual(s.attitudeY, 12)
        XCTAssertEqual(s.attitudeZ, 13)
        XCTAssertEqual(s.attitudeW, 14)
    }

    // 2. Identical samples are equal.
    func testIdenticalSamplesAreEqual() {
        XCTAssertEqual(make(base), make(base))
    }

    // 3. Any single difference means not equal, for each of the 14 fields.
    func testAnySingleDifferenceMeansNotEqual() {
        for index in base.indices {
            var changed = base
            changed[index] = 99
            XCTAssertNotEqual(make(base), make(changed), "field at index \(index)")
        }
    }

    // 4. NaN is stored as NaN.
    func testNaNIsStoredAsNaN() {
        var v = base
        v[1] = .nan
        let s = make(v)
        XCTAssertTrue(s.gravityX.isNaN)
        XCTAssertEqual(Array(values(s).dropFirst(2)), Array(v.dropFirst(2)))
        XCTAssertEqual(s.timestamp, 1)
    }

    // 5. A Sample with NaN does not equal itself or a separately built copy.
    func testSampleWithNaNIsNotEqualToItselfOrACopy() {
        var v = base
        v[1] = .nan
        let s = make(v)
        let copy = make(v)
        XCTAssertFalse(s == s)
        XCTAssertFalse(s == copy)
    }

    // 6. +0.0 equals -0.0, and the sign is kept.
    func testPositiveAndNegativeZeroAreEqualAndSignIsKept() {
        var plus = base
        plus[2] = 0.0
        var minus = base
        minus[2] = -0.0
        let a = make(plus)
        let b = make(minus)
        XCTAssertEqual(a, b)
        XCTAssertEqual(b.gravityY.sign, .minus)
    }

    // 7. Infinity is stored as given.
    func testInfinityIsStoredAsGiven() {
        var v = base
        v[3] = .infinity
        let s = make(v)
        XCTAssertEqual(s.gravityZ, .infinity)
        XCTAssertEqual(Array(values(s).prefix(3)), Array(v.prefix(3)))
        XCTAssertEqual(Array(values(s).dropFirst(4)), Array(v.dropFirst(4)))
    }
}
