import SwiftUI
import AppKit
import Combine

@main struct RuntimeApp: App {
    @StateObject private var controller = PreviewController()

    var body: some Scene {
        MenuBarExtra {
            Panel(session: $controller.session, openSettings: controller.showSettings)
                .onAppear { controller.setPanelVisible(true) }
                .onDisappear { controller.setPanelVisible(false) }
        } label: {
            let s = controller.session
            Image(nsImage: StatusArt.image(for: s))
                .renderingMode(s.enabled || s.warning ? .original : .template)
                .accessibilityLabel("Runtime preview, " + s.status)
            if !s.barText.isEmpty {
                Text(s.barText).monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
