import SwiftUI
import simd
import SiliconModeKit

/// Bounce: DVD-screensaver energy, upgraded. Every agent is a glowing puck (provider mark, state
/// ring, title) ricocheting off the screen edges with elastic collisions between pucks. Land a
/// perfect corner and the screen celebrates with a burst of silicon-gradient sparks.
enum BounceFace {
    static let descriptor = FaceDescriptor(
        id: "bounce",
        name: "Bounce",
        summary: "Agents ricochet around your screen. Hit a perfect corner for a tiny celebration.",
        options: [
            FaceOptionSpec(key: "speed", label: "Speed", kind: .slider(min: 0.25, max: 3, step: 0.05, default: 1)),
            FaceOptionSpec(key: "trails", label: "Trails", kind: .toggle(default: true)),
            FaceOptionSpec(key: "titles", label: "Show titles", kind: .toggle(default: true)),
            FaceOptionSpec(key: "size", label: "Puck size", kind: .choice(options: [
                (id: "small", label: "Small"), (id: "medium", label: "Medium"), (id: "large", label: "Large"),
            ], default: "medium")),
        ],
        make: { ctx in AnyView(BounceFaceView(ctx: ctx)) }
    )
}

struct BounceFaceView: View {
    let ctx: FaceContext
    /// Snapshot items pin the animation clock here.
    var fixedTime: Double?

    /// The world, start date and pause clock (kept by the display, see `FaceRuns`).
    @FaceRun private var run = BounceRun()
    /// Calm scenes (nothing fast on screen) animate at `ctx.calmFrameInterval`.
    @State private var calm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The furniture over the face: its panels are solid to the pucks.
    @Environment(\.faceObstacles) private var obstacles

    var body: some View {
        let r = run
        let world = r.world, clock = r.clock, start = r.start
        let specs = BounceSpec.make(from: ctx)
        let titles = ctx.bool("titles", true) && !ctx.isPreview
        let sizeChoice = ctx.string("size", "medium")
        let watermark = ctx.showClock && !ctx.isPreview
        GeometryReader { geo in
            let size = geo.size
            let u = FaceA.unit(for: size)
            let radius = BounceWorld.radius(sizeChoice, unit: u, preview: ctx.isPreview, alone: specs.first?.isMark == true)
            TimelineView(.animation(minimumInterval: ctx.animationInterval(calm: calm), paused: ctx.paused)) { tl in
                let t = FaceA.elapsed(since: start, now: clock.date(tl.date, paused: ctx.paused), fixed: fixedTime)
                let symbolSpecs = world.sync(specs, t: t)
                let config = BounceWorld.Config(
                    unit: u, radius: radius, speed: ctx.number("speed", 1),
                    trails: ctx.bool("trails", true) && !reduceMotion, titles: titles,
                    reduceMotion: reduceMotion, panicking: ctx.isPanicking, preview: ctx.isPreview,
                    watermark: watermark,
                    obstacles: ctx.isPreview ? [] : obstacles?.rects ?? [],
                    obstaclesVersion: ctx.isPreview ? -1 : obstacles?.version ?? -1)
                // Opaque: the night base and the haze are painted inside, so nothing under the face
                // needs compositing; the RenderBox pass runs off the main thread.
                Canvas(opaque: true, rendersAsynchronously: true) { g, canvasSize in
                    world.advance(to: t, size: canvasSize, config: config, g: g)
                    world.draw(in: &g, size: canvasSize, t: t, config: config)
                } symbols: {
                    if watermark {
                        BounceClockWatermark(minute: FaceA.minute(FaceA.wallDate(now: tl.date, fixed: fixedTime)), unit: u)
                            .equatable()
                            .tag(BounceWorld.watermarkTag)
                    }
                    ForEach(symbolSpecs) { s in
                        BouncePuckDisc(spec: s, radius: radius, unit: u).equatable().tag(s.id)
                        if titles { BouncePuckLabel(spec: s, unit: u).equatable().tag(BounceWorld.labelTag(s.id)) }
                    }
                }
                .onChange(of: world.calm, initial: true) { _, quiet in calm = quiet }
            }
        }
        .overlay(FaceAPanicWash(active: ctx.isPanicking, paused: ctx.paused))
        .accessibilityElement()
        .accessibilityLabel("Bounce face: \(ctx.counts.running) agents running")
    }
}

/// Bounce's run state: the simulation, its start date and the pause clock.
@MainActor
final class BounceRun {
    let world = BounceWorld()
    let start = Date()
    let clock = FacePauseClock()
}

/// One thing that bounces: an agent session, or the Silicon mark when nothing is running.
struct BounceSpec: Identifiable, Equatable {
    let id: String
    let provider: String
    /// A Silicon's identity (its puck shows the Silicon's avatar).
    var identity: AgentIdentity?
    let title: String
    let state: AgentState
    let isMark: Bool

    static let markID = "silicon-mark"

    static func make(from ctx: FaceContext) -> [BounceSpec] {
        let sessions = FaceA.visibleSessions(ctx.sessions, max: ctx.isPreview ? 6 : 12)
        if sessions.isEmpty {
            return [BounceSpec(id: markID, provider: "silicon", title: "No agents running", state: .idle, isMark: true)]
        }
        return sessions.map {
            BounceSpec(id: $0.id, provider: $0.provider, identity: $0.identity?.isSilicon == true ? $0.identity : nil,
                       title: FaceA.title($0, max: 30), state: $0.state, isMark: false)
        }
    }
}

// MARK: - Simulation

/// Fixed-step (120 Hz) physics: pucks with elastic wall and pairwise collisions, plus a pooled
/// particle system for corner bursts. Deterministic for a given (specs, size, time), so
/// snapshots replay exactly.
///
/// The furniture's glass panels are solid: pucks (disc and title together) bounce off them like
/// off the screen edges, are never placed under them, and a puck a panel lands on glides out from
/// under it. An inside corner a panel makes with a screen edge (or another panel) counts as a
/// corner, so a panel over a screen corner doesn't take the celebration away. Corner celebrations
/// put their words beside the puck where no panel covers them.
final class BounceWorld {
    struct Config {
        var unit: CGFloat
        var radius: CGFloat
        var speed: Double
        var trails: Bool
        var titles: Bool
        var reduceMotion: Bool
        var panicking: Bool
        var preview: Bool
        /// Draw the big clock watermark (its symbol is tagged `watermarkTag`).
        var watermark = false
        /// The furniture's frames (window coordinates) and their `FaceObstacles.version`.
        var obstacles: [CGRect] = []
        var obstaclesVersion = -1
    }

    typealias V = SIMD2<Double>

