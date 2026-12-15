import SwiftUI
import MetalKit
import QuartzCore
import SiliconModeKit

/// Each quad contains a physical object and its own label. Cache pipelines and generated
/// scenery across displays. Temporal state such as phosphor persistence belongs to one view.
@MainActor
final class SceneDevice {
    static let shared = SceneDevice()
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let library: MTLLibrary
    private var materials: [String: MTLTexture] = [:]
    private var programs: [String: MTLRenderPipelineState] = [:]
    // A second display can reuse the same upload without keeping a session's titles
    // or activity in a process-wide cache after the overlay closes.
    weak var lastLabelSource: SceneRenderer?

    private init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(),
              let lib = d.makeDefaultLibrary() else { return nil }
        device = d
        queue = q
        library = lib
    }

    func pipeline(_ name: String, vertex: String = "sceneVertex") throws -> MTLRenderPipelineState {
        if let p = programs[name] { return p }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = name
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: name)
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let p = try device.makeRenderPipelineState(descriptor: descriptor)
        programs[name] = p
        return p
    }

    /// The static geometry is drawn by Metal once. Only GPU memory holds this render.
    /// Use a small LRU so browsing every face does not pin every surface for the app's lifetime.
    private var recent: [String] = []
    func surface(_ kind: SceneKind) throws -> MTLTexture? {
        let name = "build" + kind.asset
        let size: (Int, Int)
        switch kind {
        case .bounce: return nil
        case .orbit: size = (2048, 1280)
        case .koi: size = (3200, 2000)
        case .embers: size = (1024, 512)
        case .nightShift: size = (3456, 2160)
        case .desk: size = (3840, 1920)
        }
        recent.removeAll { $0 == name }
        recent.append(name)
        if let cached = materials[name] { return cached }
        while recent.count > 2 { materials[recent.removeFirst()] = nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size.0,
                                                          height: size.1, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .private
        guard let fn = library.makeFunction(name: name), let texture = device.makeTexture(descriptor: desc),
              let command = queue.makeCommandBuffer(), let pass = command.makeComputeCommandEncoder()
        else { throw CocoaError(.coderInvalidValue) }
        let pipeline = try device.makeComputePipelineState(function: fn)
        texture.label = name
        pass.setComputePipelineState(pipeline)
        pass.setTexture(texture, index: 0)
        let count = MTLSize(width: size.0, height: size.1, depth: 1)
        let tile = MTLSize(width: 8, height: 8, depth: 1)
        pass.dispatchThreads(count, threadsPerThreadgroup: tile)
        pass.endEncoding()
        command.commit()
        materials[name] = texture
        return texture
    }

    /// When a terminal gets a new line, only typeset the changed strips. Copy the other
    /// strips GPU-to-GPU into a new texture, so in-flight frames keep their old contents.
    func labels(_ rows: [SceneLabel], overflow: Int,
                preserving old: MTLTexture? = nil, replacing range: Range<Int>? = nil) throws -> MTLTexture {
        let slice = range.map { Array(rows[$0]) } ?? rows
        let renderer = ImageRenderer(content: SceneAtlas(labels: slice, overflow: range == nil ? overflow : 0))
        guard let cg = renderer.cgImage else { throw CocoaError(.coderInvalidValue) }
        // SwiftUI may return an extended-range 16-bit image, which MTKTextureLoader
        // cannot decode on every display. Normalize it once using premultiplied sRGB.
        let w = cg.width, h = cg.height
        let y = (range?.lowerBound ?? 0) * 256
        let height = old?.height ?? h
        guard y+h <= height, old == nil || old?.width == w else { throw CocoaError(.coderInvalidValue) }
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w,
                                                           height: height, mipmapped: true)
        desc.storageMode = .shared
        desc.usage = .shaderRead
        guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: flags),
              let texture = device.makeTexture(descriptor: desc),
              let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder()
        else { throw CocoaError(.coderInvalidValue) }
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        texture.replace(region: MTLRegionMake2D(0, y, w, h), mipmapLevel: 0,
                        withBytes: bitmap.data!, bytesPerRow: bitmap.bytesPerRow)
        if let old {
            for part in [0..<y, (y+h)..<height] where !part.isEmpty {
                let origin = MTLOriginMake(0, part.lowerBound, 0)
                blit.copy(from: old, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin,
                          sourceSize: MTLSizeMake(w, part.count, 1), to: texture,
                          destinationSlice: 0, destinationLevel: 0, destinationOrigin: origin)
            }
        }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        command.commit()
        return texture
    }
}

