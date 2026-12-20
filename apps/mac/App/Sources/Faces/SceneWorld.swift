import Foundation
import simd
import SiliconModeKit

// Layout mirrors SceneTypes.h. Coordinates are centered, y down, 1000 units high in landscape.
private typealias Pair = SIMD2<Float>
private typealias Four = SIMD4<Float>

struct SceneFrame {
    var display = SIMD4<Float>()   // logical width, height, pixel width, height
    var stats = SIMD4<Float>()     // seconds, visible count, active count, local clock in minutes
    var flags = SIMD4<Float>()     // titles, optional scenery, trails, phone/preview
    var style = SIMD4<Float>()     // width of room/window, tilt, material, secondary option
    var light = SIMD4<Float>()     // animation time, phosphor age, reduced motion, reserved
}

struct SceneQuad {
    var rect = SIMD4<Float>()       // center and half-extents
    var tag = SIMD4<Float>()        // layer, agent index, state, stable variant
    var motion = SIMD4<Float>()     // phase, time since event, time since transition, intensity
    var tint = SIMD4<Float>()
    var detail = SIMD4<Float>()
    var marker = SIMD4<Float>()
}

final class SceneWorld {
    private struct Player {
        let id: String
        let variant: Int
        var state: AgentState
        var lastEvent: String?
        var changed: Double = -30
        var event: Double = -30
        var phase: Double = 0
        var running: Float
        var point = Pair.zero
        var hasPosition = false
        var direction: Float = 0
        var bend: Float = 0
        var childCount = 0
        var tethers: [PuckTether] = []
        var stateCode: Float {
            switch state {
            case .working, .connected: 0
            case .idle, .needsYou: 1
            case .finished: 2
            case .error: 3
            }
        }
    }

    private let kind: SceneKind
    private var players: [Player] = []
    private var inputs = FaceContext.sample
    private var previous: Double?
    private var size = Pair.zero
    private var angle = 0.0
    private var table = PuckTable()
    private var slots: [Int] = []
    private var speed = 1.0
    private var eventCounts = [Float]()
    private var puckSize: Double = 1

    private static let palette: [Four] = [
        Four(1, 0.39, 0.18, 1), Four(0.27, 0.84, 1, 1), Four(1, 0.77, 0.24, 1),
        Four(0.73, 0.56, 1, 1), Four(0.22, 0.96, 0.67, 1), Four(1, 0.41, 0.66, 1)
    ]

    init(_ kind: SceneKind) { self.kind = kind }

    /// UI sorting prioritizes fresh events. Keep seats, trajectories and colors attached to the
    /// session ID instead of remapping them whenever the agent list changes order.
    func reconcile(_ ctx: FaceContext) -> [AgentSession] {
        inputs = ctx.withoutQuestions
        speed = min(3, max(0.25, ctx.number("speed", 1)))
        puckSize = ["small": 0.8, "large": 1.24][ctx.string("size")] ?? 1
        let now = previous ?? 0
        let visible = inputs.sessions.count > 6 ? FaceA.visibleSessions(inputs.sessions, max: 6) : inputs.sessions
        let byID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        players.removeAll { byID[$0.id] == nil }
        for s in visible where !players.contains(where: { $0.id == s.id }) {
            let variant = (0..<6).first { v in !players.contains { $0.variant == v } } ?? 0
            players.append(Player(id: s.id, variant: variant, state: s.state, lastEvent: s.recentEvents.last?.id,
                                  changed: s.state == .finished ? -4 : -30, event: s.state == .working ? now : -30,
                                  running: s.state.animatesOnFace ? 1 : 0))
        }
        for i in players.indices {
            guard let s = byID[players[i].id] else { continue }
            let children = s.subagentIDs ?? []
            players[i].childCount = children.count
            if kind == .bounce {
                // Four companions per parent keep all six families inside Metal's 4 KB inline buffer.
                let old = players[i].tethers
                players[i].tethers = children.prefix(4).map { id in old.first { $0.id == id } ?? PuckTether(id: id) }
            }
            if players[i].state != s.state {
                players[i].changed = now
                players[i].state = s.state
            }
            if players[i].lastEvent != s.recentEvents.last?.id {
                players[i].lastEvent = s.recentEvents.last?.id
                players[i].event = now
            }
        }
        if kind == .bounce { slots = players.map(\.variant) }
        let ordered = players.compactMap { byID[$0.id] }
        eventCounts = ordered.map { Float(min(4, $0.recentEvents.count)) }
        return ordered
    }

    private func initializeSwimmers() {
        let spawn: [Pair] = [Pair(-0.245,-0.196), Pair(0.193,-0.159), Pair(-0.04,0.19),
                             Pair(0.25,0.212), Pair(-0.304,0.144), Pair(-0.005,-0.08)]
        for i in players.indices where !players[i].hasPosition {
            let v = players[i].variant
            players[i].hasPosition = true
            players[i].point = spawn[v] * size
            players[i].direction = [0.68, 2.2, -0.28, -2.05, -1.46, 1.68][v]
            if players.count == 1 { players[i].point = Pair(-135,-65) }
            if players.count == 2 { players[i].point.y = (i == 0 ? -130 : 130) }
        }
    }