    struct Puck {
        var spec: BounceSpec
        var p = V(0, 0)
        var v = V(0, 0)
        var placed = false
        var born: Double
        var dying: Double?
        var stateSince: Double
        // Box around the disc (+ label) in points: left/right/top/bottom extents from center.
        var ext = (l: 0.0, r: 0.0, t: 0.0, b: 0.0)
        /// Size of the title symbol, refreshed from each frame's draw (nil until first resolved).
        var labelSize: CGSize?
        // Squash on impact.
        var hitT = -10.0
        var hitN = V(1, 0)
        // Trail ring buffer.
        var trail = [V](repeating: V(0, 0), count: BounceWorld.trailCount)
        var trailHead = 0
        var trailLen = 0
        var trailT = -1.0
        var lastCorner = -10.0
    }

    struct Particle {
        var p = V(0, 0)
        var v = V(0, 0)
        var born = -100.0
        var life = 1.0
        var size = 2.0
        var hue = 0.0
        var sparkle = false
        var spin = 0.0
    }

    struct Ring { var p: V; var born: Double; var rgb: FaceA.RGB; var maxR: Double }
    /// A corner celebration: its words sit `base` (growing a little) from the puck along `axis`.
    struct Flourish { var p: V; var corner: V; var axis: V; var base: Double; var born: Double; var count: Int }
    /// A furniture panel grown by the breathing room pucks keep from it.
    struct Panel {
        var minX, minY, maxX, maxY: Double
        func contains(_ p: V) -> Bool { p.x > minX && p.x < maxX && p.y > minY && p.y < maxY }
        func overlaps(_ o: Panel) -> Bool { minX < o.maxX && o.minX < maxX && minY < o.maxY && o.minY < maxY }
    }

    static let trailCount = 30
    static let dt = 1.0 / 120

    private(set) var pucks: [Puck] = []
    private var particles = [Particle](repeating: Particle(), count: 360)
    private var particleHead = 0
    /// Sim time after which no particle is alive (skip the pool entirely when idle).
    private var particlesUntil = -1.0
    private var rings: [Ring] = []
    private var flourishes: [Flourish] = []
    private var corners = 0
    private var simT = 0.0
    private var started = false
    private var rng = FaceA.RNG(seed: 0x5111_C0DE)
    private var lastSize = CGSize.zero
    private var aimedFirst = false
    /// The specs of the last sync and the symbol list it produced (unchanged specs skip the work).
    private var lastSpecs: [BounceSpec]?
    private var symbolSpecs: [BounceSpec] = []
    private var calmGate = FaceCalmGate()
    /// Furniture panels (canvas coordinates = window coordinates) and the obstacles version they
    /// were read at.
    private var panels: [Panel] = []
    private var panelsVersion = -1

    /// True while nothing on screen moves fast enough to need the full frame rate.
    private(set) var calm = false

    /// Pucks slower than this (points per second, at unit 1) look the same at 20 fps.
    static let calmSpeed = 62.0

    static func labelTag(_ id: String) -> String { "label:" + id }
    static let watermarkTag = "bounce.watermark"

    static func radius(_ choice: String, unit: CGFloat, preview: Bool, alone: Bool) -> CGFloat {
        let base: CGFloat = switch choice {
        case "small": 30
        case "large": 62
        default: 44
        }
        return base * unit * (preview ? 1.35 : 1) * (alone ? 1.35 : 1)
    }

    // MARK: Sync with sessions

    /// Registers new specs, updates states, starts exit animations. Returns every spec that still
    /// needs a symbol (alive + leaving).
    func sync(_ specs: [BounceSpec], t: Double) -> [BounceSpec] {
        if t + 1e-6 < simT { reset() }
        // Nothing to do while the specs are unchanged and no puck is leaving.
        if let last = lastSpecs, last == specs, !pucks.contains(where: { $0.dying != nil }) { return symbolSpecs }
        let ids = Set(specs.map(\.id))
        for i in pucks.indices where pucks[i].dying == nil && !ids.contains(pucks[i].spec.id) {
            pucks[i].dying = t
        }
        pucks.removeAll { p in p.dying.map { t - $0 > 0.6 } ?? false }
        for (k, s) in specs.enumerated() {
            if let i = pucks.firstIndex(where: { $0.spec.id == s.id && $0.dying == nil }) {
                if pucks[i].spec.state != s.state {
                    pucks[i].stateSince = t
                    if pucks[i].placed {
                        rings.append(Ring(p: pucks[i].p, born: t, rgb: FaceA.stateRGB(s.state), maxR: 3.2))
                        if s.state == .finished { emitSoftBurst(at: pucks[i].p, t: t) }
                    }
                }
                if pucks[i].spec != s { pucks[i].labelSize = nil }
                pucks[i].spec = s
            } else {
                // Staggered entrance for the first batch; immediate for later arrivals.
                let delay = started ? 0 : Double(k) * 0.09
                pucks.append(Puck(spec: s, born: (started ? t : simT) + delay, stateSince: -100))
            }
        }
        started = true
        if rings.count > 24 { rings.removeFirst(rings.count - 24) }
        lastSpecs = specs
        symbolSpecs = pucks.map(\.spec)
        return symbolSpecs
    }

    private func reset() {
        pucks = []; rings = []; flourishes = []; corners = 0; simT = 0; started = false; aimedFirst = false
        lastSpecs = nil; symbolSpecs = []; calmGate.reset(); calm = false
        particles = [Particle](repeating: Particle(), count: particles.count); particleHead = 0; particlesUntil = -1
        rng = FaceA.RNG(seed: 0x5111_C0DE)
    }

    // MARK: Step

    func advance(to t: Double, size: CGSize, config c: Config, g: GraphicsContext) {
        // Box extents (label size is only known once its symbol is resolved; after that, each
        // frame's draw refreshes it, so the symbol is resolved once per frame, not twice).
        let r = Double(c.radius)
        if size != lastSize { for i in pucks.indices { pucks[i].labelSize = nil } }
        for i in pucks.indices {
            var halfW = r, bottom = r
            if c.titles {
                if pucks[i].labelSize == nil { pucks[i].labelSize = g.resolveSymbol(id: Self.labelTag(pucks[i].spec.id))?.size }
                if let lab = pucks[i].labelSize {
                    halfW = max(r, Double(lab.width) / 2)
                    bottom = r + Double(c.unit) * 10 + Double(lab.height)
                }
            }
            pucks[i].ext = (halfW, halfW, r * 1.18, bottom)
        }
        syncPanels(c)
        if size != lastSize { lastSize = size; for i in pucks.indices where pucks[i].placed { clamp(&pucks[i], size) } }
        for i in pucks.indices where !pucks[i].placed { place(i, size: size, config: c) }

        var steps = Int((t - simT) / Self.dt)
        if steps > 7200 { simT = t - 7200 * Self.dt; steps = 7200 }
        for _ in 0..<max(0, steps) {
            simT += Self.dt
            step(size: size, config: c)
        }
        calmGate.update(quiet: isQuiet(t, config: c), t: t)
        calm = calmGate.calm
    }

