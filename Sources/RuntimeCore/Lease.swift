import Foundation

// The privileged helper turns system sleep off (so the Mac stays awake with the lid closed) only
// while the app holds a short lease. The app renews it every few seconds; if the app quits, hangs
// or crashes, the lease lapses and the helper turns sleep back on by itself. The helper also checks
// the battery and macOS thermal state on its own, so a stuck app can't keep a hot Mac awake.
enum HelperLink {
    static let machService = "local.runtime.lidhelper"
    static let plistName = "local.runtime.lidhelper.plist"
    static let appIdentifier = "local.runtime.app"
    static let helperIdentifier = "local.runtime.helper"
    static let leaseSeconds = 45
    static let renewEvery: TimeInterval = 15
}

@objc protocol RuntimeHelperProtocol {
    // Grants or renews the lease. Replies whether sleep is now disabled, and why not if it isn't.
    func hold(seconds: Int, floor: Int, protectFromHeat: Bool, reply: @escaping @Sendable (Bool, String) -> Void)
    func release(reply: @escaping @Sendable (Bool) -> Void)
    func status(reply: @escaping @Sendable (Bool, String) -> Void)
}

struct LeaseTerms: Sendable, Equatable {
    var seconds: Int
    var floor: Int
    var protectFromHeat: Bool
}

struct Lease: Sendable, Equatable {
    private(set) var expires: TimeInterval?
    private(set) var terms: LeaseTerms?

    // Clamped so a single grant can never last long.
    mutating func grant(_ requested: LeaseTerms, at now: TimeInterval) {
        var t = requested
        t.seconds = min(90, max(5, t.seconds))
        terms = t
        expires = now + TimeInterval(t.seconds)
    }
    mutating func revoke() {
        expires = nil
        terms = nil
    }
    func decision(at now: TimeInterval, power: PowerSample?, heat: Heat?) -> Watchdog.Decision {
        guard let expires, let terms else { return .release(.off) }
        let readings = power.flatMap { p in heat.map { Readings(battery: p.battery, onBattery: p.onBattery, heat: $0, lowPower: p.lowPower) } }
        return Watchdog(requested: true, connected: true, remaining: expires - now, floor: terms.floor,
                        protectFromHeat: terms.protectFromHeat, readings: readings).decision
    }
}
