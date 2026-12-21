import Foundation
import IOKit.ps

struct PowerSample: Sendable, Equatable {
    var battery: Int
    var onBattery: Bool
    var lowPower: Bool
}

extension Heat {
    static var current: Heat {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .critical
        }
    }
}

enum PowerReader {
    static func read() -> PowerSample {
        var sample = PowerSample(battery: 100, onBattery: false, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return sample }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            sample.battery = min(100, max(0, current * 100 / maximum))
            sample.onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
        }
        return sample
    }
}
