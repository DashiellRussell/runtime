import SwiftUI
import AppKit

@MainActor enum StatusArt {
    static func image(for state: PreviewSession, finish: Double? = nil, alert: Bool = false) -> NSImage {
        // Menu bar ink (white on a dark bar) in every state except a warning.
        let template = finish != nil || !(state.warning || alert)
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
