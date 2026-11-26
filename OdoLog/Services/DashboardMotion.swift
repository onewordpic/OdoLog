import CoreMotion
import Foundation
import Observation
import simd

/// Longitudinal and lateral acceleration in the car's frame from the phone's motion
/// sensors, for a phone mounted upright (portrait) on a vertical vent facing the driver.
///
/// Gravity tells us which way is up, so tilt in the mount doesn't matter. "Forward" is the
/// direction out of the back of the phone, levelled to the horizon. Zero captures any
/// leftover sensor offset while the car is stopped.
@Observable
final class DashboardMotion {
    /// Positive = accelerating, negative = braking (in g).
    private(set) var longitudinal: Double = 0
    /// Positive = turning right, negative = turning left (centripetal acceleration, in g).
    private(set) var lateral: Double = 0
    private(set) var peakAccel: Double = 0
    private(set) var peakBrake: Double = 0
    private(set) var peakLateral: Double = 0
    private(set) var isAvailable = CMMotionManager().isDeviceMotionAvailable

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var bias = (lon: 0.0, lat: 0.0)
    @ObservationIgnored private var zeroing: (lon: Double, lat: Double, n: Int)?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.ingest(motion)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    /// Average a second of readings while stopped and treat that as zero.
    func zero() {
        zeroing = (0, 0, 0)
        peakAccel = 0
        peakBrake = 0
        peakLateral = 0
    }

    private func ingest(_ m: CMDeviceMotion) {
        let g = SIMD3(m.gravity.x, m.gravity.y, m.gravity.z)
        let a = SIMD3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z)
        let up = -normalize(g)
        // Out of the back of the phone (towards the windscreen), levelled.
        let back = SIMD3(0.0, 0.0, -1.0)
        var forward = back - dot(back, up) * up
        guard length(forward) > 0.2 else { return } // phone lying flat; axes undefined
        forward = normalize(forward)
        let right = normalize(cross(forward, up))
        // userAcceleration is the phone's (and so the car's) own acceleration, gravity removed.
        let rawLon = dot(a, forward)
        let rawLat = dot(a, right)

        if var z = zeroing {
            z.lon += rawLon; z.lat += rawLat; z.n += 1
            if z.n >= 30 {
                bias = (z.lon / Double(z.n), z.lat / Double(z.n))
                zeroing = nil
            } else {
                zeroing = z
            }
            return
        }

        // Light smoothing so the dot doesn't jitter with road texture.
        let k = 0.18
        longitudinal += k * ((rawLon - bias.lon) - longitudinal)
        lateral += k * ((rawLat - bias.lat) - lateral)
        peakAccel = max(peakAccel, longitudinal)
        peakBrake = min(peakBrake, longitudinal)
        peakLateral = max(peakLateral, abs(lateral))
    }
}
