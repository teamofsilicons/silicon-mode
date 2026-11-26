import SwiftUI
import SiliconModeKit

// MARK: - Furniture as obstacles

/// Where the face furniture sits on one display, so the face can keep clear of it: Bounce's pucks
/// bounce off the panels, labels and decorations are placed beside them, Chomp's lanes make room.
///
/// The furniture layer and the face layer are sibling full-window hosting views of the same window,
/// so their coordinates match (window space, top-left origin). The furniture writes each placed
/// piece's frame here as it changes; faces read the rects during their own frame. Nothing here is
/// observed: a moving panel never re-renders the face, and a face frame never touches the furniture.
@MainActor
final class FaceObstacles {
    /// The obstacles of the display `id` (one shared object per display).
    static func display(_ id: CGDirectDisplayID) -> FaceObstacles {
        if let o = displays[id] { return o }
        let o = FaceObstacles()
        displays[id] = o
        return o
    }

    private static var displays: [CGDirectDisplayID: FaceObstacles] = [:]

    /// The furniture's frames, in window coordinates (empty while furniture is hidden).
    private(set) var rects: [CGRect] = []
    /// Bumped whenever `rects` changes, so a face can cache what it derives from them.
    private(set) var version = 0

    /// Each piece's frame and the view that reported it.
    private var frames: [String: (rect: CGRect, view: Int)] = [:]
    /// The furniture layer writing now. A newer layer (each entry builds its own) takes over and
    /// drops what an older one left behind.
    private var writer = 0

    /// Records (or, with nil, removes) piece `id`'s frame as reported by `view`. A piece moving
    /// between slots is a new view whose first report can come before the old view's last ones and
    /// its disappearance: the newest view (tokens only grow) owns the frame, and a removal only
    /// counts from the view that owns it.
    fileprivate func set(_ id: String, _ frame: CGRect?, view: Int, writer w: Int) {
        guard w >= writer else { return }
        if w > writer {
            writer = w
            frames.removeAll()
        }
        let r = frame.flatMap { f in f.isNull || f.isInfinite || f.width < 1 || f.height < 1 ? nil : f.integral }
        if let r {
            if let owner = frames[id]?.view, view < owner { return }
            guard frames[id]?.rect != r || frames[id]?.view != view else { return }
            let moved = frames[id]?.rect != r
            frames[id] = (r, view)
            guard moved else { return }
        } else {
            guard let old = frames[id], old.view == view else { return }
            frames[id] = nil
        }
        rects = frames.keys.sorted().compactMap { frames[$0]?.rect }
        version &+= 1
    }
}

/// What the furniture layer writes its frames with: the display's obstacles plus which layer
/// is writing.
struct FaceObstacleWriter {
    let obstacles: FaceObstacles
    let generation: Int

    /// A writer for a new furniture layer on `display` (newer than every earlier one).
    @MainActor
    static func make(display: CGDirectDisplayID) -> FaceObstacleWriter {
        nextGeneration += 1
        return FaceObstacleWriter(obstacles: .display(display), generation: nextGeneration)
    }

    @MainActor private static var nextGeneration = 0

    @MainActor
    func set(_ id: String, _ frame: CGRect?, view: Int) { obstacles.set(id, frame, view: view, writer: generation) }

    /// A distinct token for each reporting view.
    @MainActor
    static func nextView() -> Int {
        nextViewToken &+= 1
        return nextViewToken
    }

    @MainActor private static var nextViewToken = 0
}

extension EnvironmentValues {
    /// The furniture over this face (nil outside Silicon Mode).
    @Entry var faceObstacles: FaceObstacles?
    /// Where the furniture layer reports its pieces (nil outside Silicon Mode).
    @Entry var faceObstacleWriter: FaceObstacleWriter?
}

/// Reports a furniture piece's frame to the face beneath it (see `FaceObstacles`).
struct FaceObstacleReport: ViewModifier {
    let id: String
    @Environment(\.faceObstacleWriter) private var writer
    /// This view's token (see `FaceObstacles.set`).
    @State private var view = FaceObstacleWriter.nextView()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                writer?.set(id, frame, view: view)
            }
            .onDisappear { writer?.set(id, nil, view: view) }
    }
}

// MARK: - Geometry helpers

extension FaceObstacles {
    /// The obstacles grown by `margin` (breathing room around the glass).
    func rects(margin: CGFloat) -> [CGRect] {
        margin == 0 ? rects : rects.map { $0.insetBy(dx: -margin, dy: -margin) }
    }
}

extension Array where Element == CGRect {
    /// True if `r` overlaps any of these rects.
    func blocks(_ r: CGRect) -> Bool { contains { $0.intersects(r) } }
}

// MARK: - Which furniture is on screen

/// The kinds of furniture on screen over the face, so a face doesn't repeat what they already show
/// (Desk's monitors go ambient while the logs and question cards are up).
struct FaceFurniture: OptionSet, Hashable, Sendable {
    let rawValue: Int
    static let agents = FaceFurniture(rawValue: 1 << 0)
    static let logs = FaceFurniture(rawValue: 1 << 1)
    static let questions = FaceFurniture(rawValue: 1 << 2)

    init(rawValue: Int) { self.rawValue = rawValue }

    /// What `pieces` show. A minimised logs piece is only a strip of tabs: it doesn't count as
    /// showing the logs.
    init(_ pieces: [FurniturePiece], logsMinimized: (String) -> Bool = { _ in false }) {
        var f: FaceFurniture = []
        for p in pieces {
            switch p.kind {
            case .agents: f.insert(.agents)
            case .logs: if !logsMinimized(p.id) { f.insert(.logs) }
            case .questions: f.insert(.questions)
            case .clock, .system: break
            }
        }
        self = f
    }
}