    /// Quiet: every puck is slow and settled, and no burst, ring or flourish is playing.
    private func isQuiet(_ t: Double, config c: Config) -> Bool {
        guard !c.preview, t > particlesUntil, flourishes.isEmpty, !rings.contains(where: { t - $0.born < 1.45 }) else { return false }
        let maxSpeed = Self.calmSpeed * Double(c.unit)
        for q in pucks {
            guard q.placed, q.dying == nil, t - q.born > 1.2, t - q.hitT > 0.4, t - q.stateSince > 1.2 else { return false }
            if simd_length(q.v) > maxSpeed || targetSpeed(q.spec, c, t: t) > maxSpeed { return false }
        }
        return true
    }

    private func targetSpeed(_ s: BounceSpec, _ c: Config, t: Double) -> Double {
        var f: Double = switch s.state {
        case .working: 1.0
        case .needsYou: 0.42 * (0.8 + 0.2 * sin(t * 2 * .pi / 1.6))
        case .finished: 0.3
        case .idle: s.isMark ? 0.75 : 0.32
        case .error: 0.38
        }
        if c.panicking { f *= 2.4 }
        if c.reduceMotion { f *= 0.35 }
        return 118 * Double(c.unit) * (c.preview ? 1.25 : 1) * c.speed * f
    }

