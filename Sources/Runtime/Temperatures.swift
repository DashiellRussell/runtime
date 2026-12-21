import Foundation
import IOKit

// Optional, read-only AppleSMC telemetry. The protocol and sensor names are
// undocumented and hardware specific. Never infer degrees from ProcessInfo.
enum TemperatureReader {
    static func read() -> Temperatures {
        let system: Heat
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: system = .nominal
        case .fair: system = .fair
        case .serious: system = .serious
        case .critical: system = .critical
        @unknown default: system = .critical
        }
        var result = Temperatures(thermal: system, sampled: .now)
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0, size < 512 else { return result }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 else { return result }
        let model = String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        let cpu: [String], gpu: [String]
        if model.hasPrefix("Apple M5") {
            cpu = "048CGKORUXadgjmpuy".map { "Tp0" + String($0) }
            gpu = ["Tg0U", "Tg0X", "Tg0d", "Tg0g", "Tg0j", "Tg1Y", "Tg1c", "Tg1g"]
        } else if model.hasPrefix("Apple M6") {
            cpu = "jg97mLIdEGb5".map { "Tp0" + String($0) } + "789chi".map { "Te0" + String($0) }
            gpu = ["Tg1e", "Tg0d", "Tg0c", "Tg0b", "Tg1c", "Tg1d", "Tg07", "Tg1f", "Tg09", "Tg0a", "Tg1g"]
        } else { return result }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return result }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else { return result }
        defer { IOServiceClose(port) }
        result.cpu = cpu.compactMap { temperature($0, port: port) }.max()
        result.gpu = gpu.compactMap { temperature($0, port: port) }.max()
        return result
    }

    private static func temperature(_ key: String, port: io_connect_t) -> Double? {
        guard key.utf8.count == 4, key.first == "T" else { return nil }
        // The AppleSMC message has a four-character key at 0, key metadata
        // at 28, a result byte at 40, the read operation at 42 and data at 48.
        var request = [UInt8](repeating: 0, count: 80)
        request[0..<4] = ArraySlice(key.utf8.reversed())
        func read(_ input: [UInt8]) -> [UInt8]? {
            var reply = [UInt8](repeating: 0, count: 80)
            var length = reply.count
            let code = IOConnectCallStructMethod(port, 2, input, input.count, &reply, &length)
            guard code == KERN_SUCCESS, length == 80, reply[40] == 0 else { return nil }
            return reply
        }
        request[42] = 9 // Read key metadata
        guard let metadata = read(request) else { return nil }
        let type = String(decoding: metadata[32..<36].reversed(), as: UTF8.self)
        guard metadata[29...31].allSatisfy({ $0 == 0 }),
              (type == "flt " && metadata[28] == 4) || (type == "sp78" && metadata[28] == 2) else { return nil }
        request[28] = metadata[28]
        request[42] = 5 // Read value
        guard let payload = read(request) else { return nil }
        let value: Double
        if type == "flt " {
            let bits = payload[48..<52].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            value = Double(Float(bitPattern: bits))
        } else {
            value = Double(payload[48]) + Double(payload[49])/256
        }
        return value.isFinite && (5...125).contains(value) ? value : nil
    }
}
