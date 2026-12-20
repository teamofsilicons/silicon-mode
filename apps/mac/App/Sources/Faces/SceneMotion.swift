import Foundation
import simd

/// Elastic discs on the unwarped video raster. The tube shader bends the walls and
/// everything between them together. Positions and velocities use scene units and seconds.
struct PuckTable {
    typealias Point = SIMD2<Double>

    struct Puck {
        let slot: Int
        var center: Point
        var velocity: Point
        var impact = Point.zero
        var age = 30.0
    }

    private(set) var pucks: [Puck] = []
    private(set) var radius = 0.0
    private(set) var limit = Point.zero
    static let inset = 22.0

    /// A session keeps its own momentum, even when a question arrives or a neighbor finishes.
    /// Layout changes only need to separate pucks when the screen shrinks or a puck grows.
    mutating func layout(slots: [Int], size: Point, radius: Double) {
        let edge = size * 0.5 - (radius + Self.inset)
        if edge == limit && radius == self.radius && pucks.lazy.map(\.slot).elementsEqual(slots) { return }
        let start = [Point(-0.27,-0.23), Point(0.27,-0.18), Point(0.05,0.30),
                     Point(0.29,0.25), Point(-0.32,0.17), Point(-0.008,-0.30)]
        let velocity = [Point(194,126), Point(-173,123), Point(109,-172),
                        Point(-122,-174), Point(152,133), Point(-111,161)]
        var next: [Puck] = []
        for slot in slots {
            var puck = Puck(slot: slot, center: start[slot] * size, velocity: velocity[slot])
            if let old = pucks.first(where: { $0.slot == slot }) {
                puck = old
                if limit != edge {
                    puck.center *= edge / limit
                    puck.age = 30
                }
            }
            func clear(_ p: Point) -> Bool {
                next.allSatisfy { simd_distance_squared(p, $0.center) >= 4 * radius * radius }
            }
            if !clear(puck.center) {
                // Add a session in free space without shoving existing sessions out of its way.
                var nearest = Double.infinity
                let desired = puck.center
                for x in -10...10 {
                    for y in -8...8 {
                        let candidate = Point(Double(x)/10, Double(y)/8) * edge
                        let distance = simd_distance_squared(candidate, desired)
                        if distance < nearest && clear(candidate) {
                            nearest = distance
                            puck.center = candidate
                        }
                    }
                }
                puck.age = 30
            }
            next.append(puck)
        }
        self.radius = radius
        limit = edge
        pucks = next
    }

    private enum Impact {
        case wall(Int, Int)
        case pair(Int, Int)
    }

    mutating func advance(_ seconds: Double) {
        var remaining = seconds
        // Resolve the earliest impact before looking for another. Zero-time events handle a
        // corner or simultaneous contacts. The cap guards degenerate contact configurations.
        for _ in 0..<128 {
            guard remaining > 0 else { break }
            var next = remaining
            var impact: Impact?
            for i in pucks.indices {
                let a = pucks[i]
                for axis in 0..<2 where abs(a.velocity[axis]) > 1e-10 {
                    let wall = copysign(limit[axis], a.velocity[axis])
                    let t = max(0, (wall - a.center[axis]) / a.velocity[axis])
                    if t <= next { next = t; impact = .wall(i, axis) }
                }
                for j in (i+1)..<pucks.count {
                    let d = pucks[j].center - a.center
                    let v = pucks[j].velocity - a.velocity
                    let closing = -dot(d, v)
                    guard closing > 1e-8 else { continue }
                    // Solve |d + v*t|² = diameter² with the numerically stable smaller root.
                    let gap = max(0, dot(d,d) - 4 * radius * radius)
                    let disc = closing * closing - dot(v,v) * gap
                    guard disc > 1e-12 else { continue }
                    let t = gap / (closing + sqrt(disc))
                    if t <= next { next = t; impact = .pair(i,j) }
                }
            }
            for i in pucks.indices {
                pucks[i].center += pucks[i].velocity * next
                pucks[i].age += next
            }
            remaining -= next
            switch impact {
            case .none: return
            case let .wall(i, axis):
                let sign = copysign(1.0, pucks[i].velocity[axis])
                pucks[i].center[axis] = sign * limit[axis]
                pucks[i].velocity[axis].negate()
                pucks[i].impact = pucks[i].center
                pucks[i].impact[axis] += sign * radius
                pucks[i].age = 0
            case let .pair(i, j):
                let axis = normalize(pucks[j].center - pucks[i].center)
                // Equal masses exchange only their normal components. No tangential friction.
                let impulse = dot(pucks[i].velocity - pucks[j].velocity, axis) * axis
                pucks[i].velocity -= impulse
                pucks[j].velocity += impulse
                let point = (pucks[i].center + pucks[j].center) * 0.5
                pucks[i].impact = point
                pucks[j].impact = point
                pucks[i].age = 0
                pucks[j].age = 0
            }
        }
    }
}