    private func bounds(_ q: Puck, _ size: CGSize) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        let m = 4.0
        let minX = m + q.ext.l, maxX = max(minX, Double(size.width) - m - q.ext.r)
        let minY = m + q.ext.t, maxY = max(minY, Double(size.height) - m - q.ext.b)
        return (minX, maxX, minY, maxY)
    }

    private func clamp(_ q: inout Puck, _ size: CGSize) {
        let b = bounds(q, size)
        q.p.x = min(max(q.p.x, b.minX), b.maxX)
        q.p.y = min(max(q.p.y, b.minY), b.maxY)
    }

    private func place(_ i: Int, size: CGSize, config c: Config) {
        var q = pucks[i]
        let b = bounds(q, size)
        let seed = FaceA.hash(q.spec.id)
        let speed = targetSpeed(q.spec, c, t: 0)
        let angle = Double.pi / 4 + (FaceA.unit(seed, 3) - 0.5) * 0.55
        let sx: Double = FaceA.unit(seed, 4) < 0.5 ? -1 : 1, sy: Double = FaceA.unit(seed, 5) < 0.5 ? -1 : 1
        q.v = V(cos(angle) * sx, sin(angle) * sy) * max(speed, 1)

        var aimed = false
        if !aimedFirst {
            // The first puck is aimed so it lands a perfect corner a few seconds in: a little
            // moment of delight right after Silicon Mode starts. A screen corner a furniture panel
            // covers gives way to the corners the panel makes with the screen's edges, and the
            // path there must be clear.
            aimedFirst = true
            aim: for flip in 0..<4 {
                let fx: Double = flip & 1 == 0 ? sx : -sx, fy: Double = flip & 2 == 0 ? sy : -sy
                let v = V(abs(q.v.x) * fx, abs(q.v.y) * fy)
                for corner in cornerTargets(fx: fx, fy: fy, q, b) {
                    var tau = 5.2
                    if v.x != 0 { tau = min(tau, 0.92 * (b.maxX - b.minX) / abs(v.x)) }
                    if v.y != 0 { tau = min(tau, 0.92 * (b.maxY - b.minY) / abs(v.y)) }
                    var p = corner - v * tau
                    p.x = min(max(p.x, b.minX), b.maxX); p.y = min(max(p.y, b.minY), b.maxY)
                    guard simd_length(corner - p) > 1, !pathCrossesPanel(from: p, to: corner, q) else { continue }
                    q.p = p; q.v = v
                    aimed = true
                    break aim
                }
            }
        }
        if !aimed {
            var best = V((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2), bestD = -1.0
            // More tries than before when panels rule spots out (the first ten are the same spots).
            for k in UInt64(0)..<24 {
                let cand = V(FaceA.lerp(b.minX, b.maxX, FaceA.unit(seed, k < 10 ? 10 + k : 50 + k)),
                             FaceA.lerp(b.minY, b.maxY, FaceA.unit(seed, k < 10 ? 30 + k : 80 + k)))
                if panelIndex(containing: cand, q) != nil { continue }
                var d = Double.greatestFiniteMagnitude
                for o in pucks where o.placed && o.dying == nil { d = min(d, simd_length(o.p - cand)) }
                if d > bestD { bestD = d; best = cand }
                if d > Double(c.radius) * 4 { break }
            }
            q.p = best
        }
        q.placed = true
        q.trailT = -1
        pucks[i] = q
    }

    // MARK: Furniture panels

    /// Reads the furniture's frames when they changed, grown by the room pucks keep from the glass.
    private func syncPanels(_ c: Config) {
        guard c.obstaclesVersion != panelsVersion else { return }
        panelsVersion = c.obstaclesVersion
        let m = 6 * Double(c.unit)
        panels = c.obstacles.map { Panel(minX: $0.minX - m, minY: $0.minY - m, maxX: $0.maxX + m, maxY: $0.maxY + m) }
    }

    /// The region a puck's centre can't enter for panel `o`: the panel grown by the puck's box.
    private func expanded(_ o: Panel, _ q: Puck) -> Panel {
        Panel(minX: o.minX - q.ext.r, minY: o.minY - q.ext.b, maxX: o.maxX + q.ext.l, maxY: o.maxY + q.ext.t)
    }

    private func panelIndex(containing p: V, _ q: Puck) -> Int? {
        panels.indices.first { expanded(panels[$0], q).contains(p) }
    }

    /// Whether a puck travelling in a straight line from `a` to `b` would meet a panel.
    private func pathCrossesPanel(from a: V, to b: V, _ q: Puck) -> Bool {
        for k in 0...24 where panelIndex(containing: a + (b - a) * (Double(k) / 24), q) != nil { return true }
        return false
    }

    /// Where a puck heading (`fx`, `fy`) can land a corner: the screen corner, or, when a panel
    /// covers it, the corners that panel makes with the two screen edges (puck-centre space).
    private func cornerTargets(fx: Double, fy: Double, _ q: Puck,
                               _ b: (minX: Double, maxX: Double, minY: Double, maxY: Double)) -> [V] {
        let corner = V(fx > 0 ? b.maxX : b.minX, fy > 0 ? b.maxY : b.minY)
        guard let k = panelIndex(containing: corner, q) else { return [corner] }
        let e = expanded(panels[k], q)
        let slid = [V(corner.x, fy > 0 ? e.minY : e.maxY), V(fx > 0 ? e.minX : e.maxX, corner.y)]
        return slid.filter { p in
            p.x >= b.minX && p.x <= b.maxX && p.y >= b.minY && p.y <= b.maxY && panelIndex(containing: p, q) == nil
        }
    }

    /// A surface across `axis` (0: a vertical one, x; 1: a horizontal one, y) the puck is touching
    /// within `tol`: a screen edge or a face of a panel other than `except`. Its side (-1 min,
    /// +1 max), where the puck's centre sits against it, and its source (-1 for the screen).
    private func touching(_ axis: Int, _ q: Puck, _ b: (minX: Double, maxX: Double, minY: Double, maxY: Double),
                          tol: Double, except: Int) -> (side: Double, at: Double, src: Int)? {
        let lo = axis == 0 ? b.minX : b.minY, hi = axis == 0 ? b.maxX : b.maxY
        let p = q.p[axis], across = q.p[1 - axis]
        if p - lo < tol { return (-1, lo, -1) }
        if hi - p < tol { return (1, hi, -1) }
        for k in panels.indices where k != except {
            let e = expanded(panels[k], q)
            let eLo = axis == 0 ? e.minX : e.minY, eHi = axis == 0 ? e.maxX : e.maxY
            let aLo = axis == 0 ? e.minY : e.minX, aHi = axis == 0 ? e.maxY : e.maxX
            guard across > aLo, across < aHi else { continue }
            if p <= eLo + 0.5, eLo - p < tol { return (1, eLo, k) }
            if p >= eHi - 0.5, p - eHi < tol { return (-1, eHi, k) }
        }
        return nil
    }

    /// Glass panels are solid. A puck that runs into one bounces off it like off a screen edge
    /// (elastic, with the same squash), leaving by the shallowest side that isn't a wall or another
    /// panel. One that a panel came down on (a card appearing over it) isn't thrown out: it glides
    /// out from under the glass the shortest way. Returns the panel faces it bounced off, per axis
    /// (the side of the puck the face is on, and the panel).
    @discardableResult
    private func bounceOffPanels(_ q: inout Puck, bounds b: (minX: Double, maxX: Double, minY: Double, maxY: Double),
                                 t: Double, unit u: Double) -> (x: (side: Double, k: Int)?, y: (side: Double, k: Int)?) {
        var hits: (x: (side: Double, k: Int)?, y: (side: Double, k: Int)?) = (nil, nil)
        for k in panels.indices {
            let e = expanded(panels[k], q)
            guard e.contains(q.p) else { continue }
            var best: (depth: Double, n: V)?
            for (depth, n) in [(q.p.x - e.minX, V(-1, 0)), (e.maxX - q.p.x, V(1, 0)),
                               (q.p.y - e.minY, V(0, -1)), (e.maxY - q.p.y, V(0, 1))] {
                let out = q.p + n * (depth + 0.5)
                guard out.x >= b.minX - 0.5, out.x <= b.maxX + 0.5, out.y >= b.minY - 0.5, out.y <= b.maxY + 0.5 else { continue }
                if panels.indices.contains(where: { $0 != k && expanded(panels[$0], q).contains(out) }) { continue }
                if best.map({ depth < $0.depth }) ?? true { best = (depth, n) }
            }
            guard let (depth, n) = best else { continue }
            let vn = simd_dot(q.v, n)
            if depth <= max(10, 22 * u) {
                // At the surface: out to it; if it was heading in, the normal velocity reverses.
                q.p += n * (depth + 0.01)
                if vn < 0 {
                    q.v -= 2 * vn * n
                    q.hitT = t
                    q.hitN = simd_abs(n)
                    if n.x != 0 { hits.x = (-n.x, k) } else { hits.y = (-n.y, k) }
                }
            } else {
                // Under the glass: steer out along n at a brisk glide.
                let speed = max(simd_length(q.v), 240 * u)
                let tangent = q.v - vn * n
                q.v = n * speed * 0.9 + tangent * 0.3
            }
        }
        return hits
    }

    private func step(size: CGSize, config c: Config) {
        let t = simT, dt = Self.dt
        let r = Double(c.radius)
        for i in pucks.indices where pucks[i].placed && pucks[i].dying == nil {
            var q = pucks[i]
            guard t >= q.born else { continue }
            // Ease speed toward the state's target, keep heading; avoid boring axis-locked paths.
            let target = targetSpeed(q.spec, c, t: t)
            var s = simd_length(q.v)
            if s < 1e-6 { q.v = V(0.7, 0.7); s = simd_length(q.v) }
            let ns = s + (target - s) * min(1, dt * 1.1)
            q.v = q.v / s * ns
            let minComp = 0.28 * ns
            if abs(q.v.x) < minComp { q.v.x = (q.v.x < 0 ? -1 : 1) * min(minComp, abs(q.v.x) + ns * dt * 0.6) }
            if abs(q.v.y) < minComp { q.v.y = (q.v.y < 0 ? -1 : 1) * min(minComp, abs(q.v.y) + ns * dt * 0.6) }

            q.p += q.v * dt
            let b = bounds(q, size)
            // What the puck hit this step, per axis: the side it's on (-1 min, +1 max), where the
            // puck's centre sits against it, and the source (-1 a screen edge, else the panel).
            var hitX = 0.0, hitY = 0.0
            var atX = 0.0, atY = 0.0
            var srcX = -1, srcY = -1
            if q.p.x < b.minX { q.p.x = b.minX; q.v.x = abs(q.v.x); hitX = -1; atX = b.minX }
            if q.p.x > b.maxX { q.p.x = b.maxX; q.v.x = -abs(q.v.x); hitX = 1; atX = b.maxX }
            if q.p.y < b.minY { q.p.y = b.minY; q.v.y = abs(q.v.y); hitY = -1; atY = b.minY }
            if q.p.y > b.maxY { q.p.y = b.maxY; q.v.y = -abs(q.v.y); hitY = 1; atY = b.maxY }

            if !panels.isEmpty {
                let hit = bounceOffPanels(&q, bounds: b, t: t, unit: Double(c.unit))
                if let h = hit.x, hitX == 0 { hitX = h.side; atX = q.p.x; srcX = h.k }
                if let h = hit.y, hitY == 0 { hitY = h.side; atY = q.p.y; srcY = h.k }
            }
            if hitX != 0 || hitY != 0 {
                q.hitT = t
                q.hitN = V(hitX != 0 ? 1 : 0, hitY != 0 && hitX == 0 ? 1 : 0)
                // Perfect corner: two surfaces at once, or the other within a hair. A corner is
                // where two screen edges meet, or where a furniture panel meets an edge or another
                // panel (an inside corner: never two faces of the same panel).
                let tol = r * 0.42
                if hitX != 0 && hitY == 0, let s = touching(1, q, b, tol: tol, except: srcX) {
                    hitY = s.side; atY = s.at; srcY = s.src
                } else if hitY != 0 && hitX == 0, let s = touching(0, q, b, tol: tol, except: srcY) {
                    hitX = s.side; atX = s.at; srcX = s.src
                }
                if hitX != 0 && hitY != 0 && (srcX != srcY || srcX < 0) && t - q.lastCorner > 1.0 {
                    q.lastCorner = t
                    q.p = V(atX, atY)
                    q.v.x = -hitX * abs(q.v.x); q.v.y = -hitY * abs(q.v.y)
                    corners += 1
                    // Where the two surfaces meet: the screen's edge or the panel's (with its room).
                    let cx = srcX < 0 ? (hitX < 0 ? 0 : Double(size.width)) : (hitX < 0 ? panels[srcX].maxX : panels[srcX].minX)
                    let cy = srcY < 0 ? (hitY < 0 ? 0 : Double(size.height)) : (hitY < 0 ? panels[srcY].maxY : panels[srcY].minY)
                    cornerHit(at: V(cx, cy), puck: q, inward: V(-hitX, -hitY), t: t, config: c)
                }
            }
            // Trail samples at 30 Hz.
            if t - q.trailT >= 1.0 / 30 {
                q.trailT = t
                q.trailHead = (q.trailHead + 1) % Self.trailCount
                q.trail[q.trailHead] = q.p
                q.trailLen = min(q.trailLen + 1, Self.trailCount)
            }
            pucks[i] = q
        }

        // Pairwise elastic collisions (equal mass circles).
        let n = pucks.count
        if n > 1 {
            for i in 0..<(n - 1) {
                guard pucks[i].placed, pucks[i].dying == nil, t >= pucks[i].born else { continue }
                for j in (i + 1)..<n {
                    guard pucks[j].placed, pucks[j].dying == nil, t >= pucks[j].born else { continue }
                    if c.titles { collideBoxes(i, j, t: t); continue }
                    let d = pucks[j].p - pucks[i].p
                    let dist = simd_length(d)
                    let minD = r * 2.3
                    guard dist < minD, dist > 1e-6 else { continue }
                    let nrm = d / dist
                    let rel = simd_dot(pucks[i].v - pucks[j].v, nrm)
                    if rel > 0 {
                        pucks[i].v -= rel * nrm
                        pucks[j].v += rel * nrm
                        pucks[i].hitT = t; pucks[i].hitN = simd_abs(nrm)
                        pucks[j].hitT = t; pucks[j].hitN = simd_abs(nrm)
                    }
                    let push = (minD - dist) / 2
                    pucks[i].p -= nrm * push
                    pucks[j].p += nrm * push
                }
            }
        }

        // Particles: drag, no gravity (floating sparks).
        if t <= particlesUntil {
            let drag = exp(-2.1 * dt)
            for k in particles.indices where t - particles[k].born < particles[k].life {
                particles[k].p += particles[k].v * dt
                particles[k].v *= drag
            }
        }
        rings.removeAll { t - $0.born > 1.6 }
        flourishes.removeAll { t - $0.born > 2.4 }
    }

    /// Cards (disc + title pill) collide as boxes along the axis of least overlap, so titles
    /// never slide over other pucks. Equal masses: the normal velocity components swap.
    private func collideBoxes(_ i: Int, _ j: Int, t: Double) {
        let a = pucks[i], b = pucks[j]
        let ox = min(a.p.x + a.ext.r, b.p.x + b.ext.r) - max(a.p.x - a.ext.l, b.p.x - b.ext.l)
        let oy = min(a.p.y + a.ext.b, b.p.y + b.ext.b) - max(a.p.y - a.ext.t, b.p.y - b.ext.t)
        guard ox > 0, oy > 0 else { return }
        let gap = 1.0
        var impact = false
        if ox < oy {
            let n: Double = b.p.x >= a.p.x ? 1 : -1
            if (a.v.x - b.v.x) * n > 0 { pucks[i].v.x = b.v.x; pucks[j].v.x = a.v.x; impact = true }
            pucks[i].p.x -= n * (ox / 2 + gap); pucks[j].p.x += n * (ox / 2 + gap)
            if impact { pucks[i].hitN = V(1, 0); pucks[j].hitN = V(1, 0) }
        } else {
            let n: Double = b.p.y >= a.p.y ? 1 : -1
            if (a.v.y - b.v.y) * n > 0 { pucks[i].v.y = b.v.y; pucks[j].v.y = a.v.y; impact = true }
            pucks[i].p.y -= n * (oy / 2 + gap); pucks[j].p.y += n * (oy / 2 + gap)
            if impact { pucks[i].hitN = V(0, 1); pucks[j].hitN = V(0, 1) }
        }
        // Only a real impact squashes (not resting contact).
        if impact { pucks[i].hitT = t; pucks[j].hitT = t }
    }

    private func cornerHit(at corner: V, puck q: Puck, inward: V, t: Double, config c: Config) {
        let u = Double(c.unit)
        rings.append(Ring(p: corner, born: t, rgb: FaceA.lavender, maxR: 7))
        // The words go beside the puck along the wall it hit (it leaves diagonally, so they never
        // meet), or above/below it when a furniture panel sits there.
        let r = Double(c.radius)
        let side = (axis: V(inward.x, 0), base: max(q.ext.l, r) + (c.preview ? 46 : 96) * u)
        let over = (axis: V(0, inward.y), base: (inward.y > 0 ? q.ext.b : q.ext.t) + (c.preview ? 24 : 44) * u)
        let w = (corners > 1 ? 190.0 : 120.0) * u * (c.preview ? 0.67 : 1), h = 44 * u
        var place = side
        for cand in [side, over] {
            let centre = q.p + cand.axis * (cand.base + (c.preview ? 8 : 26) * u)
            let words = Panel(minX: centre.x - w / 2, minY: centre.y - h / 2, maxX: centre.x + w / 2, maxY: centre.y + h / 2)
            if !panels.contains(where: { $0.overlaps(words) }) { place = cand; break }
        }
        flourishes.append(Flourish(p: q.p, corner: corner, axis: place.axis, base: place.base, born: t, count: corners))
        guard !c.reduceMotion else { return }
        let count = c.preview ? 40 : 110
        let base = atan2(inward.y, inward.x)
        for _ in 0..<count {
            let a = base + rng.range(-0.95, 0.95)
            let sp = rng.range(140, 720) * u * (c.preview ? 1.4 : 1)
            var p = Particle()
            p.p = corner + V(inward.x * rng.range(4, 26) * u, inward.y * rng.range(4, 26) * u)
            p.v = V(cos(a), sin(a)) * sp
            p.born = t
            p.life = rng.range(1.0, 2.4)
            p.size = rng.range(1.6, 5.0) * u * (c.preview ? 1.8 : 1)
            p.hue = rng.next()
            p.sparkle = rng.next() < 0.18
            p.spin = rng.range(-3, 3)
            particles[particleHead] = p
            particleHead = (particleHead + 1) % particles.count
            particlesUntil = max(particlesUntil, t + p.life)
        }
    }

    private func emitSoftBurst(at center: V, t: Double) {
        for k in 0..<16 {
            let a = Double(k) / 16 * 2 * .pi + rng.range(-0.2, 0.2)
            var p = Particle()
            p.p = center
            p.v = V(cos(a), sin(a)) * rng.range(60, 140)
            p.born = t; p.life = rng.range(0.8, 1.4); p.size = rng.range(1.2, 2.6)
            p.hue = -1   // marks "state green"
            particlesUntil = max(particlesUntil, t + p.life)
            particles[particleHead] = p
            particleHead = (particleHead + 1) % particles.count
        }
    }

    // MARK: Draw

    func draw(in g: inout GraphicsContext, size: CGSize, t: Double, config c: Config) {
        let u = Double(c.unit)
        let r = Double(c.radius)
        // The canvas is opaque: the night base comes first.
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.Night.background))
        drawHaze(&g, size: size, t: t)
        if c.watermark, let wm = g.resolveSymbol(id: Self.watermarkTag) {
            // A huge, barely-there clock behind the pucks, drifting slowly against burn-in.
            let d = FaceA.drift(t, amplitude: 26 * c.unit)
            g.draw(wm, at: CGPoint(x: size.width / 2 + d.width, y: size.height / 2 + d.height), anchor: .center)
        }

        // Trails (a soft tapered comet per puck, alpha by distance from the head).
        if c.trails {
            for q in pucks where q.placed && q.dying == nil && q.trailLen > 3 && t >= q.born {
                drawTrail(&g, q, r: r, t: t)
            }
        }

        // Glows + state rings (additive), under the discs.
        do {
            var layer = g
            layer.blendMode = .plusLighter
            for q in pucks where q.placed {
                let a = alpha(q, t)
                guard a > 0.01 else { continue }
                drawGlow(&layer, q, r: r, u: u, t: t, a: a, panic: c.panicking)
            }
        }

        // Discs and labels.
        for i in pucks.indices where pucks[i].placed {
            let q = pucks[i]
            let a = alpha(q, t)
            guard a > 0.01 else { continue }
            let pop = scale(q, t)
            let center = CGPoint(x: q.p.x, y: q.p.y)
            // Squash on impact along the hit normal.
            let age = t - q.hitT
            let sq = c.reduceMotion ? 0 : 0.085 * exp(-age * 14) * cos(age * 30)
            let sx = 1 - sq * q.hitN.x + sq * 0.5 * q.hitN.y
            let sy = 1 - sq * q.hitN.y + sq * 0.5 * q.hitN.x
            if c.titles, let lab = g.resolveSymbol(id: Self.labelTag(q.spec.id)) {
                pucks[i].labelSize = lab.size
                var lc = g
                lc.opacity = a * FaceA.smoothstep(0.25, 0.7, pop)
                let y = q.p.y + r + u * 10 + Double(lab.size.height) / 2
                lc.draw(lab, at: CGPoint(x: q.p.x, y: y), anchor: .center)
            }
            if let sym = g.resolveSymbol(id: q.spec.id) {
                var dc = g
                dc.opacity = a
                dc.translateBy(x: center.x, y: center.y)
                dc.scaleBy(x: pop * sx, y: pop * sy)
                dc.draw(sym, at: .zero, anchor: .center)
            }
        }

        // Rings (corner shockwave, state changes), particles, flourishes.
        do {
            var layer = g
            layer.blendMode = .plusLighter
            for ring in rings {
                let p = FaceA.clamp((t - ring.born) / 1.4)
                let rr = r * (1 + ring.maxR * FaceA.easeOutCubic(p))
                let path = Path(ellipseIn: CGRect(x: ring.p.x - rr, y: ring.p.y - rr, width: rr * 2, height: rr * 2))
                layer.stroke(path, with: .color(ring.rgb.color(0.55 * pow(1 - p, 1.6))), lineWidth: max(1, 2.2 * u * (1 - p * 0.6)))
            }
            if t <= particlesUntil { drawParticles(&layer, t: t) }
        }
        for fl in flourishes { drawFlourish(&g, fl, t: t, u: u, r: r, preview: c.preview) }
    }

    /// Corner-burst sparks, batched: particles are bucketed by hue and alpha (9 × 12 buckets), so
    /// a 110-spark burst is a few dozen fills instead of one fill or stroke per spark. Sparkles
    /// (crossed round-capped lines) are filled as capsules, which look the same as the strokes.
    private func drawParticles(_ g: inout GraphicsContext, t: Double) {
        let alphaLevels = 12
        var buckets: [Int: Path] = [:]
        for k in particles.indices {
            let pt = particles[k]
            let age = t - pt.born
            guard age >= 0, age < pt.life else { continue }
            let f = age / pt.life
            let a = pow(1 - f, 1.4)
            let ab = min(alphaLevels - 1, Int(a * Double(alphaLevels)))
            guard ab > 0 || a * Double(alphaLevels) > 0.5 else { continue }
            let hb = pt.hue < 0 ? 8 : min(7, max(0, Int(pt.hue * 8)))
            let key = hb * alphaLevels + ab
            let s = pt.size * (1 - f * 0.55)
            var path = buckets[key] ?? Path()
            if pt.sparkle {
                let len = s * 3.2
                let lw = max(0.8, s * 0.45)
                let ang = pt.spin * age
                let bar = Path(roundedRect: CGRect(x: -len - lw / 2, y: -lw / 2, width: len * 2 + lw, height: lw), cornerRadius: lw / 2)
                for k2 in 0..<2 {
                    let rot = CGAffineTransform(rotationAngle: ang + Double(k2) * .pi / 2)
                        .concatenating(CGAffineTransform(translationX: pt.p.x, y: pt.p.y))
                    path.addPath(bar, transform: rot)
                }
            } else {
                path.addEllipse(in: CGRect(x: pt.p.x - s, y: pt.p.y - s, width: s * 2, height: s * 2))
            }
            buckets[key] = path
        }
        for (key, path) in buckets {
            let hb = key / alphaLevels, ab = key % alphaLevels
            let a = (Double(ab) + 0.5) / Double(alphaLevels)
            let col: Color = hb == 8 ? FaceA.green.color(a * 0.9) : FaceA.silicon((Double(hb) + 0.5) / 8, a)
            g.fill(path, with: .color(col))
        }
    }

    private func alpha(_ q: Puck, _ t: Double) -> Double {
        if let d = q.dying { return 1 - FaceA.smoothstep(0, 0.5, t - d) }
        return t < q.born ? 0 : 1
    }

    private func scale(_ q: Puck, _ t: Double) -> Double {
        if let d = q.dying { return 1 - 0.6 * FaceA.easeInCubic((t - d) / 0.5) }
        return max(0, FaceA.spring(t - q.born, response: 0.55, damping: 0.62))
    }

    private func drawHaze(_ g: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width, h = size.height
        let c1 = CGPoint(x: w * (0.28 + 0.06 * sin(t / 23)), y: h * (0.3 + 0.08 * cos(t / 29)))
        let c2 = CGPoint(x: w * (0.74 + 0.05 * cos(t / 31)), y: h * (0.72 + 0.07 * sin(t / 27)))
        let rad = max(w, h) * 0.55
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [FaceA.lavender.color(0.075), .clear]), center: c1, startRadius: 0, endRadius: rad))
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [FaceA.peach.color(0.06), .clear]), center: c2, startRadius: 0, endRadius: rad))
    }

    private func drawTrail(_ g: inout GraphicsContext, _ q: Puck, r: Double, t: Double) {
        let n = q.trailLen
        var path = Path()
        var length = 0.0
        var prev = q.p
        path.move(to: CGPoint(x: q.p.x, y: q.p.y))
        // Three nested strokes (long+thin → short+wide) give a tapered comet with round joins,
        // so a fold at a bounce stays soft instead of turning into a shard.
        let cut1 = n / 3, cut2 = (n * 2) / 3
        var p1 = Path(), p2 = Path()
        for k in 0..<n {
            let pt = q.trail[(q.trailHead - k + Self.trailCount) % Self.trailCount]
            length += simd_length(pt - prev)
            prev = pt
            let cg = CGPoint(x: pt.x, y: pt.y)
            path.addLine(to: cg)
            if k == cut1 { p1 = path }
            if k == cut2 { p2 = path }
        }
        guard length > r * 0.3 else { return }
        let rgb = q.spec.isMark ? FaceA.lavender : FaceA.stateRGB(q.spec.state)
        let head = CGPoint(x: q.p.x, y: q.p.y)
        let strength = q.spec.state == .working || q.spec.isMark ? 0.11 : 0.06
        let shading = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [rgb.color(strength), rgb.color(strength * 0.4), .clear]),
            center: head, startRadius: r * 0.5, endRadius: max(r, length * 0.95))
        g.stroke(path, with: shading, style: StrokeStyle(lineWidth: r * 0.55, lineCap: .round, lineJoin: .round))
        if !p2.isEmpty { g.stroke(p2, with: shading, style: StrokeStyle(lineWidth: r * 1.05, lineCap: .round, lineJoin: .round)) }
        if !p1.isEmpty { g.stroke(p1, with: shading, style: StrokeStyle(lineWidth: r * 1.6, lineCap: .round, lineJoin: .round)) }
    }

    private func drawGlow(_ g: inout GraphicsContext, _ q: Puck, r: Double, u: Double, t: Double, a: Double, panic: Bool) {
        let c = CGPoint(x: q.p.x, y: q.p.y)
        func circle(_ rad: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)) }
        let ringR = r * 1.17
        let lw = max(1, 2.3 * u)
        var rgb = q.spec.isMark ? FaceA.lavender : FaceA.stateRGB(q.spec.state)
        if panic { rgb = FaceA.red }
        let pulse = 0.5 + 0.5 * sin(t * 2 * .pi / 1.6)

        // Soft halo.
        let glowA: Double = switch q.spec.state {
        case .needsYou: 0.22 + 0.3 * pulse
        case .working: 0.24
        case .finished: 0.16
        case .error: 0.2
        case .idle: q.spec.isMark ? 0.26 : 0.06
        }
        if q.spec.isMark {
            g.fill(circle(r * 2.9), with: .radialGradient(Gradient(colors: [FaceA.lavender.color(glowA * a), FaceA.peach.color(glowA * 0.4 * a), .clear]),
                                                         center: c, startRadius: r * 0.5, endRadius: r * 2.9))
        } else {
            g.fill(circle(r * 2.6), with: .radialGradient(Gradient(colors: [rgb.color(glowA * a), .clear]),
                                                         center: c, startRadius: r * 0.6, endRadius: r * 2.6))
        }

        switch q.spec.state {
        case .working where !q.spec.isMark:
            g.stroke(circle(ringR), with: .color(rgb.color(0.12 * a)), lineWidth: lw)
            // Rotating comet arc: one stroke with a conic fade (bright head, tail fading out).
            let head = t * 2 * .pi * 0.7 + Double(FaceA.hash(q.spec.id) % 628) / 100
            let tail = head - Self.cometSpan
            var arc = Path()
            arc.addArc(center: c, radius: ringR, startAngle: .radians(tail), endAngle: .radians(head), clockwise: false)
            g.stroke(arc, with: .conicGradient(Self.cometGradient(rgb, a), center: c, angle: .radians(tail)),
                     style: StrokeStyle(lineWidth: lw, lineCap: .round))
        case .needsYou:
            g.stroke(circle(ringR), with: .color(rgb.color((0.35 + 0.4 * pulse) * a)), lineWidth: lw * 1.1)
            // Sonar ping.
            for k in 0..<2 {
                let p = (t / 1.6 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
                let rr = ringR + p * r * 1.1
                g.stroke(circle(rr), with: .color(rgb.color(0.55 * pow(1 - p, 1.8) * a)), lineWidth: lw * (1 - p * 0.5))
            }
        case .finished:
            g.stroke(circle(ringR), with: .color(rgb.color(0.7 * a)), lineWidth: lw)
        case .error:
            let flicker = 0.6 + 0.4 * (sin(t * 9) > 0.6 ? 0.3 : 1)
            g.stroke(circle(ringR), with: .color(rgb.color(0.75 * flicker * a)), lineWidth: lw)
        default:
            if q.spec.isMark {
                // A slowly rotating lavender→peach ring.
                let rot = t * 0.35
                g.stroke(circle(ringR), with: .conicGradient(
                    Gradient(colors: [FaceA.lavender.color(0.9 * a), FaceA.peach.color(0.9 * a), FaceA.lavender.color(0.15 * a), FaceA.lavender.color(0.9 * a)]),
                    center: c, angle: .radians(rot)), lineWidth: lw)
            } else {
                g.stroke(circle(ringR), with: .color(rgb.color(0.28 * a)), lineWidth: lw * 0.8)
            }
        }
    }

    /// Angular length of the working comet (radians).
    static let cometSpan = 1.93

    /// The comet's conic fade, starting at its tail: alpha 0.95·(1 − d/1.92)^1.6 at angular distance
    /// d behind the head (the old 12 overlapping segments read about that bright), held a little
    /// past the head for the round cap, clear again before the seam.
    static func cometGradient(_ rgb: FaceA.RGB, _ a: Double) -> Gradient {
        let full = 2 * Double.pi
        var stops: [Gradient.Stop] = []
        let n = 10
        for j in 0...n {
            let d = cometSpan * (1 - Double(j) / Double(n))
            let k = max(0, 1 - d / 1.92)
            stops.append(.init(color: rgb.color(0.95 * pow(k, 1.6) * a), location: (cometSpan - d) / full))
        }
        let headLoc = cometSpan / full
        stops.append(.init(color: rgb.color(0.95 * a), location: headLoc + 0.04))
        stops.append(.init(color: rgb.color(0), location: headLoc + 0.08))
        return Gradient(stops: stops)
    }

    private func drawFlourish(_ g: inout GraphicsContext, _ fl: Flourish, t: Double, u: Double, r: Double, preview: Bool) {
        let age = t - fl.born
        guard age >= 0 else { return }
        // A quick flash of silicon light in the corner itself.
        let flash = exp(-age * 4.5)
        if flash > 0.02 {
            let fr = (preview ? 120 : 300) * u * (0.6 + 0.4 * FaceA.easeOutCubic(age * 2))
            let c = CGPoint(x: fl.corner.x, y: fl.corner.y)
            var l = g
            l.blendMode = .plusLighter
            l.fill(Path(ellipseIn: CGRect(x: c.x - fr, y: c.y - fr, width: fr * 2, height: fr * 2)), with: .radialGradient(
                Gradient(colors: [FaceA.lavender.color(0.55 * flash), FaceA.peach.color(0.22 * flash), .clear]),
                center: c, startRadius: 0, endRadius: fr))
        }
        let s = FaceA.spring(age, response: 0.5, damping: 0.55)
        let fade = 1 - FaceA.smoothstep(1.5, 2.35, age)
        // Where `cornerHit` put the words, drifting a little further out.
        let dist = fl.base + (preview ? 8 : 26) * u * FaceA.easeOutCubic(age / 2.2)
        let pos = CGPoint(x: fl.p.x + fl.axis.x * dist, y: fl.p.y + fl.axis.y * dist)
        let label = fl.count > 1 ? "corner! ×\(fl.count)" : "corner!"
        var text = g.resolve(Text(label).font(Theme.allo((preview ? 20 : 30) * u, .semibold)))
        text.shading = .linearGradient(FaceA.siliconGradient, startPoint: CGPoint(x: pos.x - 70 * u, y: pos.y),
                                       endPoint: CGPoint(x: pos.x + 70 * u, y: pos.y))
        var c = g
        c.opacity = fade
        c.translateBy(x: pos.x, y: pos.y)
        c.rotate(by: .degrees(-6))
        c.scaleBy(x: s, y: s)
        c.draw(text, at: .zero, anchor: .center)
    }
}

