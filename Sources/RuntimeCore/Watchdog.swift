import Foundation
// Pure and side-effect free. No OS services or power writes in the preview.
enum Heat: String, CaseIterable, Sendable {
    case nominal = "Good", fair = "Fair", serious = "Hot", critical = "Critical"
}

struct Readings: Sendable {
    var battery: Int
    var onBattery: Bool
    var heat: Heat
    var lowPower: Bool

    static let example = Readings(battery: 82, onBattery: false, heat: .nominal, lowPower: false)
}

enum ReleaseReason: Equatable, Sendable {
    case off, disconnected, expired, invalidData, battery, thermal, lowPower, idle

    var message: String {
        switch self {
        case .off: "Sleep allowed"
        case .disconnected: "Connection lost"
        case .expired: "Timer ended"
        case .invalidData: "Readings unavailable"
        case .battery: "Below battery floor"
        case .thermal: "Mac running hot"
        case .lowPower: "Low Power Mode"
        case .idle: "Agents finished"
        }
    }
    // Shown in the menu bar when Runtime ended a session the user hadn't finished with.
    var alert: String? {
        switch self {
        case .off, .expired, .idle: nil
        case .battery: "Stopped · battery"
        case .thermal: "Stopped · hot"
        case .lowPower: "Stopped · Low Power"
        case .disconnected, .invalidData: "Stopped · error"
        }
    }
}

struct Watchdog: Sendable {
    enum Decision: Equatable, Sendable {
        case hold
        case release(ReleaseReason)
    }

    let requested: Bool
    let connected: Bool
    let remaining: TimeInterval?  // nil means no user deadline, never a substitute for a client lease
    let floor: Int
    let protectFromHeat: Bool
    let readings: Readings?

    var decision: Decision {
        guard requested else { return .release(.off) }
        guard connected else { return .release(.disconnected) }
        if let remaining {
            guard remaining.isFinite else { return .release(.invalidData) }
            guard remaining > 0 else { return .release(.expired) }
        }
        guard (5...50).contains(floor), floor.isMultiple(of: 5),
              let readings, (0...100).contains(readings.battery) else {
            return .release(.invalidData)
        }
        if readings.heat == .critical || (protectFromHeat && readings.heat == .serious) {
            return .release(.thermal)
        }
        // Plugged in, the battery level doesn't matter.
        if readings.onBattery && readings.battery < floor { return .release(.battery) }
        if readings.onBattery && readings.lowPower { return .release(.lowPower) }
        return .hold
    }
}

