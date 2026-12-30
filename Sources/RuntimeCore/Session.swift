import Foundation

enum Preset: String, CaseIterable, Sendable {
    case hour = "1h", three = "3h", unlimited = "∞", agents = "Agents", custom = "Custom"
    static let buttons: [Self] = [.hour, .three, .unlimited, .agents]
    var seconds: TimeInterval? {
        switch self {
        case .hour: 3_600
        case .three: 10_800
        case .unlimited, .agents, .custom: nil
        }
    }
    var name: String {
        switch self {
        case .hour: "One hour"
        case .three: "Three hours"
        case .unlimited: "Until stopped"
        case .agents: "Agents"
        case .custom: "Custom duration"
        }
    }
}

enum AgentPhase: String, CaseIterable, Sendable {
    case working = "Working", waiting = "Waiting", idle = "Finished"
}

// The controller supplies monotonic time. Tests and the visual review can drive it by hand.
struct PreviewSession: Sendable {
    private(set) var preset = Preset.hour
    private(set) var manualPreset = Preset.hour
    private(set) var customSeconds: Int = 3600
    private(set) var enabled = false
    private(set) var agent = AgentPhase.working
    private(set) var readings = Readings.example
    private(set) var floor = 20
    private(set) var protectFromHeat = true
    private(set) var stopped = ReleaseReason.off
    private(set) var stopSeen = false
    private(set) var now: TimeInterval = 0
    private(set) var start: TimeInterval = 0
    private(set) var deadline: TimeInterval?
    private(set) var temperatures: Temperatures?
    private(set) var bands = TemperatureBands()
    private(set) var liveThermal = true
    private(set) var livePower = true
    var heat: Heat {
        if liveThermal, let temperatures { return bands.heat(temperatures) }
        return readings.heat
    }
    var warm: Bool { enabled && liveThermal && heat == .fair }
    mutating func apply(_ sample: Temperatures) {
        temperatures = sample
        evaluate()
    }
    mutating func setBands(_ value: TemperatureBands) {
        bands = value
        evaluate()
    }
    mutating func useLiveThermal(_ value: Bool) {
        liveThermal = value
        evaluate()
    }
    // Real battery, power source and Low Power Mode. Ignored while the simulation overrides them.
    mutating func applyPower(_ sample: PowerSample) {
        guard livePower else { return }
        readings.battery = sample.battery
        readings.onBattery = sample.onBattery
        readings.lowPower = sample.lowPower
        evaluate()
    }
    mutating func useLivePower(_ value: Bool) {
        livePower = value
        evaluate()
    }
    mutating func resetDemo() {
        let previous = self
        self = PreviewSession()
        bands = previous.bands
        temperatures = previous.temperatures
    }
    var closedLid = false
    var showTime = true
    static let grace: TimeInterval = 10

    var agents: Bool { preset == .agents }
    var atFloor: Bool { enabled && readings.onBattery && readings.battery == floor }
    var finishing: Bool { enabled && agents && agent == .idle }
    var warning: Bool { warm || atFloor || finishing || (!enabled && ![.off, .idle, .expired].contains(stopped)) }
    var fraction: Double {
        guard enabled else { return 0.55 }
        guard let deadline, deadline > start else { return 0.58 }
        return max(0, min(1, (deadline - now) / (deadline - start)))
    }
    var selectedDuration: TimeInterval? {
        preset == .custom ? Double(customSeconds) : preset.seconds
    }
    mutating func setDuration(_ input: String) -> Bool {
        guard let seconds = DurationInput.seconds(input) else { return false }
        customSeconds = seconds
        preset = seconds == 3600 ? .hour : (seconds == 10800 ? .three : .custom)
        manualPreset = preset
        if enabled {
            start = now
            deadline = now + Double(seconds)
            evaluate()
        }
        return true
    }

    var canExtend: Bool { enabled && !agents && deadline != nil }
    mutating func addHour() { extend(by: 3600) }
    mutating func extend(by seconds: TimeInterval) {
        guard canExtend, seconds > 0, let end = deadline, end > now else { return }
        deadline = min(end + seconds, now + 359_999)
        evaluate()
    }
    var remaining: TimeInterval? { deadline.map { max(0, $0 - now) } }
    // Starts a timed hold, or an open-ended one when seconds is nil. Used by the command line.
    mutating func start(seconds: Int?) {
        if let seconds, (1...359_999).contains(seconds) {
            customSeconds = seconds
            preset = seconds == 3600 ? .hour : (seconds == 10800 ? .three : .custom)
        } else {
            preset = .unlimited
        }
        manualPreset = preset
        turn(true)
    }
    var timer: String {
        if let deadline { return Self.format(seconds: Int(ceil(max(0, deadline - now)))) }
        return agents ? Self.format(seconds: Int(max(0, now - start))) : "∞"
    }
    var status: String {
        if !enabled { return stopped.message }
        if atFloor { return "At battery floor · \(floor)%" }
        if finishing { return "Letting go · \(timer)" }
        if agents { return agent == .waiting ? "Claude is waiting for you" : "Claude · working · \(timer)" }
        return deadline == nil ? "Awake until stopped" : "Awake · \(timer) left"
    }
    var barText: String {
        if !enabled { return stopSeen ? "" : stopped.alert ?? "" }
        if atFloor { return "\(floor)%" }
        if finishing { return showTime ? timer : "" }
        if agents { return agent == .waiting ? "claude · ?" : "claude" }
        return showTime && deadline != nil ? timer : ""
    }
    static func format(seconds: Int) -> String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    mutating func tick(_ instant: TimeInterval) {
        now = max(now, instant)
        evaluate()
    }

    mutating func choose(_ newPreset: Preset) {
        guard newPreset != preset else { return }
        preset = newPreset
        if !agents { manualPreset = preset }
        if enabled || agents { turn(true) }
    }

    mutating func setAgents(_ on: Bool) {
        if on { choose(.agents) }
        else if agents {
            turn(false)
            preset = manualPreset
        }
    }

    // The user has opened the menu and seen why it stopped, so the menu bar can go quiet.
    mutating func acknowledgeStop() {
        if !enabled { stopSeen = true }
    }

    mutating func turn(_ on: Bool) {
        guard on else { stop(.off); return }
        enabled = true
        stopped = .off
        start = now
        agent = .working
        deadline = selectedDuration.map { now + $0 }
        evaluate()
    }

    mutating func simulate(_ phase: AgentPhase) {
        if !agents { choose(.agents) }
        if !enabled && phase != .idle { turn(true) }
        guard enabled else { return }
        agent = phase
        deadline = phase == .idle ? now + Self.grace : nil
        evaluate()
    }

    mutating func skipToEnd() {
        guard enabled, let deadline else { return }
        self.deadline = min(now + 10, deadline)
    }

    mutating func changeFloor(_ value: Int) {
        floor = min(50, max(5, value / 5 * 5))
        evaluate()
    }

    mutating func setHeatProtection(_ value: Bool) {
        protectFromHeat = value
        evaluate()
    }

    mutating func update(_ change: (inout Readings) -> Void) {
        change(&readings)
        evaluate()
    }

    private mutating func evaluate() {
        guard enabled else { return }
        var current = readings
        current.heat = heat
        let decision = Watchdog(requested: enabled, connected: true, remaining: deadline.map { $0 - now },
                                floor: floor, protectFromHeat: protectFromHeat, readings: current).decision
        if case .release(let reason) = decision {
            stop(finishing && reason == .expired ? .idle : reason)
        }
    }

    private mutating func stop(_ reason: ReleaseReason) {
        enabled = false
        stopped = reason
        stopSeen = false
        deadline = nil
    }
}
