import SwiftUI
import AppKit
import Combine

// Time lives above the popover so closing it never pauses a running simulation.
@MainActor final class PreviewController: NSObject, ObservableObject, NSWindowDelegate {
    @Published var session = PreviewSession() {
        didSet {
            if session.enabled != oldValue.enabled {
                refreshPolling()
                if session.enabled { startClock() }
                else { clockTask?.cancel(); clockTask = nil }
            }
        }
    }
    @Published var page = SettingsPage.temperatures
    private var settingsWindow: NSWindow?
    private var polling: Task<Void, Never>?
    private var panelVisible = false
    private var settingsVisible = false
    override init() {
        super.init()
        let defaults = UserDefaults.standard
        let warning = defaults.object(forKey: "warningCelsius") as? Int ?? 75
        let stop = defaults.object(forKey: "stopCelsius") as? Int ?? 85
        session.setBands(TemperatureBands(warning: warning, stop: stop))
    }
    func setPanelVisible(_ visible: Bool) {
        panelVisible = visible
        refreshPolling()
    }
    func showSettings() {
        if settingsWindow == nil {
            let content = NSHostingController(rootView: RuntimeSettings(model: self))
            let window = NSWindow(contentViewController: content)
            window.title = "Runtime Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.delegate = self
            window.setContentSize(NSSize(width: 444, height: 562))
            window.center()
            settingsWindow = window
        }
        settingsVisible = true
        refreshPolling()
        NSApplication.shared.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        settingsVisible = false
        settingsWindow = nil
        refreshPolling()
    }
    func setBands(_ bands: TemperatureBands) {
        session.setBands(bands)
        UserDefaults.standard.set(bands.warning, forKey: "warningCelsius")
        UserDefaults.standard.set(bands.stop, forKey: "stopCelsius")
    }
    private func refreshPolling() {
        let needed = panelVisible || settingsVisible || session.enabled
        if !needed { polling?.cancel(); polling = nil; return }
        guard polling == nil else { return }
        polling = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let reading = await Task.detached(priority: .utility) { TemperatureReader.read() }.value
                guard !Task.isCancelled, self != nil else { return }
                self?.session.apply(reading)
                do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(250)) }
                catch { return }
            }
        }
    }
    private var clockTask: Task<Void, Never>?

    private func startClock() {
        let origin = ContinuousClock.now
        let base = session.now
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(40)) }
                catch { return }
                guard let self else { return }
                let elapsed = origin.duration(to: .now).components
                self.session.tick(base + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
            }
        }
    }
}