// MARK: - Symbols

/// The puck body: provider mark (or the Silicon mark, or a Silicon's avatar) with a state badge.
/// Equatable, so the per-frame symbol list only re-renders a puck when its spec changes.
struct BouncePuckDisc: View, Equatable {
    let spec: BounceSpec
    let radius: CGFloat
    let unit: CGFloat

    var body: some View {
        let d = radius * 2
        // A Silicon's avatar carries the TOS badge at its top-trailing corner, so its state badge
        // moves to the bottom-trailing corner.
        let silicon = spec.identity != nil && !spec.isMark
        ZStack(alignment: silicon ? .bottomTrailing : .topTrailing) {
            if spec.isMark {
                FaceASiliconMark(size: d)
            } else {
                FaceAgentMark(provider: spec.provider, identity: spec.identity, size: d, siliconScale: 0.82)
            }
            if let badge {
                ZStack {
                    Circle().fill(Theme.stateColor(spec.state))
                    Image(systemName: badge)
                        .font(.system(size: d * 0.17, weight: .heavy))
                        .foregroundStyle(Theme.Night.background)
                }
                .frame(width: d * 0.34, height: d * 0.34)
                .overlay(Circle().strokeBorder(Theme.Night.background, lineWidth: max(1.5, d * 0.035)))
                .offset(x: d * 0.04, y: silicon ? d * 0.04 : -d * 0.04)
            }
        }
        .frame(width: d, height: d)
    }

