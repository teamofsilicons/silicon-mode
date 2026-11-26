import SwiftUI
import AppKit
import SiliconModeKit

/// Values that replace live model state (snapshot harness / previews).
struct SiliconModePreview {
    var sessions: [AgentSession] = SampleAgents.sessions
    var graceRemaining: Double? = 42
    var graceTotal: Double = 60
    var locked = false
    var unlockPresented = false
    var panicking = false
    var panicStyleID: String?
    var angle: Double? = 62
    var faceID: String?
    /// Furniture data (nil: `sessions` with the default furniture).
    var furniture: FurnitureSource?
    var furnitureHidden = false
    var questionsPeek = false

    /// What the furniture layer draws.
    var furnitureSource: FurnitureSource {
        var f = furniture ?? FurnitureSource(sessions: sessions)
        f.settings.furnitureHidden = furnitureHidden
        f.questionsPeek = questionsPeek
        return f
    }
}

/// Silicon Mode on one display as a single SwiftUI view: the face stage under the top stage.
/// Snapshots and previews use this; the live overlay hosts the two stages in separate hosting
/// views of the same window (`OverlayPanel.hostLayered`), so a face frame never re-renders the
/// furniture and chrome, and furniture changes never re-render the face.
struct SiliconModeRootView: View {
    let stage: OverlayStage
    let displayID: CGDirectDisplayID
    var preview: SiliconModePreview?

    var body: some View {
        ZStack {
            SiliconModeFaceStage(stage: stage, displayID: displayID, preview: preview)
            SiliconModeTopStage(stage: stage, displayID: displayID, preview: preview)
        }
    }
}

// MARK: - Face stage (bottom host)

/// The opaque base and the face inside the enter shockwave; scaled, blurred and dimmed behind the
/// unlock sheet. Purely visual (never hit-tested).
///
/// The face pauses while it can't be seen properly (under the unlock sheet, during panic) and
/// runs at about 10 frames per second on displays other than the focused or built-in one.
///
/// The face's run state (simulation, clocks) lives here, above the entrance effect, so the face
/// carries on unchanged when the effect comes and goes (see `EnterTransition`, `FaceRuns`).
struct SiliconModeFaceStage: View {
    @Environment(AppModel.self) private var model
    let stage: OverlayStage
    let displayID: CGDirectDisplayID
    var preview: SiliconModePreview?

    @State private var runs = FaceRuns()

    private var isPanicking: Bool { preview?.panicking ?? model.isPanicking }
    private var unlockHere: Bool {
        if let p = preview { return p.unlockPresented }
        return model.unlockPresented && stage.focusedDisplay == displayID
    }
    private var exiting: Bool { stage.exitStartedAt != nil }
    /// The opaque base is up once the entrance wave has passed and until the exit starts.
    private var baseOpaque: Bool { preview != nil || (stage.enterStartedAt != nil && !exiting) }
    private var panicStyleID: String { preview?.panicStyleID ?? model.settings.panicStyleID }