    private func tick(_ seconds: Double) {
        let dt = Float(seconds * speed)
        for i in players.indices {
            let target: Float = players[i].state.animatesOnFace ? 1 : 0
            players[i].running += (target - players[i].running) * (1 - exp(-Float(seconds)*3))
            players[i].phase += seconds * speed * Double(0.16 + 0.84 * players[i].running)
        }
        angle += seconds * speed
        if kind == .koi { swim(dt) }
    }

    private func swim(_ dt: Float) {
        // A fish steers with its head. Bound its yaw rate and use the turn to flex the spine.
        let bound = size * Pair(0.34, 0.31)
        for i in players.indices {
            var a = players[i]
            let p = a.point
            let v = Float(a.variant)
            let u = Float(a.phase)
            let heading = Pair(cos(a.direction), sin(a.direction))
            var steer = heading
            let ahead = (p + heading * 135) / bound
            steer -= simd_sign(ahead) * simd_max(abs(ahead) - 0.71, .zero) * 5
            for j in players.indices where j != i {
                let gap = p + heading * 100 - players[j].point
                let distance = max(1, simd_length(gap))
                steer += gap / distance * max(0, 1 - distance / 310) * 2.65
            }
            let desired = atan2(steer.y, steer.x) + 0.33 * sin(u * 0.68 + v * 3.77)
            let turn = atan2(sin(desired - a.direction), cos(desired - a.direction))
            let angular = max(-0.92, min(0.92, turn * 1.5))
            a.bend += (angular - a.bend) * min(1, dt * 3)
            let effort: Float = 0.14 + a.running * 0.86
            a.direction += angular * dt * max(0.35, effort)
            let glide = 59 + 9 * cos(u * 2.74) + 8 * sin(u * 0.98 + v)
            a.point += Pair(cos(a.direction), sin(a.direction)) * (glide * effort * dt)
            a.point = simd_clamp(a.point, -bound, bound)
            players[i] = a
        }
    }

    private func bounce(_ seconds: Double) {
        table.layout(slots: slots, size: SIMD2<Double>(size), radius: 62 * puckSize)
        guard players.contains(where: { !$0.tethers.isEmpty }) else { table.advance(seconds); return }
        let steps = max(1, Int(ceil(seconds * 90)))
        let dt = seconds / Double(steps)
        for _ in 0..<steps {
            table.advance(dt)
            for i in players.indices where !players[i].tethers.isEmpty {
                let puck = table.pucks[i]
                // Fan out behind the parent, turning into the playfield near a wall.
                let direction = -puck.center / table.limit - 0.42 * puck.velocity / max(1, simd_length(puck.velocity))
                let middle = atan2(direction.y, direction.x)
                let half = Double(players[i].tethers.count - 1) * 0.5
                for j in players[i].tethers.indices {
                    players[i].tethers[j].advance(dt, parent: puck, radius: table.radius, limit: table.limit,
                                                  angle: middle + (Double(j) - half) * 0.7)
                }
            }
        }
    }

