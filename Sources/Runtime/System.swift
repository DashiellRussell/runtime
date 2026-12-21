import Foundation
import IOKit.pwr_mgt
import IOKit.ps

// Holds an idle-sleep assertion while a session runs. macOS drops it automatically if Runtime
// quits or crashes, so the Mac can never be left stuck awake. The display may still sleep, and
// closing the lid still sleeps the Mac.
@MainActor final class SleepGuard {
    private var assertion: IOPMAssertionID = 0
    var held: Bool { assertion != 0 }

    func hold(_ reason: String) {
        guard assertion == 0 else { return }
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
        if result == kIOReturnSuccess { assertion = id }
    }

    func release() {
        guard assertion != 0 else { return }
        IOPMAssertionRelease(assertion)
        assertion = 0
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
