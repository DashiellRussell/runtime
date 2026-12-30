import SwiftUI
import AppKit
import Combine
import ServiceManagement

// Time lives above the popover so closing it never pauses a running simulation.
@MainActor final class PreviewController: NSObject, ObservableObject, NSWindowDelegate {
    @Published var session = PreviewSession() {
        didSet {
            if session.enabled != oldValue.enabled {
                refreshPolling()
                if session.enabled { startClock() }
                else { clockTask?.cancel(); clockTask = nil }
                if !session.enabled, [.expired, .idle].contains(session.stopped) { playFinish() }
            }
            let problemBefore = sleepGuard.problem
            if session.enabled { sleepGuard.hold("Runtime is keeping this Mac awake") } else { sleepGuard.release() }
            if session.enabled && !oldValue.enabled { sessionStarted = Date() }
            if session.protectFromHeat != oldValue.protectFromHeat {
                UserDefaults.standard.set(session.protectFromHeat, forKey: "protectFromHeat")
            }
            syncLid()
            syncActivity()
            if session.enabled != oldValue.enabled || session.stopped != oldValue.stopped
                || session.preset != oldValue.preset || session.deadline != oldValue.deadline
                || sleepGuard.problem != problemBefore {
                writeStatus()
            }
        }
    }
    @Published var page = SettingsPage.general
    @Published var startOnAC = UserDefaults.standard.bool(forKey: "startOnAC") {
        didSet { UserDefaults.standard.set(startOnAC, forKey: "startOnAC"); refreshPolling() }
    }
    @Published var stopOnBattery = UserDefaults.standard.bool(forKey: "stopOnBattery") {
        didSet { UserDefaults.standard.set(stopOnBattery, forKey: "stopOnBattery"); refreshPolling() }
    }
    // Stay awake with the lid closed, through the privileged helper.
    @Published private(set) var lidClosed = UserDefaults.standard.bool(forKey: "lidClosed")
    let lid = LidHelper()
    @Published var showLiveActivity = UserDefaults.standard.object(forKey: "showLiveActivity") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showLiveActivity, forKey: "showLiveActivity"); syncActivity() }
    }
    private let mirror = LiveActivityMirror()
    // While the Live Activity shows the countdown, the menu bar shows just the icon.
    @Published private(set) var activityShowing = false
    private var sessionStarted = Date()
    private var lidWatch: AnyCancellable?
    @Published private(set) var openAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var loginNote: String?
    private var lastPower: PowerSample?
    // 0…1 while the finish animation plays in the menu bar.
    @Published private(set) var finish: Double?
    private let sleepGuard = SleepGuard()
    private var agents = AgentRegistry()
    private var lastRequest: String?
    private var finishTask: Task<Void, Never>?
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
        session.setHeatProtection(defaults.object(forKey: "protectFromHeat") as? Bool ?? true)
        applyPower(PowerReader.read())
        DistributedNotificationCenter.default().addObserver(forName: RuntimeLink.command, object: nil, queue: .main) { [weak self] note in
            let text = note.userInfo?["json"] as? String
            MainActor.assumeIsolated { self?.handle(text) }
        }
        lid.refresh()
        lid.followMove()
        // After a move macOS forgets the helper entirely; register it again if the lid option is on.
        if lidClosed && lid.state == .off { lid.install() }
        if lidClosed { lid.check() }
        followMoveForLogin()
        mirror.endLeftovers()
        lidWatch = lid.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.objectWillChange.send(); self?.writeStatus(); self?.syncActivity() } }
        }
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lid.release() }
        }
        writeStatus()
        refreshPolling()
    }

    // MARK: Live Activity

    // runtime://extend, stop, start and open, from the Live Activity's buttons.
    @objc private func openURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: text), url.scheme == "runtime" else { return }
        switch url.host {
        case "extend": session.addHour()
        case "stop": session.turn(false)
        case "start": session.turn(true)
        default: break
        }
    }

    private func syncActivity() {
        let s = session
        let kind: String
        if !s.enabled { kind = "finished" }
        else if s.agents { kind = s.agent == .waiting ? "agentWaiting" : "agentWorking" }
        else { kind = s.deadline == nil ? "untilStopped" : "timed" }
        let lidNote = lid.state == .holding ? "Lid can close" : "Keep the lid open"
        // Rounded so the second-by-second clock doesn't count as a change.
        let end = s.enabled ? s.remaining.map { Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 + $0) / 5).rounded() * 5) } : nil
        let detail: String
        if !s.enabled { detail = s.status }
        else if s.agents { detail = agents.entries.count > 1 ? "Agent mode · \(agents.entries.count) sessions" : "Agent mode · " + lidNote }
        else if let end, s.deadline != nil {
            detail = lidNote + " · ends " + DateFormatter.localizedString(from: end, dateStyle: .none, timeStyle: .short)
        } else { detail = lidNote + " · until stopped" }
        let r = s.readings
        let stats = "\(r.battery)% · " + (r.lowPower ? "Low Power" : (r.onBattery ? "Battery" : "AC"))
        mirror.sync(.init(enabled: s.enabled, kind: kind, startedAt: sessionStarted, endsAt: end,
                          warning: s.warning, detail: detail, stats: stats), enabled: showLiveActivity)
        let showing = s.enabled && mirror.showing
        if showing != activityShowing { activityShowing = showing }
    }

    // MARK: Lid closed

    func setLidClosed(_ on: Bool) {
        lidClosed = on
        UserDefaults.standard.set(on, forKey: "lidClosed")
        if on && !lid.installed { lid.install() }
        syncLid()
    }

    func removeLidHelper() {
        setLidClosed(false)
        lid.uninstall()
    }

    private func syncLid() {
        if session.enabled && lidClosed {
            lid.keepHolding(floor: session.floor, protectFromHeat: session.protectFromHeat)
        } else {
            lid.release()
        }
    }

    // What a running session can't do right now, so the menu bar can say so without being opened.
    var problem: HoldProblem? {
        guard session.enabled else { return nil }
        if let problem = sleepGuard.problem { return problem }
        guard lidClosed else { return nil }
        return switch lid.state {
        case .needsApproval: HoldProblem(short: "Keep lid open", detail: "Allow the helper in Login Items")
        case .failed(let why): HoldProblem(short: "Keep lid open", detail: why)
        case .off: HoldProblem(short: "Keep lid open", detail: "Lid helper isn’t installed")
        case .ready, .holding: nil
        }
    }

    var lidSubtitle: String? {
        guard lidClosed else { return nil }
        return switch lid.state {
        case .holding: "Awake · Lid can close"
        case .needsApproval: "Allow the helper in Login Items"
        case .failed(let why): why
        case .off, .ready: nil
        }
    }

    // MARK: Power and login

    private func applyPower(_ sample: PowerSample) {
        defer { lastPower = sample }
        session.applyPower(sample)
        guard session.livePower, let previous = lastPower, previous.onBattery != sample.onBattery else { return }
        if !sample.onBattery && startOnAC && !session.enabled && !session.agents { session.turn(true) }
        if sample.onBattery && stopOnBattery && session.enabled { session.turn(false) }
    }

    // Like the helper, the login item points at where the app was when it was turned on.
    private func followMoveForLogin() {
        let key = "loginRegisteredAt", here = Bundle.main.bundlePath
        guard InstallLocation.isPermanent else { return }
        guard SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval else { return }
        if UserDefaults.standard.string(forKey: key) != here {
            try? SMAppService.mainApp.unregister()
            setOpenAtLogin(true)
        }
        UserDefaults.standard.set(here, forKey: key)
    }

    func setOpenAtLogin(_ on: Bool) {
        guard !on || InstallLocation.isPermanent else { loginNote = InstallLocation.advice + "."; return }
        if on { UserDefaults.standard.set(Bundle.main.bundlePath, forKey: "loginRegisteredAt") }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginNote = SMAppService.mainApp.status == .requiresApproval
                ? "Allow Runtime in System Settings › General › Login Items." : nil
        } catch {
            loginNote = "Couldn’t change the login item: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
    }

    // MARK: Command line

    private func handle(_ text: String?) {
        guard let data = text?.data(using: .utf8), data.count < 4096,
              let command = try? JSONDecoder().decode(RuntimeCommand.self, from: data) else { return }
        switch command.action {
        case .status: break
        case .start: session.start(seconds: command.seconds)
        case .stop:
            agents = AgentRegistry()
            session.turn(false)
        case .extend: session.extend(by: TimeInterval(command.seconds ?? 3600))
        case .agent:
            let phase: AgentPhase = switch command.phase {
            case "working": .working
            case "waiting": .waiting
            default: .idle
            }
            agents.report(String((command.id ?? "default").prefix(128)), phase, at: uptime, pid: command.pid)
            applyAgents()
        case .login:
            if let phase = command.phase { setOpenAtLogin(phase == "on") }
        }
        lastRequest = String(command.request.prefix(64))
        writeStatus()
    }

    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // A manual countdown or open-ended hold wins over agent reports.
    private func applyAgents() {
        agents.prune(at: uptime) { kill($0, 0) == 0 || errno == EPERM }
        if session.enabled && !session.agents { return }
        if let phase = agents.phase {
            if !session.enabled || session.agent != phase { session.simulate(phase) }
        } else if session.enabled && session.agents && session.agent != .idle {
            session.simulate(.idle)
        }
    }

    private func writeStatus() {
        let s = session
        let status = RuntimeStatus(
            request: lastRequest, awake: s.enabled && sleepGuard.held, mode: s.modeName,
            status: problem?.detail ?? s.status,
            reason: s.reasonName, endsAt: s.enabled ? s.remaining.map { Date().addingTimeInterval($0) } : nil,
            battery: s.readings.battery, onBattery: s.readings.onBattery, lowPower: s.readings.lowPower,
            heat: s.heat.rawValue, cpuCelsius: s.temperatures?.cpu, gpuCelsius: s.temperatures?.gpu,
            batteryFloor: s.floor, warnCelsius: s.bands.warning, stopCelsius: s.bands.stop,
            agents: agents.entries.mapValues { $0.phase == .working ? "working" : "waiting" }, closedLid: lid.state == .holding, openAtLogin: openAtLogin)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(status) else { return }
        let url = RuntimeLink.statusURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Finish animation

    private func playFinish() {
        finishTask?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        finishTask = Task { @MainActor [weak self] in
            let frames = 48
            for frame in 0...frames {
                self?.finish = Double(frame) / Double(frames)
                do { try await Task.sleep(for: .milliseconds(1600 / frames)) } catch { break }
            }
            try? await Task.sleep(for: .milliseconds(250))
            self?.finish = nil
        }
    }
    func setPanelVisible(_ visible: Bool) {
        panelVisible = visible
        if !visible { session.acknowledgeStop() }
        mirror.visible = visible
        if visible {
            // The menu's window isn't on screen yet when this runs, so try again a moment later too.
            syncActivity()
            Task { @MainActor [weak self] in
                for delay in [300, 1000] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard let self, self.panelVisible else { return }
                    self.syncActivity()
                }
            }
        }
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
        let needed = panelVisible || settingsVisible || session.enabled || startOnAC || stopOnBattery
        if !needed { polling?.cancel(); polling = nil; return }
        guard polling == nil else { return }
        polling = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let reading = await Task.detached(priority: .utility) { TemperatureReader.read() }.value
                guard !Task.isCancelled, self != nil else { return }
                self?.session.apply(reading)
                self?.applyPower(PowerReader.read())
                self?.applyAgents()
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
                self.syncLid()
            }
        }
    }
}

