import Foundation

// The command line posts a RuntimeCommand as a distributed notification. The app answers by
// writing RuntimeStatus to a file, echoing the request id so the caller knows it was handled.
enum RuntimeLink {
    static let command = Notification.Name("local.runtime.command")
    static let bundleID = "local.runtime.preview"
    static var statusURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Runtime", isDirectory: true)
            .appendingPathComponent("status.json")
    }
}

struct RuntimeCommand: Codable, Sendable, Equatable {
    enum Action: String, Codable, Sendable { case status, start, stop, extend, agent, login }
    var action: Action
    var request: String
    var seconds: Int? = nil
    var id: String? = nil
    var phase: String? = nil
    var pid: Int32? = nil
}

struct RuntimeStatus: Codable, Sendable, Equatable {
    var request: String?
    var awake: Bool
    var mode: String
    var status: String
    var reason: String?
    var endsAt: Date?
    var battery: Int
    var onBattery: Bool
    var lowPower: Bool
    var heat: String
    var cpuCelsius: Double?
    var gpuCelsius: Double?
    var batteryFloor: Int
    var warnCelsius: Int
    var stopCelsius: Int
    var agents: [String: String]
    var closedLid: Bool
    var openAtLogin: Bool? = nil
}

extension PreviewSession {
    var modeName: String {
        switch preset {
        case .agents: "agents"
        case .unlimited: "until-stopped"
        default: "timed"
        }
    }
    var reasonName: String? {
        if enabled { return nil }
        return switch stopped {
        case .off: "stopped"
        case .disconnected: "disconnected"
        case .expired: "timer-ended"
        case .invalidData: "readings-unavailable"
        case .battery: "battery-floor"
        case .thermal: "thermal"
        case .lowPower: "low-power-mode"
        case .idle: "agents-finished"
        }
    }
}
