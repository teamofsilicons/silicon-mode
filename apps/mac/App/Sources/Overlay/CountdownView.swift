import SwiftUI

/// The panel and its button fade on Core Animation. Only the numeral changes during playback.
struct CountdownView: View {
    let stage: OverlayStage
    var previewDesktop: AnyView?

    static func digit(_ remaining: Double) -> Int { max(1, Int(ceil(remaining - 0.0005))) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                if let desktop = previewDesktop {
                    // ImageRenderer can't sample a window. Approximate the material with its two masks.
                    let background = desktop.compositingGroup()
                    ZStack {
                        background.blur(radius: 3, opaque: true)
                            .frame(width: size.width, height: size.height, alignment: .top)
                        background.blur(radius: 38, opaque: true)
                            .frame(width: size.width, height: size.height, alignment: .top)
                            .mask(Image(nsImage: CountdownBlurNSView.radiusMask).resizable())
                    }
                    .overlay(.black.opacity(0.40))
                    .mask(Image(nsImage: CountdownBlurNSView.opacityMask).resizable())
                    CountdownCancelButton()
                        .frame(width: CountdownCancelButton.panelSize.width, height: CountdownCancelButton.panelSize.height)
                        .position(x: size.width - CountdownCancelButton.panelInset.width - CountdownCancelButton.panelSize.width / 2,
                                  y: CountdownCancelButton.panelInset.height + CountdownCancelButton.panelSize.height / 2)
                } else {
                    CountdownBackdropBlur()
                }

                CountdownNumber(stage: stage, height: size.height)
                    .position(x: size.width / 2, y: size.height * 0.33)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct CountdownNumber: View {
    let stage: OverlayStage
    let height: CGFloat
    @Environment(\.displayScale) private var scale

    // Ten glyphs cover every duration, including two-digit countdowns.
    private static var cache: (size: CGFloat, scale: CGFloat, images: [CGImage])?

    private static func fontSize(_ height: CGFloat) -> CGFloat { min(max(height * 0.3, 72), 140).rounded() }

    private static func glyph(_ digit: Int, size: CGFloat) -> some View {
        Text(verbatim: String(digit))
            .font(Theme.allo(size, .medium))
            .monospacedDigit()
            .foregroundStyle(.white)
            .fixedSize()
            .shadow(color: .black.opacity(0.24), radius: size * 0.07, y: 2)
            .padding(size * 0.16)
    }

    static func preload(height: CGFloat, scale: CGFloat) {
        let size = fontSize(height)
        guard cache?.size != size || cache?.scale != scale else { return }
        var images: [CGImage] = []
        for digit in 0...9 {
            let renderer = ImageRenderer(content: glyph(digit, size: size))
            renderer.scale = scale
            guard let image = renderer.cgImage else { return }
            images.append(image)
        }
        cache = (size, scale, images)
    }

    @ViewBuilder private func glyph(_ digit: Int, size: CGFloat) -> some View {
        if let cache = Self.cache, cache.size == size, cache.scale == scale, cache.images.indices.contains(digit) {
            Image(decorative: cache.images[digit], scale: scale)
        } else {
            Self.glyph(digit, size: size)
        }
    }

    var body: some View {
        let size = Self.fontSize(height)
        let digit = stage.countdownDigit
        ZStack {
            // Overlap the transparent padding around the baked shadows.
            HStack(spacing: -size * 0.34) {
                if digit >= 10 { glyph(digit / 10, size: size) }
                glyph(digit % 10, size: size)
            }
            .id(digit)
            .transition(.opacity)
        }
        .frame(width: size * 1.6, height: size * 1.3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(digit)))
    }
}

/// The key that does the same as the button it sits in.
struct EscKeyCap: View {
    var body: some View {
        Text("esc")
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

// MARK: - Cancel button

/// "Do not enter Silicon Mode" — a capsule at the strip's top-right. In the app it lives in its own
/// small panel so the rest of the strip stays click-through. Not Liquid Glass: glass in that panel
/// samples the desktop under its own window, which the strip's blur doesn't reach, so it showed a
/// sharp rectangle around the button. A translucent capsule on the blur reads the same.
struct CountdownCancelButton: View {
    static let panelSize = CGSize(width: 320, height: 76)
    /// Distance of the panel from the screen's top-right corner.
    static let panelInset = CGSize(width: 14, height: 10)

    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        Button {
            model.cancelCountdown()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(.white.opacity(hovering ? 0.22 : 0.12)))
                Text("Do not enter Silicon Mode")
                    .alloText(13.5, .medium)
                EscKeyCap()
            }
            .foregroundStyle(Theme.Night.foreground)
            .padding(.leading, 9)
            .padding(.trailing, 10)
            .frame(height: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(Capsule().fill(Color.black.opacity(hovering ? 0.34 : 0.26)))
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .onHover { h in withAnimation(Theme.Motion.fast) { hovering = h } }
        .accessibilityLabel("Do not enter Silicon Mode")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.top, 16)
        .padding(.trailing, 10)
    }
}
