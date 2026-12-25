import Foundation
import Metal
import simd
import SiliconModeKit

/// Offline design checks. Exercises the same scene, event and GPU paths without starting
/// the menu bar app, monitoring agents or presenting a lock window.
@MainActor
enum SceneChecks {
    // --snapshot scene-benchmark <width> <height> <frames>
    // --snapshot scene-frames <width> <height> <frames> <id> [fps]  (raw BGRA to stdout)
    static func run(_ id: String, arguments: [String]) -> Bool {
        if id == "scene-motion" {
            checkMotion()
            return true
        }
        let movie = id == "scene-frames"
        guard movie || id == "scene-benchmark" else { return false }
        guard arguments.count >= (movie ? 4 : 3),
              let w = Int(arguments[0]), let h = Int(arguments[1]), let count = Int(arguments[2]),
              (64...8192).contains(w), (64...8192).contains(h), (1...36000).contains(count)
        else { return true }
        let fps = min(120, max(1, arguments.count > 4 ? Int(arguments[4]) ?? 60 : 60))
        for kind in SceneKind.allCases where !movie || kind.id == arguments[3] {
            var sessions = (0..<(movie ? 3 : 6)).map { FaceBSamples.working($0) }
            if movie { sessions[2] = FaceBSamples.working(3) }
            func context() -> FaceContext {
                let descriptor = kind.descriptor
                return FaceContext(sessions: sessions, counts: AgentCounts(sessions),
                                   options: descriptor.resolvedOptions(nil), showClock: true, isPreview: false,
                                   isPanicking: false).withoutQuestions
            }
            guard let renderer = SceneRenderer(kind, context: context()), let target = renderer.target(width: w, height: h)
            else { fatalError("Failed to initialize \(kind.id)") }
            var gpu = [Double]()
            var updates = [Double]()
            func refresh() {
                let before = ProcessInfo.processInfo.systemUptime
                renderer.update(context(), revision: 0)
                updates.append((ProcessInfo.processInfo.systemUptime - before) * 1000)
            }
            let size = w * h * 4
            let pixels = movie ? UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 64) : nil
            defer { pixels?.deallocate() }
            let base = FaceA.wallDate(now: Date(), fixed: 0)
            var outputClosed = false
            for frame in (movie ? 0 : -4)..<count {
                if outputClosed { break }
                autoreleasepool {
                    let seconds = Double(max(frame, 0)) / Double(fps)
                    if frame == fps || frame == fps * 3 {
                        let s = frame == fps ? 1 : 0
                        sessions[s].subagentIDs = FaceBSamples.team[1 - s].subagentIDs
                        sessions[s].recentEvents.append(AgentEvent(id: "tick\(s)", at: base.addingTimeInterval(seconds),
                                                                    kind: .tool, text: s == 1 ? "Testing image decoder" : "Running checks"))
                        refresh()
                    }
                    if frame == fps * 2 || frame == fps * 4 {
                        sessions[1].state = frame == fps * 2 ? .needsYou : .working
                        refresh()
                    }
                    if frame == fps * 5 {
                        sessions[2].state = .finished
                        refresh()
                    }
                    if frame == fps * 6 || frame == fps * 7 {
                        sessions[1].subagentIDs?.removeLast()
                        refresh()
                    }
                    if frame == fps * 8 {
                        sessions[1].state = .finished
                        sessions[1].subagentIDs = nil
                        refresh()
                    }
                    guard let command = renderer.encode(to: target, time: seconds, date: base.addingTimeInterval(seconds))
                    else { fatalError("Failed to encode \(kind.id)") }
                    command.commit()
                    command.waitUntilCompleted()
                    precondition(command.status == .completed, "Incomplete frame: \(String(describing: command.error))")
                    if frame >= 0 { gpu.append((command.gpuEndTime - command.gpuStartTime) * 1000) }
                    if let pixels {
                        target.getBytes(pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
                        let bytes = Data(bytesNoCopy: pixels, count: size, deallocator: .none)
                        // A frame grabber may intentionally close its pipe after one frame.
                        do { try FileHandle.standardOutput.write(contentsOf: bytes) }
                        catch { outputClosed = true }
                    }
                }
            }
            if !movie {
                gpu.sort()
                print("\(kind.id) \(w)x\(h) GPU ms", "p50", gpu[count/2], "p95", gpu[count * 95 / 100], "max", gpu.last!)
                if let peak = updates.max() {
                    print("\(kind.id) CPU session update ms", "max", peak, "across", updates.count, "updates")
                }
            }
        }
        return true
    }

