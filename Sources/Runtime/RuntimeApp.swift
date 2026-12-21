import SwiftUI
import AppKit
import Combine

@main struct RuntimeApp: App {
    @StateObject private var controller = PreviewController()

    var body: some Scene {
        MenuBarExtra {
            Panel(session: $controller.session, openSettings: controller.showSettings,
                  lidClosed: Binding(get: { controller.lidClosed }, set: { controller.setLidClosed($0) }),
                  lidSubtitle: controller.lidSubtitle)
                .onAppear { controller.setPanelVisible(true) }
                .onDisappear { controller.setPanelVisible(false) }
        } label: {
            let s = controller.session
            let art = StatusArt.image(for: s, finish: controller.finish)
            Image(nsImage: art)
                .renderingMode(art.isTemplate ? .template : .original)
                .accessibilityLabel("Runtime, " + s.status)
            if !s.barText.isEmpty && !controller.activityShowing {
                Text(s.barText).monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
