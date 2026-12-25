import AppKit
import SwiftUI

struct CountdownBackdropBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> CountdownBlurNSView {
        let view = CountdownBlurNSView()
        view.blendingMode = .behindWindow
        view.material = .fullScreenUI
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.maskImage = CountdownBlurNSView.opacityMask
        return view
    }

    func updateNSView(_ view: CountdownBlurNSView, context: Context) {}
}

/// One material, with independent gradients for blur radius and opacity. Even at zero
/// radius the system backdrop is downsampled, so it must disappear before the panel ends.
final class CountdownBlurNSView: NSVisualEffectView {
    private(set) static var debugState = "unconfigured"

    static let opacityMask = gradient([
        (0, 1), (0.47, 1), (0.54, 0.96), (0.62, 0.81), (0.72, 0.5),
        (0.81, 0.19), (0.89, 0.04), (0.96, 0), (1, 0)
    ])
    private static let radiusStops: [(CGFloat, CGFloat)] = [
        (0, 1), (0.22, 1), (0.30, 0.89), (0.40, 0.55), (0.50, 0.26),
        (0.60, 0.08), (0.72, 0.02), (0.82, 0), (1, 0)
    ]
    static let radiusMask = gradient(radiusStops)
    private static let flippedRadiusMask = gradient(radiusStops, angle: 90)

    private static func gradient(_ stops: [(CGFloat, CGFloat)], angle: CGFloat = -90) -> NSImage {
        let image = NSImage(size: NSSize(width: 8, height: 512), flipped: false) { rect in
            let colors = stops.map { NSColor(white: 0, alpha: $0.1) }
            var locations = stops.map(\.0)
            NSGradient(colors: colors, atLocations: &locations, colorSpace: .deviceRGB)?.draw(in: rect, angle: angle)
            return true
        }
        image.resizingMode = .stretch
        return image
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        Self.debugState = "masked fullScreenUI"
        // AppKit creates the backdrop on the first display pass, even while ordered out.
        DispatchQueue.main.async { [weak self] in self?.prepareBlur() }
    }

    private func prepareBlur() {
        // A cold start or an unfamiliar material keeps the masked system blur for the whole run.
        guard window?.isVisible == false, !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else { return }
        displayIfNeeded()
        layer?.displayIfNeeded()
        guard let backdrop = OverlayPanel.findBackdrop(layer), var filters = backdrop.filters,
              let index = filters.firstIndex(where: { String(describing: $0) == "gaussianBlur" }),
              let blur = OverlayPanel.caFilter("variableBlur") else { return }
        let mask = backdrop.contentsAreFlipped() ? Self.flippedRadiusMask : Self.radiusMask
        guard let image = mask.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        blur.setValue(25.0, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        blur.setValue(image, forKey: "inputMaskImage")
        filters[index] = blur
        backdrop.filters = filters
        Self.debugState = "masked variable blur"
    }
}