@MainActor
final class SceneRenderer {
    let gpu: SceneDevice
    private let pipeline: MTLRenderPipelineState
    private let tube: MTLRenderPipelineState?
    private let paths: MTLRenderPipelineState?
    private let surface: MTLTexture?
    private var phosphor: MTLTexture?
    private var spare: MTLTexture?
    private var atlas: MTLTexture?
    var isReady: Bool { atlas != nil }
    private var revision = -1
    private var labels: [SceneLabel] = []
    private var overflow = 0
    private let world: SceneWorld
    private var quads = [SceneQuad]()
    let kind: SceneKind

    init?(_ kind: SceneKind, context: FaceContext, revision: Int = 0) {
        guard let gpu = SceneDevice.shared else { return nil }
        self.gpu = gpu
        self.kind = kind
        do {
            pipeline = try gpu.pipeline(kind.asset)
            tube = kind == .bounce ? try gpu.pipeline("SMTube") : nil
            paths = kind == .orbit ? try gpu.pipeline("SMOrbitPath", vertex: "orbitPathVertex") : nil
            surface = try gpu.surface(kind)
        } catch {
            NSLog("Cannot prepare %@: %@", kind.asset, String(describing: error))
            return nil
        }
        world = SceneWorld(kind)
        update(context, revision: revision)
    }

    func update(_ context: FaceContext, revision: Int) {
        let sessions = world.reconcile(context)
        let next = SceneLabel.rows(sessions, kind: kind, details: context.bool("monitorText", true))
        let more = max(0, context.sessions.count - next.count)
        if revision != self.revision || next != labels || overflow != more {
            do {
                if let source = gpu.lastLabelSource, source.revision == revision, source.labels == next,
                   source.overflow == more, let shared = source.atlas {
                    atlas = shared
                } else if let old = atlas, revision == self.revision, more == overflow,
                          next.count == labels.count,
                          let first = next.indices.first(where: { next[$0] != labels[$0] }),
                          let last = next.indices.last(where: { next[$0] != labels[$0] }) {
                    atlas = try gpu.labels(next, overflow: more, preserving: old, replacing: first..<(last+1))
                } else {
                    atlas = try gpu.labels(next, overflow: more)
                }
                labels = next
                self.revision = revision
                overflow = more
                gpu.lastLabelSource = self
            } catch {
                atlas = nil
                NSLog("Cannot render agent marks: %@", String(describing: error))
            }
        }
    }

    /// Alternate two video rasters. Sampling the prior signal here gives accurate afterimages
    /// through turns and removals without feeding the glass, mask or scan lines back into it.
    private func videoRaster(for texture: MTLTexture) -> MTLTexture? {
        let scale = min(1, 2880 / Double(texture.width), 1800 / Double(texture.height))
        let w = max(1, Int((Double(texture.width) * scale).rounded()))
        let h = max(1, Int((Double(texture.height) * scale).rounded()))
        if let spare, spare.width == w && spare.height == h { return spare }
        if phosphor?.width != w || phosphor?.height != h { phosphor = nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w,
                                                           height: h, mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.renderTarget, .shaderRead]
        return gpu.device.makeTexture(descriptor: desc)
    }