    private var badge: String? {
        switch spec.state {
        case .finished: "checkmark"
        case .needsYou: "exclamationmark"
        case .error: "xmark"
        default: nil
        }
    }
}

/// The title pill under a puck.
struct BouncePuckLabel: View, Equatable {
    let spec: BounceSpec
    let unit: CGFloat

    var body: some View {
        let fs = max(9, 13 * unit)
        HStack(spacing: 6 * unit) {
            if !spec.isMark {
                Circle().fill(Theme.stateColor(spec.state)).frame(width: 6 * unit, height: 6 * unit)
            }
            Text(spec.title)
                .font(Theme.allo(fs, .medium))
                .foregroundStyle(spec.isMark ? Theme.Night.secondary : Theme.Night.foreground.opacity(0.94))
            if let s = stateWord {
                Text(s)
                    .font(Theme.allo(fs, .medium))
                    .foregroundStyle(Theme.stateColor(spec.state))
            }
        }
        .tracking(Theme.tracking(fs))
        .lineLimit(1)
        .padding(.horizontal, 11 * unit)
        .padding(.vertical, 5.5 * unit)
        .background(Capsule(style: .continuous).fill(Color(hex: "141414").opacity(0.86)))
        .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .fixedSize()
    }

    private var stateWord: String? {
        guard !spec.isMark else { return nil }
        switch spec.state {
        case .needsYou: return "· Needs you"
        case .finished: return "· Done"
        case .error: return "· Error"
        case .idle: return "· Idle"
        case .working: return nil
        }
    }
}

/// A huge, barely-there clock behind the pucks. A Canvas symbol keyed on the minute, so it lays
/// out once a minute; the face draws it with a slow burn-in drift.
struct BounceClockWatermark: View, Equatable {
    let minute: Date
    let unit: CGFloat

    var body: some View {
        Text(minute, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
            .font(Theme.allo(230 * unit, .thin))
            .monospacedDigit()
            .tracking(-6 * unit)
            .foregroundStyle(.white.opacity(0.05))
            .fixedSize()
    }
}
