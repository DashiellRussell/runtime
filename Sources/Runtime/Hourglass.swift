import SwiftUI
import AppKit

extension Color {
    static let runtimeBlue = Color(red: 115/255, green: 187/255, blue: 1)
    static let coral = Color(red: 1, green: 122/255, blue: 92/255)
    static let healthy = Color(red: 127/255, green: 227/255, blue: 166/255)
}

struct Hourglass: View {
    var tint = Color.runtimeBlue
    var filled = true
    var small = false
    var countdown = false
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 100
            context.scaleBy(x: unit, y: unit)
            let ink = GraphicsContext.Shading.color(tint)
            let pen = StrokeStyle(lineWidth: small ? 8.4 : 6.3, lineCap: .round, lineJoin: .round)
            let flipped = CGAffineTransform(translationX: 100, y: 100).scaledBy(x: -1, y: -1)
            var wedge = Path()
            wedge.move(to: CGPoint(x: 21, y: 9))
            wedge.addLine(to: CGPoint(x: 79, y: 9))
            wedge.addQuadCurve(to: CGPoint(x: 83, y: 16), control: CGPoint(x: 86, y: 9))
            wedge.addCurve(to: CGPoint(x: 54, y: 45), control1: CGPoint(x: 79, y: 28), control2: CGPoint(x: 64, y: 37))
            wedge.addQuadCurve(to: CGPoint(x: 46, y: 45), control: CGPoint(x: 50, y: 48.5))
            wedge.addCurve(to: CGPoint(x: 17, y: 16), control1: CGPoint(x: 36, y: 37), control2: CGPoint(x: 21, y: 28))
            wedge.addQuadCurve(to: CGPoint(x: 21, y: 9), control: CGPoint(x: 14, y: 9))
            wedge.closeSubpath()
            let lower = wedge.applying(flipped)
            if filled {
                context.fill(wedge, with: ink)
                if countdown {
                    context.stroke(lower, with: ink, style: pen)
                } else {
                    context.fill(lower, with: ink)
                    if !small {
                        var cut = Path()
                        cut.move(to: CGPoint(x: 50, y: 66.5))
                        cut.addLine(to: CGPoint(x: 64.5, y: 81))
                        cut.addLine(to: CGPoint(x: 35.5, y: 81))
                        context.blendMode = .clear
                        context.fill(cut, with: ink)
                    }
                }
            } else {
                context.stroke(wedge, with: ink, style: pen)
                context.stroke(lower, with: ink, style: pen)
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

struct RuntimeIcon: View {
    var tint = Color.runtimeBlue
    var body: some View {
        GeometryReader { proxy in
            let s = proxy.size.width
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.235, style: .continuous).fill(Color(white: 0.105))
                Hourglass(tint: tint).frame(width: s*0.64, height: s*0.64)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

@MainActor enum StatusArt {
    static func image(for state: PreviewSession) -> NSImage {
        let template = !state.enabled && !state.warning
        let tint: Color = template ? .black : (state.warning ? .coral : .runtimeBlue)
        let glyph = Hourglass(tint: tint, filled: state.enabled, small: true, countdown: state.enabled && state.deadline != nil)
            .frame(width: 18, height: 18)
        let renderer = ImageRenderer(content: glyph)
        renderer.scale = 3
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "hourglass", accessibilityDescription: "Runtime")!
        image.isTemplate = template
        return image
    }
}
