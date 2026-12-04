import Foundation
import MapKit

struct RouteStep {
    let maneuver: Maneuver
    let instruction: String
    let street: String
    /// Metres along the route where this maneuver happens.
    let at: Double
}

/// Follows the car along an MKRoute: snaps each GPS fix onto the route line and works out the
/// next maneuver, distance to it, and how far off the route the car is.
struct RouteTracker {
    struct Result {
        let snapshot: NavSnapshot
        let offRouteDistance: Double
    }

    let coords: [CLLocationCoordinate2D]
    let cumulative: [Double]
    let totalDistance: Double
    let expectedTravelTime: TimeInterval
    let steps: [RouteStep]
    private(set) var lastSegment = 0
    private(set) var progress: Double = 0

    init(route: MKRoute, destinationName: String) {
        var pts: [CLLocationCoordinate2D] = []
        for c in Self.coordinates(of: route.polyline) {
            if let last = pts.last, Self.meters(last, c) < 0.5 { continue }
            pts.append(c)
        }
        var cum: [Double] = [0]
        for i in 1..<max(pts.count, 1) { cum.append(cum[i - 1] + Self.meters(pts[i - 1], pts[i])) }
        coords = pts
        cumulative = cum
        totalDistance = cum.last ?? 0
        expectedTravelTime = route.expectedTravelTime

        let stepSum = route.steps.reduce(0) { $0 + $1.distance }
        let scale = stepSum > 0 ? totalDistance / stepSum : 1
        var acc = 0.0
        var out: [RouteStep] = []
        for (i, step) in route.steps.enumerated() {
            // A step's polyline is the road leading up to its instruction: the maneuver happens at
            // the END of the step (e.g. 638 m of MG Road, then "Turn right at MG Circle").
            acc += step.distance
            let at = acc * scale
            let text = step.instructions
            let angle = i + 1 < route.steps.count
                ? Self.turnAngle(prev: step.polyline, next: route.steps[i + 1].polyline) : nil
            var m = i == 0 ? Maneuver.depart : ManeuverParser.maneuver(for: text, turnAngle: angle)
            if i > 0 && text.isEmpty { m = .straight }
            let street = m == .arrive ? destinationName : ManeuverParser.street(from: text)
            out.append(RouteStep(maneuver: m, instruction: text.isEmpty ? "Start" : text, street: street,
                                 at: m == .arrive ? totalDistance : at))
        }
        if out.last?.maneuver != .arrive {
            out.append(RouteStep(maneuver: .arrive, instruction: "Arrive at \(destinationName)",
                                 street: destinationName, at: totalDistance))
        }
        steps = out
    }

    mutating func update(with location: CLLocation) -> Result {
        guard coords.count >= 2 else {
            return Result(snapshot: snapshot(at: 0), offRouteDistance: 0)
        }
        let p = location.coordinate
        func search(_ range: ClosedRange<Int>) -> (seg: Int, t: Double, dist: Double) {
            var best = (seg: range.lowerBound, t: 0.0, dist: Double.greatestFiniteMagnitude)
            for j in range {
                let r = Self.project(p, coords[j], coords[j + 1])
                if r.dist < best.dist { best = (j, r.t, r.dist) }
            }
            return best
        }
        let lastSeg = coords.count - 2
        let lo = max(0, lastSegment - 3), hi = min(lastSeg, lastSegment + 300)
        var best = search(lo...hi)
        if best.dist > 75 {
            let global = search(0...lastSeg)
            if global.dist < best.dist { best = global }
        }
        lastSegment = best.seg
        progress = cumulative[best.seg] + best.t * (cumulative[best.seg + 1] - cumulative[best.seg])
        return Result(snapshot: snapshot(at: progress), offRouteDistance: best.dist)
    }

    func snapshot(at progress: Double) -> NavSnapshot {
        let idx = steps.firstIndex(where: { $0.at > progress + 8 }) ?? steps.count - 1
        let next = steps[idx]
        let remaining = max(0, totalDistance - progress)
        return NavSnapshot(
            maneuver: next.maneuver,
            distanceToManeuver: max(0, next.at - progress),
            street: next.street,
            instruction: next.instruction,
            remainingDistance: remaining,
            remainingTime: totalDistance > 0 ? expectedTravelTime * remaining / totalDistance : 0,
            stepIndex: idx)
    }

    /// Position and heading at a distance along the route (used by the drive simulator).
    func coordinate(atDistance d: Double) -> (CLLocationCoordinate2D, CLLocationDirection) {
        guard coords.count >= 2 else { return (coords.first ?? kCLLocationCoordinate2DInvalid, 0) }
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= d { lo = mid } else { hi = mid }
        }
        let a = coords[lo], b = coords[hi]
        let len = cumulative[hi] - cumulative[lo]
        let t = len > 0 ? min(1, max(0, (d - cumulative[lo]) / len)) : 0
        let c = CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                       longitude: a.longitude + (b.longitude - a.longitude) * t)
        var course = Self.bearing(a, b)
        if course < 0 { course += 360 }
        return (c, course)
    }

    // MARK: - Geometry

    static func coordinates(of polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        var pts = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
        polyline.getCoordinates(&pts, range: NSRange(location: 0, length: polyline.pointCount))
        return pts
    }

    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Closest point on segment a-b to p, in a local flat projection around p.
    static func project(_ p: CLLocationCoordinate2D, _ a: CLLocationCoordinate2D,
                        _ b: CLLocationCoordinate2D) -> (t: Double, dist: Double) {
        let k = cos(p.latitude * .pi / 180) * 111_320
        let ax = (a.longitude - p.longitude) * k, ay = (a.latitude - p.latitude) * 110_540
        let bx = (b.longitude - p.longitude) * k, by = (b.latitude - p.latitude) * 110_540
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 > 0 ? min(1, max(0, -(ax * dx + ay * dy) / len2)) : 0
        let cx = ax + t * dx, cy = ay + t * dy
        return (t, (cx * cx + cy * cy).squareRoot())
    }

    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return atan2(y, x) * 180 / .pi
    }

    /// Signed angle between the end of one step and the start of the next (positive = right).
    static func turnAngle(prev: MKPolyline, next: MKPolyline) -> Double? {
        let a = coordinates(of: prev), b = coordinates(of: next)
        guard a.count >= 2, b.count >= 2, let end = a.last, let start = b.first else { return nil }
        // Look ~20 m back / ahead so tiny kinks at the junction don't dominate.
        var back = a[a.count - 2]
        for c in a.reversed() where meters(c, end) >= 20 { back = c; break }
        var ahead = b[1]
        for c in b where meters(start, c) >= 20 { ahead = c; break }
        var d = bearing(start, ahead) - bearing(back, end)
        while d > 180 { d -= 360 }
        while d < -180 { d += 360 }
        return d
    }
}
