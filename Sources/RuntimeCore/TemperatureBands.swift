import Foundation

struct Temperatures: Sendable, Equatable {
    var cpu: Double?
    var gpu: Double?
    var thermal: Heat
    var sampled: Date
    var peak: Double? { [cpu, gpu].compactMap { $0 }.max() }
    static func label(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f °C", value)
    }
}

struct TemperatureBands: Equatable, Sendable {
    let warning: Int
    let stop: Int

    init(warning: Int = 75, stop: Int = 85) {
        self.stop = min(105, max(31, stop))
        self.warning = min(self.stop - 1, max(30, warning))
    }

    func heat(_ sample: Temperatures) -> Heat {
        if sample.thermal == .critical { return .critical }
        guard let peak = sample.peak else { return sample.thermal }
        if sample.thermal == .serious || peak >= Double(stop) { return .serious }
        if sample.thermal == .fair || peak >= Double(warning) { return .fair }
        return .nominal
    }
}
