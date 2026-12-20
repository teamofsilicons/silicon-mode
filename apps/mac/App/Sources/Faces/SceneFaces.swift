import SwiftUI
import SiliconModeKit

/// Each face owns its simulation. Metal programs and generated surfaces can be shared across displays.
enum SceneKind: String, CaseIterable {
    case koi, embers, nightShift, bounce, desk, orbit

    var asset: String { "SM" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var id: String { self == .nightShift ? "night-shift" : rawValue }

    var descriptor: FaceDescriptor {
        let motion = FaceOptionSpec(key: "speed", label: "Speed",
                                    kind: .slider(min: 0.25, max: 3, step: 0.05, default: 1))
        let names = FaceOptionSpec(key: "titles", label: "Show titles", kind: .toggle(default: true))
        let title: String, summary: String, options: [FaceOptionSpec]
        switch self {
        case .koi:
            title = "Koi"
            summary = "A summer pond. Each action sends a ripple across the water."
            options = [motion, .init(key: "petals", label: "Drifting petals", kind: .toggle(default: true)), names]
        case .embers:
            title = "Embers"
            summary = "A night by the lake. The more agents working, the brighter the fire."
            options = [.init(key: "meteors", label: "Shooting stars", kind: .toggle(default: true)), names]
        case .nightShift:
            title = "Night Shift"
            summary = "Each room has a desktop and a session title. The blinds close when work finishes."
            options = [.init(key: "rain", label: "Evening rain", kind: .toggle(default: true)), names]
        case .bounce:
            title = "Bounce"
            summary = "Watch agents ricochet across a curved CRT and leave a phosphor afterglow."
            options = [motion, .init(key: "trails", label: "Phosphor trails", kind: .toggle(default: true)), names,
                       .init(key: "size", label: "Puck size", kind: .choice(options: [
                        ("small", "Small"), ("medium", "Medium"), ("large", "Large")], default: "medium")),
                       .init(key: "scanlines", label: "Scan lines", kind: .toggle(default: true))]
        case .desk:
            title = "Desk"
            summary = "A lamp, a cup of coffee and a live terminal for each session."
            options = [.init(key: "room", label: "Light", kind: .choice(options: [
                ("night", "Night"), ("dusk", "Dusk"), ("studio", "Studio")], default: "dusk")),
                       .init(key: "monitorText", label: "Show recent activity", kind: .toggle(default: true))]
        case .orbit:
            title = "Orbit"
            summary = "Each agent traces its own orbit around a distant gas giant."
            options = [motion, .init(key: "tilt", label: "Tilt", kind: .slider(min: 0, max: 80, step: 1, default: 66)),
                       .init(key: "trails", label: "Orbital paths", kind: .toggle(default: true)),
                       .init(key: "starfield", label: "Starfield", kind: .toggle(default: true)), names]
        }
        return FaceDescriptor(id: id, name: title, summary: summary, options: options) { context in
            AnyView(SceneFace(kind: self, context: context))
        }
    }
}

struct SceneFace: View {
    let kind: SceneKind
    let context: FaceContext
    var fixedTime: Double?
    @State private var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model

    var body: some View {
        let revision = context.sessions.contains(where: { $0.identity != nil }) ? model.avatars.revision : 0
        ZStack {
            Color.black
            if SnapshotHarness.isRendering {
                GeometryReader { proxy in
                    let size = proxy.size
                    let frame = SceneRenderer.snapshot(kind, context: context, size: size,
                                                       time: SnapshotHarness.time ?? fixedTime ?? 4)
                    if let frame {
                        Image(decorative: frame, scale: 2).resizable()
                    }
                }
            } else if SceneDevice.shared != nil && !failed {
                SceneSurface(kind: kind, context: context, revision: revision, reduceMotion: reduceMotion, failed: $failed)
                    .id(kind)
            } else {
                // Remote or virtual sessions may offer no Metal device.
                ClockFaceView(ctx: context)
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.descriptor.name)
        .accessibilityValue(context.sessions.map {
            let name = $0.identity?.name ?? ProviderCatalog.info(for: $0.provider).name
            let session = kind == .desk || ((kind == .nightShift || kind == .bounce) && context.bool("titles", true))
            let title = session && $0.identity == nil ? FaceA.title($0, max: 32) : nil
            return [name, title, $0.state.label, $0.subagentSummary].compactMap { $0 }.joined(separator: ", ")
        }.joined(separator: ". "))
    }
}
