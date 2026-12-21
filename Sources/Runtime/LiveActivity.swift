import Foundation
import os
#if canImport(ActivityKit)
import ActivityKit
#endif

// Mirrors the session into a Live Activity (around the notch, or in the menu bar on Macs without one).
// Only the parts that change the picture trigger an update; timers count on screen by themselves.
@MainActor final class LiveActivityMirror {
    static let log = Logger(subsystem: "local.runtime.preview", category: "activity")
    struct Snapshot: Equatable {
        var enabled: Bool
        var kind: String
        var startedAt: Date
        var endsAt: Date?
        var warning: Bool
        var detail: String
        var stats: String
    }
    private var last: Snapshot?
    // macOS only lets an app start an activity while it's on screen. For a menu bar app that means
    // while its menu is open, so a start that fails waits for the menu to open again.
    var visible = false
    private var waitingForVisible = false
    #if canImport(ActivityKit)
    private var activity: AnyObject?
    #endif

    // True while this run's activity is on screen (not ended or dismissed by the person).
    var showing: Bool {
        #if canImport(ActivityKit)
        guard #available(macOS 27.3, *), let current = activity as? Activity<RuntimeActivityAttributes> else { return false }
        return current.activityState == .active || current.activityState == .stale
        #else
        return false
        #endif
    }

    // Activities outlive the app, so a previous run's activity would keep showing its old timer.
    func endLeftovers() {
        #if canImport(ActivityKit)
        guard #available(macOS 27.3, *) else { return }
        for old in Activity<RuntimeActivityAttributes>.activities {
            Self.with(old.id) { await $0.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    func sync(_ snap: Snapshot, enabled showActivity: Bool) {
        #if canImport(ActivityKit)
        guard #available(macOS 27.3, *) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if last == nil { Self.log.notice("Live Activities are turned off for Runtime") }
            last = snap
            return
        }
        var current = activity as? Activity<RuntimeActivityAttributes>
        if let state = current?.activityState, state == .ended || state == .dismissed { current = nil; activity = nil }
        guard showActivity else {
            if let current { Self.with(current.id) { await $0.end(nil, dismissalPolicy: .immediate) } }
            activity = nil; last = nil
            return
        }
        if snap == last, snap.enabled == (current != nil) || (waitingForVisible && !visible) { return }
        defer { last = snap }
        let state = RuntimeActivityAttributes.ContentState(
            kind: .init(rawValue: snap.kind) ?? .timed, startedAt: snap.startedAt, endsAt: snap.endsAt,
            warning: snap.warning, detail: snap.detail, stats: snap.stats)
        if snap.enabled {
            let content = ActivityContent(state: state, staleDate: snap.endsAt.map { $0.addingTimeInterval(60) })
            if let current {
                Self.with(current.id) { await $0.update(content) }
            } else {
                guard visible || !waitingForVisible else { return }
                do {
                    let started = try Activity.request(attributes: RuntimeActivityAttributes(), content: content)
                    activity = started
                    waitingForVisible = false
                    Self.log.notice("started activity \(started.id, privacy: .public)")
                } catch {
                    waitingForVisible = true
                    Self.log.error("couldn't start activity: \(String(describing: error), privacy: .public)")
                }
            }
        } else if let current {
            // Show why sleep came back for a couple of minutes, then go away.
            let final = ActivityContent(state: state, staleDate: nil)
            Self.with(current.id) { await $0.end(final, dismissalPolicy: .after(.now.addingTimeInterval(120))) }
            activity = nil
        }
        #endif
    }

    #if canImport(ActivityKit)
    // Activity isn't Sendable, so each task looks it up by id instead of capturing it.
    @available(macOS 27.3, *)
    private static func with(_ id: String, _ work: @escaping @Sendable (Activity<RuntimeActivityAttributes>) async -> Void) {
        Task.detached {
            if let activity = Activity<RuntimeActivityAttributes>.activities.first(where: { $0.id == id }) { await work(activity) }
        }
    }
    #endif
}
