import SwiftUI
import AppKit

extension Color {
    // Matches the light-mode button fill, so the menu bar icon reads as the same colour.
    static let menuBlue = Color(red: 0.0, green: 0.52, blue: 1.0)
    static let runtimeBlue = Color(red: 115/255, green: 187/255, blue: 1)
    static let coral = Color(red: 1, green: 122/255, blue: 92/255)
    static let healthy = Color(red: 127/255, green: 227/255, blue: 166/255)
}

struct Hourglass: View {
    var tint = Color.runtimeBlue
    var filled = true
    var small = false
    // Finish animation: drain moves the top sand to the bottom, turn rotates the glass (0…1 each).
    var drain = 0.0
    var turn = 0.0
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
            if turn > 0 {
                context.translateBy(x: 50, y: 50)
                context.rotate(by: .degrees(180 * min(1, turn)))
                context.translateBy(x: -50, y: -50)
            }
            if filled {
                // Half-full glass: sand in the top bulb, the bottom bulb outlined.
                let level = 9 + 37 * min(1, max(0, drain))
                context.drawLayer { top in
                    top.clip(to: Path(CGRect(x: 0, y: level, width: 100, height: 50 - level)))
                    top.fill(wedge, with: ink)
                }
                if drain > 0 {
                    let pile = 91 - 37 * min(1, drain)
                    context.drawLayer { bottom in
                        bottom.clip(to: Path(CGRect(x: 0, y: pile, width: 100, height: 100 - pile)))
                        bottom.fill(lower, with: ink)
                    }
                }
                context.stroke(wedge, with: ink, style: pen)
                context.stroke(lower, with: ink, style: pen)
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
    static func image(for state: PreviewSession, finish: Double? = nil) -> NSImage {
        // Menu bar ink (white on a dark bar) in every state except a heat or battery warning.
        let template = finish != nil || !state.warning
        let tint: Color = template ? .black : .coral
        let f = finish ?? 0
        let turn = f < 0.6 ? 0 : (f - 0.6) / 0.4
        let glyph = Hourglass(tint: tint, filled: state.enabled || finish != nil, small: true,
                              drain: min(1, f / 0.6), turn: turn * turn * (3 - 2 * turn))
            .frame(width: 18, height: 18)
        let renderer = ImageRenderer(content: glyph)
        renderer.scale = 3
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "hourglass", accessibilityDescription: "Runtime")!
        image.isTemplate = template
        return image
    }
}
