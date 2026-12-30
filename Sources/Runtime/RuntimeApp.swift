import SwiftUI
import AppKit
import Combine

@main struct RuntimeApp: App {
    @StateObject private var controller = PreviewController()

    // Runtime was once "local.runtime.preview". Bring those settings over the first time.
    init() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "importedPreviewSettings") else { return }
        defaults.set(true, forKey: "importedPreviewSettings")
        guard let old = defaults.persistentDomain(forName: "local.runtime.preview") else { return }
        for key in ["lidClosed", "startOnAC", "stopOnBattery", "showLiveActivity", "warningCelsius", "stopCelsius"] {
            if let value = old[key] { defaults.set(value, forKey: key) }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(session: $controller.session, openSettings: controller.showSettings,
                  lidClosed: Binding(get: { controller.lidClosed }, set: { controller.setLidClosed($0) }),
                  lidSubtitle: controller.lidSubtitle, problem: controller.problem?.detail)
                .onAppear { controller.setPanelVisible(true) }
                .onDisappear { controller.setPanelVisible(false) }
        } label: {
            let s = controller.session
            let art = StatusArt.image(for: s, finish: controller.finish, alert: controller.problem != nil)
            Image(nsImage: art)
                .renderingMode(art.isTemplate ? .template : .original)
                .accessibilityLabel("Runtime, " + (controller.problem?.detail ?? s.status))
            if let problem = controller.problem {
                Text(problem.short)
            } else if !s.barText.isEmpty && !controller.activityShowing {
                Text(s.barText).monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
