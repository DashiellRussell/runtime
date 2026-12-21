import AppKit
import SwiftUI

@MainActor @main enum Artwork {
    static func png<V: View>(_ view: V, scale: CGFloat = 2) throws -> Data {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return png
    }

    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let set = folder.appendingPathComponent("Runtime.iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            let side = CGFloat(size)
            let icon = RuntimeIcon().frame(width: side*0.82, height: side*0.82)
                .shadow(color: .black.opacity(0.30), radius: side*0.026, y: side*0.023)
                .frame(width: side, height: side)
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try png(icon, scale: CGFloat(scale)).write(to: set.appendingPathComponent(name))
            }
        }
        let mark = RuntimeIcon().frame(width: 124, height: 124).padding(5)
        try png(mark).write(to: folder.appendingPathComponent("Hourglass.png"))
        var running = PreviewSession()
        running.turn(true)
        running.tick(1062)
        running.closedLid = true
        var extended = running
        extended.addHour()
        var agent = running
        agent.choose(.agents)
        agent.tick(1204)
        agent.simulate(.waiting)
        var floor = running
        floor.update { $0.battery = 19; $0.onBattery = true }
        let pair = HStack(spacing: 0) {
            Sample(session: running, scheme: .light)
            Sample(session: extended, scheme: .dark)
        }
        try png(pair).write(to: folder.appendingPathComponent("Runtime.png"))
        let states = HStack(spacing: 0) {
            Sample(session: PreviewSession(), scheme: .light)
            Sample(session: agent, scheme: .dark)
            Sample(session: floor, scheme: .dark)
        }
        try png(states).write(to: folder.appendingPathComponent("States.png"))

    }
}

private struct Sample: View {
    var session: PreviewSession
    var scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var body: some View {
        ZStack {
            LinearGradient(colors: dark ?
                           [Color(red: 0.14, green: 0.18, blue: 0.28), Color(red: 0.18, green: 0.28, blue: 0.49),
                            Color(red: 0.50, green: 0.39, blue: 0.58)] :
                            [Color(red: 0.59, green: 0.74, blue: 0.86), Color(red: 0.80, green: 0.89, blue: 0.98),
                             Color(red: 0.86, green: 0.80, blue: 0.92)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.runtimeBlue.opacity(dark ? 0.24 : 0.34), .clear],
                           center: UnitPoint(x: dark ? 0 : 1, y: 0.58), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Color(red: 0.13, green: 0.23, blue: 0.43).opacity(dark ? 0.8 : 0.40), .clear],
                           center: UnitPoint(x: 0.08, y: 0.97), startRadius: 0, endRadius: 320)
            VStack(spacing: 14) {
                HStack(spacing: 5) {
                    Hourglass(tint: session.warning ? Color.coral : (session.enabled ? Palette(scheme).control : Palette(scheme).ink),
                              filled: session.enabled, small: true, countdown: session.enabled && session.deadline != nil)
                        .frame(width: 17, height: 17)
                    if !session.barText.isEmpty {
                        Text(session.barText).monospacedDigit().font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette(scheme).ink)
                    }
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(Color.white.opacity(dark ? 0.16 : 0.33), in: Capsule())
                Panel(session: .constant(session))
                    .environment(\.proofing, true)
                    .environment(\.displayScale, 2)
                    .shadow(color: .black.opacity(dark ? 0.25 : 0.14), radius: 19, y: 12)
            }
        }.frame(width: 400, height: 592).environment(\.colorScheme, scheme)
    }
}