    /// Deterministic geometry checks for the live renderer. Run with --snapshot scene-motion.
    private static func checkMotion() {
        typealias Point = PuckTable.Point
        let size = Point(1600, 1000)
        var solo = PuckTable()
        solo.layout(slots: [0], size: size, radius: 62)
        let first = solo.pucks[0]
        let hitTime = (solo.limit.y - first.center.y) / first.velocity.y
        solo.advance(hitTime + 0.125)
        let rebound = solo.pucks[0]
        precondition(abs(rebound.center.y - (solo.limit.y - 0.125 * first.velocity.y)) < 1e-8)
        precondition(rebound.velocity == Point(first.velocity.x, -first.velocity.y))
        precondition(rebound.impact.y + PuckTable.inset == size.y / 2)

        var pair = PuckTable()
        pair.layout(slots: [0, 1], size: size, radius: 62)
        let momentum = pair.pucks[0].velocity + pair.pucks[1].velocity
        pair.advance(2.4)
        precondition(pair.pucks[0].age < 1 && pair.pucks[1].age < 1)
        precondition(simd_length(pair.pucks[0].velocity + pair.pucks[1].velocity - momentum) < 1e-8)
        let saved = pair.pucks[1]
        pair.layout(slots: [1, 2, 3], size: size, radius: 62)
        precondition(pair.pucks[0].center == saved.center && pair.pucks[0].velocity == saved.velocity)

        var table = PuckTable()
        table.layout(slots: Array(0..<6), size: size, radius: 62)
        var coarse = table
        coarse.advance(7.5)
        for _ in 0..<450 { table.advance(1.0/60) }
        for (a,b) in zip(table.pucks,coarse.pucks) {
            precondition(simd_distance(a.center,b.center) < 1e-5)
            precondition(simd_distance(a.velocity,b.velocity) < 1e-5)
        }
        let energy = table.pucks.reduce(0.0) { $0 + simd_length_squared($1.velocity) }
        for frame in 0..<9000 {
            if frame % 500 == 0 {
                let wide = frame % 1000 == 0
                table.layout(slots: Array(0..<6), size: wide ? Point(2550,1000) : Point(1260,1230),
                             radius: wide ? 49.6 : 76.88)
            }
            table.advance(frame % 12 == 0 ? 0.45 : 1.0/60)
            let current = table.pucks.reduce(0.0) { $0 + simd_length_squared($1.velocity) }
            precondition(abs(current / energy - 1) < 1e-9)
            for (i,a) in table.pucks.enumerated() {
                precondition(abs(a.center.x) <= table.limit.x + 1e-6 && abs(a.center.y) <= table.limit.y + 1e-6)
                for b in table.pucks.dropFirst(i+1) {
                    precondition(simd_distance(a.center,b.center) >= 2 * table.radius - 1e-6)
                }
            }
        }
        print("Bounce passed wall, momentum, resize, energy, separation and frame-interval checks")
        let world = SceneWorld(.bounce)
        var context = FaceContext.sample
        context.sessions = FaceBSamples.crowd.map { s in
            var s = s
            s.state = .working
            s.subagentIDs = ["a", "b", "c", "d", "e"]
            return s
        }
        _ = world.reconcile(context)
        var quads: [SceneQuad] = []
        for frame in 0..<720 {
            let width = frame < 360 ? 1600 : 1260
            let f = world.frame(width: width, height: 1000, time: Double(frame)/30, date: .now, reduced: false, quads: &quads)
            precondition(f.stats.y == 6 && quads.count * MemoryLayout<SceneQuad>.stride <= 4096)
            let parents = quads.filter { $0.tag.x == 1 }
            let children = quads.filter { $0.tag.x == 2 }
            precondition(children.count == 24 && quads.last?.tag.x == 4)
            for child in children {
                let parent = parents[Int(child.tag.y)]
                let m = child.marker
                precondition(m.x == parent.rect.x && m.y == parent.rect.y)
                precondition(abs(m.z) < f.display.x/2 - 43 && abs(m.w) < f.display.y/2 - 43)
            }
        }
        context.sessions = [FaceBSamples.working(1)]
        _ = world.reconcile(context)
        _ = world.frame(width: 1260, height: 1000, time: 24, date: .now, reduced: true, quads: &quads)
        precondition(quads.count == 2 && quads[1].tag.x == 1)
        print("Bounce passed sub-agent attachment, capacity, bounds and removal checks")
        for tilt in stride(from: Float(0), through: 80, by: 4) {
            let scale = SatelliteOrbit.scale(size: SIMD2(1778,1000), tilt: tilt * .pi/180)
            for slot in 0..<6 {
                for i in 0..<250 {
                    let s = SatelliteOrbit(slot: slot, scale: scale, tilt: tilt * .pi/180, time: Double(i) * 0.21)
                    let q = s.projection
                    let u = SIMD2(cos(q.z),sin(q.z))
                    let x = dot(s.position,u)/q.x + q.w
                    let y = dot(s.position,SIMD2(-u.y,u.x))/q.y
                    precondition(abs(x*x + y*y - 1) < 1e-5)
                    precondition(abs(s.position.y) + s.radius < 500)
                    precondition(abs(s.position.x) + s.radius < 889)
                }
            }
        }
        print("Orbit passed 31,500 projected path and viewport checks")
    }
}
