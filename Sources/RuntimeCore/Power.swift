import Foundation

struct PowerSample: Sendable, Equatable {
    var battery: Int
    var onBattery: Bool
    var lowPower: Bool
}