    var body: some View {
        ZStack {
            // Opaque base: nothing behind Silicon Mode (the user's desktop) may ever show through,
            // even while the face is scaled/blurred behind the unlock sheet. Fades in with the
            // entrance and out with the exit so the shockwave still reveals the face.
            Theme.Night.background
                .opacity(baseOpaque ? 1 : 0)
                .animation(baseOpaque ? .easeIn(duration: 0.35).delay(1.0) : .easeOut(duration: 0.2), value: baseOpaque)

            EnterTransition(enterStartedAt: stage.enterStartedAt, exitStartedAt: stage.exitStartedAt) {
                ZStack {
                    Theme.Night.background
                    SiliconModeFaceLayer(preview: preview,
                                         questionsPeek: preview?.questionsPeek ?? stage.questionsPeek,
                                         paused: unlockHere || isPanicking,
                                         fullRate: preview != nil || stage.focusedDisplay == displayID
                                            || CGDisplayIsBuiltin(displayID) != 0)
                }
                .modifier(PanicGlitchEffect(active: isPanicking && panicStyleID == "glitch"))
            }
            .environment(\.faceRuns, runs)
            .environment(\.faceObstacles, FaceObstacles.display(displayID))
            .scaleEffect(unlockHere ? 0.965 : 1)
            .blur(radius: unlockHere ? 22 : 0)
            .overlay { Color.black.opacity(unlockHere ? 0.42 : 0) }
            .animation(.spring(duration: 0.5, bounce: 0.1), value: unlockHere)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// The selected face. Its inputs are compared as one value, so settings or model changes that
/// don't concern the face (furniture, grace seconds…) don't re-render it.
private struct SiliconModeFaceLayer: View {
    @Environment(AppModel.self) private var model
    var preview: SiliconModePreview?
    var questionsPeek: Bool
    var paused: Bool
    var fullRate: Bool

    var body: some View {
        let s = model.settings
        let descriptor = FaceRegistry.face(preview?.faceID ?? s.faceID)
        let interval = 1.0 / max(15, s.faceFrameRate)
        let sessions = preview?.sessions ?? model.faceSessions
        // The furniture over the face: the pieces FurnitureLayer draws.
        let pieces = FurnitureLayer.shownPieces(settings: preview?.furnitureSource.settings ?? s, peek: questionsPeek,
                                                hasQuestions: sessions.contains { !$0.pendingQuestions.isEmpty })
        FaceLayerContent(input: FaceLayerInput(
            faceID: descriptor.id,
            sessions: sessions,
            options: descriptor.resolvedOptions(s.faceOptions[descriptor.id]),
            showClock: s.showClock,
            isPanicking: preview?.panicking ?? model.isPanicking,
            // Other displays (not focused, not built in) show the face at about 10 frames per second.
            frameInterval: fullRate ? interval : max(interval, 0.1),
            paused: paused,
            furniture: FaceFurniture(pieces)))
        .equatable()
        .id(descriptor.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct FaceLayerInput: Equatable, Sendable {
    var faceID: String
    var sessions: [AgentSession]
    var options: [String: FaceOptionValue]
    var showClock: Bool
    var isPanicking: Bool
    var frameInterval: Double
    var paused: Bool
    var furniture: FaceFurniture
}

private struct FaceLayerContent: View, Equatable {
    let input: FaceLayerInput

    nonisolated static func == (a: Self, b: Self) -> Bool { a.input == b.input }

    var body: some View {
        let i = input
        FaceRegistry.face(i.faceID).make(FaceContext(
            sessions: i.sessions,
            counts: AgentCounts(i.sessions),
            options: i.options,
            showClock: i.showClock,
            isPreview: false,
            isPanicking: i.isPanicking,
            frameInterval: i.frameInterval,
            paused: i.paused,
            furniture: i.furniture))
    }
}

// MARK: - Top stage (top host)

/// Everything above the face: furniture, chrome, the unlock sheet and panic. Transparent; empty
/// space isn't hit-testable.
struct SiliconModeTopStage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stage: OverlayStage
    let displayID: CGDirectDisplayID
    var preview: SiliconModePreview?

    @State private var chromeIn: Bool
    /// Where this layer's furniture tells the face it sits (see `FaceObstacles`).
    @State private var obstacleWriter: FaceObstacleWriter

    init(stage: OverlayStage, displayID: CGDirectDisplayID, preview: SiliconModePreview? = nil) {
        self.stage = stage
        self.displayID = displayID
        self.preview = preview
        let settledAlready = stage.enterStartedAt.map { Date().timeIntervalSince($0) > 0.9 } ?? true
        _chromeIn = State(initialValue: settledAlready && stage.exitStartedAt == nil)
        _obstacleWriter = State(initialValue: .make(display: displayID))
    }

    private var isPanicking: Bool { preview?.panicking ?? model.isPanicking }
    private var unlockHere: Bool {
        if let p = preview { return p.unlockPresented }
        return model.unlockPresented && stage.focusedDisplay == displayID
    }
    private var exiting: Bool { stage.exitStartedAt != nil }
    private var chromeShown: Bool { chromeIn && !exiting }

    private struct EntryKey: Equatable { var enter: Date?; var exit: Date? }

    var body: some View {
        ZStack {
            // Furniture and chrome rise in with the entrance. Under the unlock sheet they only fade
            // (no blur or offset over full-screen glass while the sheet springs in).
            FurnitureLayer(preview: preview?.furnitureSource, stage: preview == nil ? stage : nil)
                .environment(\.faceObstacleWriter, obstacleWriter)
                .modifier(OverlayChromeEntrance(shown: chromeShown, rise: 18))
                .opacity(unlockHere ? 0 : 1)
                .allowsHitTesting(!unlockHere)

            // The chrome's corners are obstacles for the face too (pucks and labels stay clear).
            ChromeObstacleBands()
                .environment(\.faceObstacleWriter, obstacleWriter)

            SiliconModeChrome(stage: stage, displayID: displayID, preview: preview)
                .modifier(OverlayChromeEntrance(shown: chromeShown))
                .opacity(unlockHere ? 0 : 1)
                .allowsHitTesting(!unlockHere)

            // Unlock sheet.
            if unlockHere {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(Theme.Motion.slow) { model.unlockPresented = false } }
                // The card pops itself in (scale, rise, sharpen); the full-screen layer only fades.
                UnlockView()
                    .transition(.opacity)
                    .zIndex(2)
            }

            if isPanicking {
                PanicView(styleID: preview?.panicStyleID, running: preview.map { AgentCounts($0.sessions).running })
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
                    .zIndex(3)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.22), value: unlockHere)
        .animation(.easeOut(duration: 0.25), value: isPanicking)
        .animation(.spring(duration: 0.6, bounce: 0.18), value: chromeIn)
        .animation(.easeIn(duration: 0.18), value: exiting)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .task(id: EntryKey(enter: stage.enterStartedAt, exit: stage.exitStartedAt)) { await runChromeEntrance() }
        .onChange(of: model.unlockPresented) { _, presented in
            // The display that owns focus brings its window key so the PIN pad gets the keyboard.
            guard presented, preview == nil, stage.focusedDisplay == displayID else { return }
            model.overlay.focus(display: displayID)
        }
    }

    /// The bands along the bottom edge that the chrome's controls (trailing) and lid-angle readout
    /// (leading) sit in: the furniture keeps out of them (`FurnitureMetrics.bottomInset`), and so
    /// does the face. Invisible and never hit-tested.
    private struct ChromeObstacleBands: View {
        var body: some View {
            let m = FurnitureMetrics.self
            ZStack {
                Color.clear
                    .frame(width: m.trailingWidth + m.margin, height: m.bottomInset(leading: false))
                    .modifier(FaceObstacleReport(id: "chrome.controls"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                Color.clear
                    .frame(width: 110, height: m.bottomInset(leading: true) - 14)
                    .modifier(FaceObstacleReport(id: "chrome.angle"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func runChromeEntrance() async {
        guard preview == nil else { return }
        if stage.exitStartedAt != nil { return }
        guard let e = stage.enterStartedAt else { chromeIn = true; return }
        // Chrome arrives as the shockwave passes the lower half of the screen.
        let delay = (reduceMotion ? 0.25 : 0.62) - Date().timeIntervalSince(e)
        if delay > 0 {
            chromeIn = false
            try? await Task.sleep(for: .seconds(delay))
            if Task.isCancelled { return }
        }
        chromeIn = true
    }
}
