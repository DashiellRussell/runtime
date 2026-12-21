#if canImport(ActivityKit)
import ActivityKit
import Foundation

// Shared by the app (which starts and updates the activity) and the widget extension (which draws it).
// The state holds only what changes the picture, so the activity isn't updated every second:
// timers count down on screen by themselves.
@available(macOS 27.3, *)
struct RuntimeActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        enum Kind: String, Codable, Hashable, Sendable {
            case timed, untilStopped, agentWorking, agentWaiting, finished
        }
        var kind: Kind
        var startedAt: Date
        var endsAt: Date?
        var warning: Bool
        // A short line such as "Lid closed · 1h session", or why the session ended.
        var detail: String
        // Battery and power, such as "82% · AC". Changes slowly, so it's cheap to keep current.
        var stats: String
    }
}

// Links the expanded view's buttons open; the app handles them.
enum RuntimeURL {
    static let extend = URL(string: "runtime://extend")!
    static let stop = URL(string: "runtime://stop")!
    static let start = URL(string: "runtime://start")!
    static let open = URL(string: "runtime://open")!
}
#endif