    /// Also used for snapshots. The same simulation and shaders run in the app and the viewer.
    func encode(to texture: MTLTexture, time: Double, date: Date, still: Bool = false) -> MTLCommandBuffer? {
        guard let atlas, let command = gpu.queue.makeCommandBuffer() else { return nil }
        var frame = world.frame(width: texture.width, height: texture.height, time: time,
                                date: date, reduced: still, quads: &quads)
        func pass(_ output: MTLTexture, input: MTLTexture, program: MTLRenderPipelineState,
                  count: Int) -> Bool {
            let descriptor = MTLRenderPassDescriptor()
            let target = descriptor.colorAttachments[0]!
            target.texture = output
            target.loadAction = .dontCare
            target.storeAction = .store
            guard let render = command.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
            render.setVertexBytes(&frame, length: MemoryLayout<SceneFrame>.stride, index: 0)
            render.setFragmentBytes(&frame, length: MemoryLayout<SceneFrame>.stride, index: 0)
            quads.withUnsafeBytes { bytes in
                render.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 1)
                render.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 1)
            }
            render.setFragmentTexture(input, index: 0)
            render.setFragmentTexture(atlas, index: 1)
            render.setRenderPipelineState(program)
            if let paths, frame.flags.z > 0, frame.stats.y > 0 {
                render.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                // One pair per segment of the projected orbit, plus the closing pair.
                render.setRenderPipelineState(paths)
                render.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 2 * (256 + 1),
                                      instanceCount: Int(frame.stats.y))
                render.setRenderPipelineState(program)
                render.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                      instanceCount: count - 1, baseInstance: 1)
            } else {
                render.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            render.endEncoding()
            return true
        }
        if let tube {
            guard let video = videoRaster(for: texture) else { return nil }
            if phosphor == nil || still { frame.flags.z = 0 }
            guard pass(video, input: phosphor ?? atlas, program: pipeline, count: quads.count),
                  pass(texture, input: video, program: tube, count: 1) else { return nil }
            spare = phosphor
            phosphor = video
        } else if !pass(texture, input: surface ?? atlas, program: pipeline, count: quads.count) {
            return nil
        }
        return command
    }

    func target(width: Int, height: Int) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                           height: height, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = [.renderTarget, .shaderRead]
        return gpu.device.makeTexture(descriptor: desc)
    }

    static func snapshot(_ kind: SceneKind, context: FaceContext, size: CGSize, time: Double) -> CGImage? {
        let w = max(1, Int(size.width * 2)), h = max(1, Int(size.height * 2))
        guard let renderer = SceneRenderer(kind, context: context),
              let target = renderer.target(width: w, height: h) else { return nil }
        let date = FaceA.wallDate(now: Date(), fixed: time)
        if kind == .bounce && context.bool("trails", true) {
            // A still needs real prior frames to expose the phosphor. The live view always
            // starts cold. Warm the snapshot for the last half-second of its motion.
            for i in (1...24).reversed() {
                let t = time - Double(i)/48
                guard t >= 0 else { continue }
                guard let warmup = renderer.encode(to: target, time: t, date: date) else { return nil }
                warmup.commit()
            }
        }
        guard let cmd = renderer.encode(to: target, time: time, date: date) else { return nil }
        cmd.commit()
        cmd.waitUntilCompleted()
        guard cmd.status == .completed else { return nil }
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: flags) else { return nil }
        target.getBytes(bitmap.data!, bytesPerRow: bitmap.bytesPerRow, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bitmap.makeImage()
    }
}

struct SceneSurface: NSViewRepresentable {
    let kind: SceneKind
    let context: FaceContext
    let revision: Int
    let reduceMotion: Bool
    @Binding var failed: Bool

    func makeNSView(context: Context) -> SceneDisplay {
        let view = SceneDisplay(frame: .zero, device: SceneDevice.shared?.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.delegate = view
        return view
    }

    func updateNSView(_ nsView: SceneDisplay, context: Context) {
        nsView.configure(kind, inputs: self.context, revision: revision, reduced: reduceMotion)
        if nsView.renderer?.isReady != true {
            Task { @MainActor in failed = true }
        }
    }

    static func dismantleNSView(_ view: SceneDisplay, coordinator: Void) {
        view.isPaused = true
        view.delegate = nil
        view.renderer = nil
    }
}

final class SceneDisplay: MTKView, MTKViewDelegate {
    var renderer: SceneRenderer?
    private var elapsed = 0.0
    private var last: Double?
    private var held = true
    private var reduced = false
    private let frames = DispatchSemaphore(value: 2)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(_ kind: SceneKind, inputs: FaceContext, revision: Int, reduced: Bool) {
        if let renderer, renderer.kind == kind {
            renderer.update(inputs, revision: revision)
        } else {
            renderer = SceneRenderer(kind, context: inputs, revision: revision)
        }
        self.reduced = reduced
        let rate = inputs.isPreview ? (bounds.width <= 580 ? 15 : 30) : (inputs.frameInterval < 0.025 ? 60 : 30)
        preferredFramesPerSecond = reduced ? 1 : rate
        held = inputs.paused
        syncPlayback()
        if held || reduced { draw() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncPlayback()
        if held && window != nil { draw() }
    }

    private func syncPlayback() {
        let suspend = held || window == nil
        if suspend || isPaused { last = nil }
        isPaused = suspend
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if held { draw() }
    }

    func draw(in view: MTKView) {
        guard bounds.width > 0, bounds.height > 0, let renderer else { return }
        let now = CACurrentMediaTime()
        if !held && !reduced, let last { elapsed += min(0.15, max(0, now - last)) }
        last = now
        // Don't block the UI thread behind an already busy GPU or accumulate old presentations.
        guard frames.wait(timeout: .now()) == .success else { return }
        guard let drawable = currentDrawable,
              let command = renderer.encode(to: drawable.texture, time: elapsed, date: Date(), still: reduced) else {
            frames.signal()
            return
        }
        command.addCompletedHandler { [frames] _ in frames.signal() }
        command.present(drawable)
        command.commit()
    }
}
