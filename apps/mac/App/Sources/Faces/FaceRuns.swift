import SwiftUI

// MARK: - Face run state

/// The running state of the face on one display (its simulation, clocks and start date), owned
/// above the entrance effect (`SiliconModeFaceStage`) instead of by the face's own view.
///
/// The entrance and exit wrap the face in an effect stack only while they play (a disabled layer
/// effect still draws every frame through a full-screen offscreen), so the face's view is rebuilt
/// when the entrance settles and when the exit starts. Its run state lives here, so a rebuilt face
/// carries on from the same frame: no puck respawns, no replayed seconds. One face at a time:
/// asking for another face's run state (the user picked a different face) starts it afresh.
@MainActor
final class FaceRuns {
    private var current: AnyObject?

    /// The run state of type `R`, made with `make` the first time (or after another face's).
    func run<R: AnyObject>(_ make: () -> R) -> R {
        if let r = current as? R { return r }
        let r = make()
        current = r
        return r
    }
}

extension EnvironmentValues {
    /// The display's face run state (nil outside Silicon Mode: Settings thumbnails, previews).
    @Entry var faceRuns: FaceRuns?
}

/// A face's run state: from the display's `FaceRuns` when there is one, otherwise owned by the
/// view itself (previews). Read it in `body`.
///
///     @FaceRun private var run = BounceRun()
@MainActor @propertyWrapper
struct FaceRun<R: AnyObject>: DynamicProperty {
    @Environment(\.faceRuns) private var runs
    @State private var local = LocalBox()
    private let make: () -> R

    init(wrappedValue: @autoclosure @escaping () -> R) {
        make = wrappedValue
    }

    var wrappedValue: R {
        if let runs { return runs.run(make) }
        if let r = local.value { return r }
        let r = make()
        local.value = r
        return r
    }

    /// Lazily holds a preview's own run state (nothing is made while the display's store exists).
    final class LocalBox {
        var value: R?
    }
}
