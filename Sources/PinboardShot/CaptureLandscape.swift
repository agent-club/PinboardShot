import SwiftUI

/// A small, resolution-independent landscape drawn from the mountain and sun in the app icon.
struct CaptureLandscape: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let sun = CGPoint(x: w * 0.78, y: h * 0.42)
            let radius = min(w * 0.075, h * 0.19)
            let sky = Path(CGRect(origin: .zero, size: size))
            context.fill(sky, with: .radialGradient(Gradient(colors: [
                Color(red: 1, green: 0.71, blue: 0.55),
                Color(red: 0.64, green: 0.59, blue: 0.91),
                Color(red: 0.33, green: 0.36, blue: 0.72),
                Color(red: 0.19, green: 0.21, blue: 0.48)
            ]), center: sun, startRadius: 0, endRadius: w * 0.67))

            for scale in [1.65, 1.28, 1] {
                let r = scale * radius
                let disc = Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: 2 * r, height: 2 * r))
                context.fill(disc, with: .color(Color(red: 1, green: 0.89, blue: 0.66).opacity(scale == 1 ? 1 : 0.18)))
            }
            for (x, y) in [(0.14, 0.16), (0.48, 0.25), (0.56, 0.42), (0.65, 0.16), (0.93, 0.26)] {
                context.fill(Path(ellipseIn: CGRect(x: x * w, y: y * h, width: 1.6, height: 1.6)),
                             with: .color(.white.opacity(0.72)))
            }

            func ridge(_ points: [CGPoint], _ color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for point in points {
                    path.addLine(to: CGPoint(x: w * point.x, y: h * point.y))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([.init(x: 0.22, y: 0.86), .init(x: 0.57, y: 0.55), .init(x: 0.62, y: 0.6),
                   .init(x: 0.69, y: 0.4), .init(x: 0.81, y: 0.69), .init(x: 0.9, y: 0.48),
                   .init(x: 1, y: 0.66)], Color(red: 0.5, green: 0.47, blue: 0.79))
            ridge([.init(x: 0, y: 0.74), .init(x: 0.33, y: 0.94), .init(x: 0.59, y: 0.45),
                   .init(x: 0.67, y: 0.69), .init(x: 0.72, y: 0.65), .init(x: 0.85, y: 0.89),
                   .init(x: 1, y: 0.56)], Color(red: 0.3, green: 0.32, blue: 0.65))
            ridge([.init(x: 0.45, y: 0.99), .init(x: 0.61, y: 0.78), .init(x: 0.69, y: 0.89),
                   .init(x: 0.84, y: 0.62), .init(x: 0.88, y: 0.68), .init(x: 1, y: 0.32)],
                  Color(red: 0.18, green: 0.21, blue: 0.49))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