    func frame(width: Int, height: Int, time: Double, date: Date, reduced: Bool, quads: inout [SceneQuad]) -> SceneFrame {
        let pixels = Pair(Float(width), Float(height))
        let next = pixels / max(0.001, min(pixels.y / 1000, pixels.x / 1260))
        if kind == .koi && size != next && size.x > 0 {
            for i in players.indices {
                players[i].point *= next / size
            }
        }
        size = next
        if kind == .koi { initializeSwimmers() }
        let delta = max(0, time - (previous ?? 0))
        // Steering needs small steps. Elastic collisions solve for time of impact directly.
        let span = min(delta, 11.25 / speed)
        let steps = kind == .koi ? max(1, Int((span * speed * 80).rounded(.up))) : 1
        for _ in 0..<steps { tick(span / Double(steps)) }
        if kind == .bounce { bounce(span * speed) }
        previous = time
        let localTime = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = Float((localTime.hour ?? 0) * 60 + (localTime.minute ?? 0))
        let n = players.count
        let active = players.filter { $0.state.animatesOnFace }.count
        let first = Float(time.truncatingRemainder(dividingBy: 3600))
        var f = SceneFrame()
        f.display = Four(size.x, size.y, pixels.x, pixels.y)
        f.stats = Four(first, Float(n), Float(active), inputs.showClock ? minutes : -1)
        f.flags = Four(inputs.bool("titles", true) ? 1 : 0, 1, inputs.bool("trails", true) ? 1 : 0, inputs.isPreview ? 1 : 0)
        f.light = Four(Float(angle.truncatingRemainder(dividingBy: 3600)), Float(delta), reduced ? 1 : 0, 0)
        let fit = min(1.12, size.x / 1600)
        let room = min(327, (size.x - 230) / Float(max(3, n)))
        let tilt = Float(min(80, max(0, inputs.number("tilt", 66)))) * .pi / 180
        f.style = Four(fit, tilt, 0, 0)
        switch kind {
        case .nightShift:
            f.style.x = room
            f.flags.y = inputs.bool("rain", true) ? 1 : 0
        case .embers: f.flags.y = inputs.bool("meteors", true) ? 1 : 0
        case .koi: f.flags.y = inputs.bool("petals", true) ? 1 : 0
        case .bounce:
            f.flags.y = inputs.bool("scanlines", true) ? 1 : 0
            f.style.z = Float(PuckTable.inset)
        case .orbit:
            f.flags.y = inputs.bool("starfield", true) ? 1 : 0
            f.style.x = SatelliteOrbit.scale(size: size, tilt: tilt)
            f.style.z = min(186, f.style.x * 0.355)
        case .desk:
            f.flags.y = inputs.bool("monitorText", true) ? 1 : 0
            f.style.z = ["night": -1, "studio": 1][inputs.string("room")] ?? 0
        }
        quads.removeAll(keepingCapacity: true)
        quads.append(SceneQuad(rect: Four(0, 0, size.x/2, size.y/2)))
        if kind == .bounce {
            // Paint threads behind all parents. Each child uses its parent's atlas row and color.
            for i in players.indices {
                let from = Pair(table.pucks[i].center)
                let r = Float(table.radius)
                for (j, child) in players[i].tethers.enumerated() {
                    let to = Pair(child.center)
                    let center = (from + to) * 0.5
                    let extent = abs(to - from) * 0.5 + r * 0.8
                    quads.append(SceneQuad(rect: Four(center.x, center.y, extent.x, extent.y),
                                           tag: Four(2, Float(i), 0, Float(j)), tint: Self.palette[players[i].variant],
                                           detail: Four(0, 0, r, 0), marker: Four(from.x, from.y, to.x, to.y)))
                }
            }
        }
        for i in players.indices {
            let a = players[i]
            let v = a.variant
            var quad = SceneQuad()
            quad.tag = Four(1, Float(i), a.stateCode, Float(v))
            quad.motion = Four(Float(a.phase.truncatingRemainder(dividingBy: 3600)),
                               Float(time - a.event), Float(time - a.changed), a.running)
            quad.tint = Self.palette[v]
            quad.tint.w = Float(a.childCount)
            switch kind {
            case .bounce:
                let puck = table.pucks[i]
                let center = Pair(puck.center)
                let extent = Float(table.radius) * 2.55
                quad.rect = Four(center.x, center.y, extent, extent)
                quad.detail = Four(Float(puck.impact.x), Float(puck.impact.y), Float(table.radius), Float(puck.age))
            case .koi:
                let scale: Float = (n < 3 ? 1.23 : n > 4 ? 0.82 : 1) * [1.06,0.96,1.02,0.89,1,0.95][v]
                quad.rect = Four(a.point.x, a.point.y, 311*scale, 311*scale)
                quad.detail = Four(cos(a.direction), sin(a.direction), scale, a.bend)

            case .orbit:
                let orbit = SatelliteOrbit(slot: v, scale: f.style.x, tilt: tilt, time: angle)
                quad.rect = Four(orbit.position.x, orbit.position.y, 108, 114)
                quad.detail = Four(orbit.radius, orbit.depth, orbit.anomaly, 0)
                quad.marker = orbit.projection
            case .nightShift:
                let x = (Float(i) - Float(n-1)*0.5) * room
                quad.rect = Four(x, 109, room/2, room*0.65)
            case .embers:
                let seats: [Pair] = [Pair(-249,278), Pair(249,276), Pair(-443,337),
                                     Pair(443,336), Pair(-134,163), Pair(134,162)]
                let seat = n == 1 ? Pair(-165,276) : seats[i]
                quad.rect = Four(seat.x * fit, seat.y * fit, 160 * fit, 216 * fit)
            case .desk:
                let rows = n <= 3 ? 1 : 2
                let cols = (n + rows - 1) / rows
                let col = i % cols, row = i / cols
                let cw: Float = min(660, 837 / Float(cols))
                let ch: Float = rows == 1 ? 354 : 199
                let inRow = min(cols, n - row * cols)
                let x = (Float(col) - Float(inRow-1)/2) * cw
                let y = -103 + (Float(row) - Float(rows-1)/2) * ch
                quad.rect = Four(x * fit, y * fit, (cw/2-5)*fit, (ch/2-5)*fit)
                quad.detail.w = eventCounts[i]
            }
            quads.append(quad)
        }
        if kind == .embers {
            quads.append(SceneQuad(rect: Four(0, 256 * fit, 345 * fit, 275 * fit), tag: Four(3,0,0,0)))
        }
        // A body and its mark share one draw. Draw distant moons first, so nearer
        // objects can pass in front of either without ever moving a label out of the way.
        if kind == .orbit && n > 1 {
            quads[1...].sort { $0.detail.y < $1.detail.y }
        }
        if inputs.sessions.count > n {
            quads.append(SceneQuad(rect: Four(0, -size.y * 0.42, 91, 27), tag: Four(4,0,0,0)))
        }
        return f
    }

}