/// A light puck follows a moving anchor on a damped spring. It can't change its parent's momentum.
struct PuckTether {
    let id: String
    var center = SIMD2<Double>.zero
    private var velocity = SIMD2<Double>.zero
    private var placed = false

    init(id: String) { self.id = id }

    mutating func advance(_ dt: Double, parent: PuckTable.Puck, radius: Double,
                          limit: PuckTable.Point, angle: Double) {
        let axis = PuckTable.Point(cos(angle), sin(angle))
        let anchor = parent.center + axis * (2.4 * radius)
        let bound = limit + radius * 0.6
        if !placed || simd_distance(center, parent.center) > 4 * radius {
            center = anchor
            velocity = parent.velocity
            placed = true
        }
        velocity += ((anchor - center) * 75 - velocity * 10) * dt
        center += velocity * dt
        for i in 0..<2 where abs(center[i]) > bound[i] {
            center[i] = copysign(bound[i], center[i])
            velocity[i] *= -0.65
        }
        let gap = center - parent.center
        if simd_length(gap) < radius * 1.58 {
            let outward = simd_length(gap) > 0.001 ? normalize(gap) : axis
            center = simd_clamp(parent.center + outward * (radius * 1.58), -bound, bound)
            velocity -= min(0, dot(velocity - parent.velocity, outward)) * outward
        }
    }
}

/// Orthographic projection of a Kepler ellipse. The planet is at a focus, so the
/// orbit's center is offset by a·e. The path renderer consumes the same four parameters.
struct SatelliteOrbit {
    let projection: SIMD4<Float>  // semimajor, projected semiminor, node angle, eccentricity
    let anomaly: Float
    let position: SIMD2<Float>
    let depth: Float
    let radius: Float

    static func scale(size: SIMD2<Float>, tilt: Float) -> Float {
        // Fit the complete system, including the satellites on the closest approach.
        let y = hypot(sin(0.22), cos(0.22) * cos(tilt))
        return min(740, size.x * 0.408, size.y * 0.374 / (y + 0.021))
    }

    init(slot: Int, scale: Float, tilt: Float, time: Double) {
        let axis: Double = [1, 0.796, 0.603, 0.896, 0.698, 0.508][slot]
        let e: Double = [0.074, 0.048, 0.081, 0.04, 0.061, 0.046][slot]
        let node: Float = [-0.22, 0.175, -0.51, 0.002, -0.088, 0.365][slot]
        let inclination = min(1.46, tilt * [1, 1.06, 0.94, 0.97, 1.10, 0.90][slot])
        let a = scale * Float(axis)
        let b = a * Float(sqrt(1 - e*e))
        let phase: Double = [-0.51, 2.16, 4.17, 0.81, 3.03, 5.61][slot]
        let mean = (phase + time * 0.15 / pow(axis, 1.5)).truncatingRemainder(dividingBy: .pi * 2)
        var u = mean
        for _ in 0..<4 { u -= (u - e*sin(u) - mean) / (1 - e*cos(u)) }
        anomaly = Float(u)
        projection = SIMD4(a, b*cos(inclination), node, Float(e))
        let x = a * (cos(anomaly) - Float(e))
        let y = projection.y * sin(anomaly)
        position = SIMD2(cos(node)*x - sin(node)*y, sin(node)*x + cos(node)*y)
        depth = b * sin(inclination) * sin(anomaly)
        radius = [40, 34, 30, 33, 29, 27][slot] * min(1, scale/530)
    }
}
