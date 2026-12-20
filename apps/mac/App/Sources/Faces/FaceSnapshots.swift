import SwiftUI
import SiliconModeKit

/// Snapshot-harness entries for the six scenes, legacy faces and provider marks
/// (see App/SnapshotHarness.swift). Each face renders at a few fixed moments so the
/// output is deterministic; `--time` overrides the fixed moment.
@MainActor
enum FaceSnapshots {
    static var items: [SnapshotItem] {
        scenes + bounce + orbit + clock + marks + silicon
    }

    private static var scenes: [SnapshotItem] {
        SceneKind.allCases.flatMap { kind in
            [("sample", SampleAgents.sessions), ("solo", [FaceBSamples.working(0)]),
             ("active", [0, 1, 3].map { FaceBSamples.working($0) }), ("team", FaceBSamples.team),
             ("busy", (0..<6).map { FaceBSamples.working($0) }), ("empty", []),
             ("crowd", FaceBSamples.crowd), ("identities", FaceASamples.silicons)].map { name, sessions in
                SnapshotItem(id: "scene-\(kind.id)-\(name)") {
                    FaceSnapshotsB.face(kind.descriptor, sessions)
                }
            }
        }
    }

    /// Silicon avatars (monogram + TOS badge in snapshots) on every face.
    private static var silicon: [SnapshotItem] {
        let s = FaceASamples.silicons
        return [
            SnapshotItem(id: "face-bounce-silicon", view: { AnyView(SceneFace(kind: .bounce, context: ctx(s), fixedTime: 4)) }),
            SnapshotItem(id: "face-orbit-silicon", view: { AnyView(SceneFace(kind: .orbit, context: ctx(s), fixedTime: 6)) }),
            SnapshotItem(id: "face-clock-silicon", view: { AnyView(ClockFaceView(ctx: ctx(s), fixedTime: 2)) }),
        ]
    }

    private static let preview = CGSize(width: 320, height: 200)

    private static func ctx(_ sessions: [AgentSession], preview: Bool = false, showClock: Bool = true,
                            options: [String: FaceOptionValue] = [:], panic: Bool = false) -> FaceContext {
        FaceContext(sessions: sessions, counts: AgentCounts(sessions), options: options, showClock: showClock,
                    isPreview: preview, isPanicking: panic).withoutQuestions
    }

    private static var bounce: [SnapshotItem] {
        [
            SnapshotItem(id: "face-bounce", view: { AnyView(SceneFace(kind: .bounce, context: ctx(SampleAgents.sessions), fixedTime: 3.2)) }),
            SnapshotItem(id: "face-bounce-corner", view: {
                AnyView(SceneFace(kind: .bounce, context: ctx(SampleAgents.sessions), fixedTime: 5.9))
            }),
            SnapshotItem(id: "face-bounce-many", view: {
                AnyView(SceneFace(kind: .bounce, context: ctx(FaceASamples.sessions, options: ["size": .string("small")]), fixedTime: 21))
            }),
            SnapshotItem(id: "face-bounce-large-notrails", view: {
                AnyView(SceneFace(kind: .bounce, context: ctx(SampleAgents.sessions, options: ["size": .string("large"), "trails": .bool(false)]),
                                       fixedTime: 12))
            }),
            SnapshotItem(id: "face-bounce-empty", view: { AnyView(SceneFace(kind: .bounce, context: ctx([]), fixedTime: 2.5)) }),
            SnapshotItem(id: "face-bounce-empty-corner", view: { AnyView(SceneFace(kind: .bounce, context: ctx([]), fixedTime: 6.3)) }),
            SnapshotItem(id: "face-bounce-panic", view: {
                AnyView(SceneFace(kind: .bounce, context: ctx(SampleAgents.sessions, panic: true), fixedTime: 9))
            }),
            SnapshotItem(id: "face-bounce-preview", size: preview, view: {
                AnyView(SceneFace(kind: .bounce, context: ctx(SampleAgents.sessions, preview: true), fixedTime: 4))
            }),
        ]
    }

    private static var orbit: [SnapshotItem] {
        [
            SnapshotItem(id: "face-orbit", view: { AnyView(SceneFace(kind: .orbit, context: ctx(SampleAgents.sessions), fixedTime: 4)) }),
            SnapshotItem(id: "face-orbit-many", view: { AnyView(SceneFace(kind: .orbit, context: ctx(FaceASamples.sessions), fixedTime: 37)) }),
            SnapshotItem(id: "face-orbit-flat", view: {
                AnyView(SceneFace(kind: .orbit, context: ctx(FaceASamples.sessions, showClock: false, options: ["tilt": .number(30)]), fixedTime: 12))
            }),
            SnapshotItem(id: "face-orbit-empty", view: { AnyView(SceneFace(kind: .orbit, context: ctx([]), fixedTime: 9)) }),
            SnapshotItem(id: "face-orbit-panic", view: {
                AnyView(SceneFace(kind: .orbit, context: ctx(SampleAgents.sessions, panic: true), fixedTime: 7))
            }),
            SnapshotItem(id: "face-orbit-preview", size: preview, view: {
                AnyView(SceneFace(kind: .orbit, context: ctx(SampleAgents.sessions, preview: true), fixedTime: 6))
            }),
        ]
    }

    private static var clock: [SnapshotItem] {
        [
            SnapshotItem(id: "face-clock", view: { AnyView(ClockFaceView(ctx: ctx(SampleAgents.sessions), fixedTime: 0.5)) }),
            SnapshotItem(id: "face-clock-roll", view: {
                AnyView(ClockFaceView(ctx: ctx(FaceASamples.sessions, options: ["use24h": .bool(false)]), fixedTime: 8.12))
            }),
            SnapshotItem(id: "face-clock-minimal", view: {
                AnyView(ClockFaceView(ctx: ctx(SampleAgents.sessions, options: ["style": .string("minimal"), "use24h": .bool(true)]), fixedTime: 30))
            }),
            SnapshotItem(id: "face-clock-flap", view: {
                AnyView(ClockFaceView(ctx: ctx(SampleAgents.sessions, options: ["style": .string("flap"), "use24h": .bool(true)]), fixedTime: 5))
            }),
            SnapshotItem(id: "face-clock-flap-flip", view: {
                AnyView(ClockFaceView(ctx: ctx(FaceASamples.sessions, options: ["style": .string("flap"), "use24h": .bool(true)]), fixedTime: 8.18))
            }),
            SnapshotItem(id: "face-clock-flap-flip2", view: {
                AnyView(ClockFaceView(ctx: ctx(FaceASamples.sessions, options: ["style": .string("flap"), "use24h": .bool(true)]), fixedTime: 8.42))
            }),
            SnapshotItem(id: "face-clock-empty", view: { AnyView(ClockFaceView(ctx: ctx([]), fixedTime: 3.3)) }),
            SnapshotItem(id: "face-clock-preview", size: preview, view: {
                AnyView(ClockFaceView(ctx: ctx(SampleAgents.sessions, preview: true), fixedTime: 2))
            }),
        ]
    }

    private static var marks: [SnapshotItem] {
        [
            SnapshotItem(id: "provider-marks", size: CGSize(width: 1880, height: 1060), view: { AnyView(ProviderMarkSheet()) }),
        ]
    }
}

/// Every provider mark (each catalog provider, a few aliases and an unknown one) from 120 pt down to
/// 13 pt on the night background, plus small sizes on a light ground, for checking logos.
struct ProviderMarkSheet: View {
    static let providers: [String] = ProviderCatalog.known.map(\.id) + ["cursor-agent", "codex-cli", "agy", "zed", "mystery"]
    private static let columns = 8

    var body: some View {
        let rows = stride(from: 0, to: Self.providers.count, by: Self.columns).map {
            Array(Self.providers[$0..<min($0 + Self.columns, Self.providers.count)])
        }
        VStack(alignment: .leading, spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(alignment: .top, spacing: 14) {
                    ForEach(row, id: \.self) { p in cell(p) }
                }
            }
            HStack(spacing: 6) {
                ForEach(Self.providers, id: \.self) { p in
                    VStack(spacing: 6) {
                        ProviderMark(provider: p, size: 16)
                        ProviderMark(provider: p, size: 13)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "F2F2F2")))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Night.background)
    }

    private func cell(_ p: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                ProviderMark(provider: p, size: 120)
                VStack(alignment: .leading, spacing: 8) {
                    ProviderMark(provider: p, size: 56)
                    HStack(alignment: .bottom, spacing: 8) {
                        ProviderMark(provider: p, size: 28)
                        ProviderMark(provider: p, size: 13)
                    }
                }
            }
            Text(p).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(width: 214, alignment: .leading)
    }
}
